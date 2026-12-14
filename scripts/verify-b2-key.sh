#!/usr/bin/env bash
# 用 B2 官方 API 验证 application key 是否【真的可用】（绕开 Worker 和我们的签名代码）
#
# 三层验证：
#   1) authorize_account 认证成功
#   2) key 绑定的 bucketId 确实存在
#   3) 用它实际上传一个小文件（证明有写权限且桶可写）
#
# 用法（推荐，避免命令行抄错）:
#   把 keyID 和 applicationKey 各占一行写入一个临时文件（如 F:/b2key.txt）：
#     第一行: keyID
#     第二行: applicationKey
#   然后: bash scripts/verify-b2-key.sh <密钥文件>
#
# 或直接用参数:
#   bash scripts/verify-b2-key.sh <keyID> <applicationKey>

set -e
PY="C:/Users/admin/.workbuddy/binaries/python/versions/3.13.12/python.exe"

if [ -f "${1:-}" ]; then
  KEYFILE="$1"
  KEYID=$(sed -n '1p' "$KEYFILE" | tr -d '\r\n')
  APPKEY=$(sed -n '2p' "$KEYFILE" | tr -d '\r\n')
  echo "从文件读取密钥（不回显）"
elif [ -n "${1:-}" ] && [ -n "${2:-}" ]; then
  KEYID="$1"; APPKEY="$2"
else
  echo "用法:"
  echo "  bash scripts/verify-b2-key.sh <密钥文件>       # 文件里两行: keyID / applicationKey"
  echo "  bash scripts/verify-b2-key.sh <keyID> <applicationKey>"
  echo ""
  echo "推荐用文件方式，避免命令行粘贴时抄错字符。"
  exit 1
fi

echo "keyID 长度: ${#KEYID} | applicationKey 长度: ${#APPKEY}"
echo "keyID 前4位: ${KEYID:0:4}... 后4位: ...${KEYID: -4}"

"$PY" - "$KEYID" "$APPKEY" <<'PYEOF'
import sys, json, urllib.request, urllib.error, base64, hashlib
keyid, appkey = sys.argv[1], sys.argv[2]

def jreq(url, data=None, headers=None):
    h = dict(headers or {})
    body = None
    if data is not None:
        body = json.dumps(data).encode()
        h["Content-Type"] = "application/json"
    req = urllib.request.Request(url, data=body, headers=h)
    return urllib.request.urlopen(req, timeout=30)

# --- 1. 认证 ---
try:
    cred = base64.b64encode(f"{keyid}:{appkey}".encode()).decode()
    a = json.load(jreq("https://api.backblazeb2.com/b2api/v3/b2_authorize_account",
                       headers={"Authorization": f"Basic {cred}"}))
except urllib.error.HTTPError as e:
    print("❌ 认证失败:", e.code, e.read().decode()[:150])
    print("  -> applicationKey 不对（只显示一次，忘了要重建 key）")
    sys.exit(1)
except Exception as e:
    print("❌ 认证异常:", type(e).__name__, str(e)[:120])
    sys.exit(1)

print("✅ [1/3] 认证成功 | accountId:", a.get("accountId"))
token = a["authorizationToken"]
api = a["apiInfo"]["storageApi"]["apiUrl"]
storage = a["apiInfo"]["storageApi"]
caps = storage.get("capabilities", [])
bucket_id = storage.get("bucketId")
print("   权限:", "writeFiles" in caps and "readFiles" in caps and "有读写权限" or "权限不足")

if not bucket_id:
    print("⚠️  该 key 未绑定单个 bucket（账号级 key），跳过 bucketId 检查")
    print("✅ [2/3] 账号级 key，继续上传测试")
    target_bucket_id = None
else:
    # --- 2. 检查绑定的桶是否真实存在 ---
    try:
        b = json.load(jreq(f"{api}/b2api/v3/b2_list_buckets",
                           data={"accountId": a["accountId"], "bucketId": bucket_id},
                           headers={"Authorization": token}))
        found = [x for x in b.get("buckets", []) if x["bucketId"] == bucket_id]
        if not found:
            print("❌ [2/3] key 绑定的 bucketId 不存在:", bucket_id)
            print("  -> 桶被删/重建过，key 仍指向旧桶。必须重建 key 并绑定新桶！")
            sys.exit(1)
        name = found[0]["bucketName"]
        print(f"✅ [2/3] 绑定桶存在: {name} | {bucket_id}")
        target_bucket_id = bucket_id
    except urllib.error.HTTPError as e:
        body = e.read().decode()
        if "bad_bucket_id" in body or "does not exist" in body:
            print("❌ [2/3] key 绑定的 bucketId 不存在:", bucket_id)
            print("  -> 桶被删/重建过，key 仍指向旧桶。必须重建 key 并绑定新桶！")
            sys.exit(1)
        print("⚠️  [2/3] 无法列出桶:", e.code, body[:120], "（继续尝试上传）")
        target_bucket_id = bucket_id

# --- 3. 实际上传测试 ---
if not target_bucket_id:
    print("✅ 密钥可用（账号级 key，未做单桶上传测试）")
    print("  -> 可以把这两个值设进 Worker 了")
    sys.exit(0)

try:
    u = json.load(jreq(f"{api}/b2api/v2/b2_get_upload_url",
                       data={"bucketId": target_bucket_id},
                       headers={"Authorization": token}))
    payload = b"photovault key verify"
    up = urllib.request.Request(
        u["uploadUrl"], data=payload, method="POST",
        headers={"Authorization": u["authorizationToken"],
                 "X-Bz-File-Name": "media/9f/key-verify.heic",
                 "Content-Type": "application/octet-stream",
                 "X-Bz-Content-Sha1": hashlib.sha1(payload).hexdigest()})
    r = urllib.request.urlopen(up, timeout=30)
    print("✅ [3/3] 实际上传成功 | HTTP", r.status)
    print("")
    print("🎉 密钥完全可用！可以把这两个值设进 Worker 了")
except urllib.error.HTTPError as e:
    body = e.read().decode()
    print("❌ [3/3] 上传失败:", e.code, body[:200])
    if "bad_bucket_id" in body or "does not exist" in body:
        print("  -> 🎯 key 绑定的桶已被删除！必须重建 key 并绑定到当前存在的桶")
        print("     （桶删了重建后 ID 会变，旧 key 仍指向已消失的旧桶）")
    else:
        print("  -> 检查 key 的 Type of Access 是否为 Read and Write")
    sys.exit(1)
except Exception as e:
    print("❌ [3/3] 上传异常:", type(e).__name__, str(e)[:150])
    sys.exit(1)
PYEOF
