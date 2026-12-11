"""
SwiftPM + CI 配置的本机静态检查（Windows 无 Swift 时的降级验证）

能查：
  - Package.swift 语法结构（target/testTarget 名与目录约定匹配）
  - Sources/<target>/ 与 Tests/<target>Tests/ 目录存在且不为空
  - workflow YAML 可解析、runs-on 为 macOS、含 swift build / swift test
  - 测试文件覆盖了 TS 核心对齐的用例名
不能查：Swift 真实编译与测试通过 —— 必须靠 GitHub Actions 的 macOS runner。

用法：python scripts/check_swiftpm_ci.py
"""
import re
import sys
from pathlib import Path

try:
    import yaml
except ImportError:
    yaml = None

ROOT = Path(__file__).resolve().parent.parent
PKG = ROOT / "ios" / "PhotoVaultCore"
WF = ROOT / ".github" / "workflows" / "ios-core-ci.yml"
errors = []

# 1. Package.swift 结构
pkg_swift = PKG / "Package.swift"
if not pkg_swift.exists():
    errors.append("缺少 Package.swift")
else:
    txt = pkg_swift.read_text(encoding="utf-8")
    if "swift-tools-version" not in txt:
        errors.append("Package.swift 缺少 swift-tools-version")
    targets = re.findall(r"\.target\(name:\s*\"(\w+)\"", txt)
    test_targets = re.findall(r"\.testTarget\(\s*name:\s*\"(\w+)\"", txt)
    if targets != ["PhotoVaultCore"]:
        errors.append(f"target 定义异常: {targets}")
    if test_targets != ["PhotoVaultCoreTests"]:
        errors.append(f"testTarget 定义异常: {test_targets}")

# 2. SwiftPM 目录约定
src = PKG / "Sources" / "PhotoVaultCore"
tests = PKG / "Tests" / "PhotoVaultCoreTests"
for d, label in [(src, "Sources/PhotoVaultCore"), (tests, "Tests/PhotoVaultCoreTests")]:
    if not d.is_dir():
        errors.append(f"缺少目录 {label}")
    elif not list(d.glob("*.swift")):
        errors.append(f"{label} 下无 .swift 文件")

# 3. workflow YAML
if not WF.exists():
    errors.append("缺少 workflow 文件")
else:
    wf_txt = WF.read_text(encoding="utf-8")
    if yaml:
        try:
            doc = yaml.safe_load(wf_txt)
            jobs = doc.get("jobs", {})
            run_on = next(iter(jobs.values())).get("runs-on") if jobs else None
            if run_on != "macos-latest":
                errors.append(f"runs-on 应为 macos-latest，实际 {run_on}")
        except Exception as e:
            errors.append(f"workflow YAML 解析失败: {e}")
    else:
        if "runs-on: macos-latest" not in wf_txt:
            errors.append("workflow 缺少 runs-on: macos-latest")
    for cmd in ["swift build", "swift test"]:
        if cmd not in wf_txt:
            errors.append(f"workflow 缺少命令: {cmd}")

# 4. 测试用例覆盖（对齐 TS 核心）
test_text = "\n".join(p.read_text(encoding="utf-8") for p in tests.glob("*.swift"))
expected_cases = [
    "testWrapUnwrapRoundTrip", "testUnwrapWithWrongMKFails",
    "testSealOpenRoundTripAndLayout", "testTamperedCiphertextFails",
    "testRecoveryPackRoundTripAndWrongPassword", "testTamperedRecoveryPackFails",
    "testSha256HexStableAnd64Chars", "testUnsafeRemoteKeysRejected",
    "testAssetLifecycleImmutableUpdates", "testDeduplicationSameContentSameKey",
]
missing = [c for c in expected_cases if c not in test_text]
if missing:
    errors.append(f"测试用例缺失: {missing}")

print(f"Package: {PKG}")
print(f"源文件: {len(list(src.glob('*.swift')))} 个, 测试文件: {len(list(tests.glob('*.swift')))} 个")
print(f"workflow: {WF.name}")
print(f"错误 {len(errors)}")
for e in errors:
    print("  [ERROR]", e)
if errors:
    sys.exit(1)
print("SWIFTPM_CI_STATIC_PASS（未做真实编译，以 GitHub Actions 结果为准）")
