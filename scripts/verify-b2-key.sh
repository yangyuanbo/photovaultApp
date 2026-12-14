#!/usr/bin/env bash
# 用 B2 官方 API 验证 application key 是否有效（绕开 Worker 和我们的签名代码）
#
# 用法（推荐，避免命令行抄错）:
#   把 keyID 和 applicationKey 各占一行写入一个临时文件（如 F:/b2key.txt）：
#     第一行: keyID
#     第二行: applicationKey
#   然后: bash scripts/verify-b2-key.sh <密钥文件>
#
# 或直接用参数（注意别把命令一起粘进去）:
#   bash scripts/verify-b2-key.sh <keyID> <applicationKey>

set -e
PY="C:/Users/admin/.workbuddy/binaries/python/versions/3.13.12/python.exe"

if [ -f "${1:-}" ]; then
  # 从文件读：第一行 keyID，第二行 applicationKey（只读，不显示）
  KEYID=$(sed -n '1p' "$1" | tr -d '\r\n')
  APPKEY=$(sed -n '2p' "$1" | tr -d '\r\n')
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

RESP=$(curl -s --max-time 25 -u "$KEYID:$APPKEY" \
  "https://api.backblazeb2.com/b2api/v3/b2_authorize_account")

echo "$RESP" | "$PY" -c "
import sys,json
d=json.load(sys.stdin)
# B2 v3 成功响应：有 accountId + apiInfo；失败响应：有 code + status(401)。
# 不能用 authToken 判断——v3 里它在 apiInfo 内，顶层没有。
if d.get('accountId') and d.get('apiInfo') and not d.get('code'):
    info=d.get('apiInfo',{})
    storage=info.get('storageApi',{})
    s3 = storage.get('apiUrl') if isinstance(storage,dict) else storage
    print('✅ 密钥有效！')
    print('  accountId:', d.get('accountId'))
    print('  S3 endpoint:', s3)
    print('  -> 可以把这两个值设进 Worker 了')
else:
    print('❌ 密钥无效:', d.get('code'), '| status=', d.get('status'))
    print('  -> applicationKey 需正确（只显示一次，忘了要重建 key）')
" 2>/dev/null || { echo "原始响应:"; echo "$RESP" | head -c 400; }
