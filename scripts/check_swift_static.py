"""
Swift 静态一致性检查（本机无 Swift 工具链时的降级验证）

当前分层：
  ios/PhotoVault/            App 层（SwiftUI/Photos/UI）—— 用 import PhotoVaultCore
  ios/PhotoVaultCore/        Package 层（跨平台核心）—— 定义加密/对象模型/存储

能查：
  - App 层引用核心符号是否 import PhotoVaultCore
  - Package 层核心符号是否有定义、是否重复
  - 用 CryptoKit 符号的文件是否 import CryptoKit
  - 旧的核心副本是否已删除（避免两份代码漂移）
  - 文件头是否标注「未在本机编译」
不能查：真实编译、类型检查、API 是否存在于 SDK —— 必须靠 GitHub Actions / Xcode。

用法：python scripts/check_swift_static.py
"""
import re
import sys
from pathlib import Path

IOS = Path(__file__).resolve().parent.parent / "ios"
APP = IOS / "PhotoVault"
PKG = IOS / "PhotoVaultCore" / "Sources" / "PhotoVaultCore"
errors, warnings = [], []
core_symbols = re.compile(
    r"\b(sealObject|openObject|createRecoveryPack|openRecoveryPack|generateMK|keyData|"
    r"createAssetRecord|markUploaded|markLocalRemoved|sha256Hex|makeRemoteKey|"
    r"AssetRecord|KeychainStore|FileLocalStore|SymmetricKey|SHA256|AES\.GCM)\b"
)
app_files = sorted(APP.rglob("*.swift")) if APP.exists() else []
pkg_files = sorted(PKG.glob("*.swift")) if PKG.exists() else []
all_files = app_files + pkg_files

# 1. 旧副本必须已删除（核心已抽到 Package）
legacy = [
    APP / "Data" / "Crypto" / "CryptoEngine.swift",
    APP / "Data" / "LocalDB" / "ObjectModel.swift",
    APP / "Data" / "LocalDB" / "LocalStore.swift",
]
for f in legacy:
    if f.exists():
        errors.append(f"旧核心副本仍存在（应与 Package 二选一）: {f.name}")

# 2. 文件头标注
for f in all_files:
    text = f.read_text(encoding="utf-8")
    if "未在本机编译" not in "\n".join(text.split("\n")[:3]):
        warnings.append(f"{f.name}: 文件头缺少未编译标注")

# 3. App 层：引用核心符号必须 import PhotoVaultCore
for f in app_files:
    text = f.read_text(encoding="utf-8")
    if core_symbols.search(text) and "import PhotoVaultCore" not in text:
        errors.append(f"App 层 {f.name}: 引用核心符号但未 import PhotoVaultCore")
    if re.search(r"\b(SymmetricKey|SHA256|AES\.GCM|HMAC)\b", text) and "import CryptoKit" not in text:
        errors.append(f"App 层 {f.name}: 用 CryptoKit 符号但未 import CryptoKit")

# 4. Package 层：核心符号必须有定义、无重复
pkg_text = "\n".join(f.read_text(encoding="utf-8") for f in pkg_files)
defs: dict[str, int] = {}
# 类型定义（允许 public/final 前缀）
type_pattern = re.compile(r"^(?:public\s+)?(?:final\s+)?(?:struct|class|enum|protocol)\s+(\w+)", re.M)
for f in pkg_files:
    for m in type_pattern.finditer(f.read_text(encoding="utf-8")):
        defs[m.group(1)] = defs.get(m.group(1), 0) + 1
# 顶层 func（仅行首无缩进，排除协议/类内的方法声明）
func_pattern = re.compile(r"^(?:public\s+)?func\s+(\w+)", re.M)
for f in pkg_files:
    for m in func_pattern.finditer(f.read_text(encoding="utf-8")):
        defs[m.group(1)] = defs.get(m.group(1), 0) + 1

required = [
    "generateMK", "generateFK", "keyData", "deriveKEK",
    "wrapKey", "unwrapKey", "sealObject", "openObject",
    "createRecoveryPack", "openRecoveryPack",
    "sha256Hex", "makeRemoteKey", "isSafeRemoteKey",
    "createAssetRecord", "markUploaded", "markLocalRemoved",
    "AssetRecord", "UploadedMeta", "RecoveryPack", "FileLocalStore", "KeychainStore",
]
for name in required:
    if name not in defs:
        errors.append(f"Package 层缺少定义: {name}")
for name, count in defs.items():
    if count > 1:
        errors.append(f"Package 层重复定义 {name}: {count} 次")

# 5. Package 不应再依赖 CommonCrypto（已改为纯 CryptoKit PBKDF2）
for f in pkg_files:
    if "import CommonCrypto" in f.read_text(encoding="utf-8"):
        errors.append(f"Package {f.name}: 仍有 CommonCrypto 依赖（应纯 CryptoKit）")

print(f"App 层 {len(app_files)} 个 Swift 文件, Package 层 {len(pkg_files)} 个")
print(f"错误 {len(errors)} / 警告 {len(warnings)}")
for e in errors:
    print("  [ERROR]", e)
for w in warnings:
    print("  [WARN ]", w)
if errors:
    sys.exit(1)
print("STATIC_CHECK_PASS（未做真实编译，以 GitHub Actions macOS runner 结果为准）")
