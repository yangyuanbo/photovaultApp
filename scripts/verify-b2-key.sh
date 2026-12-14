#!/usr/bin/env bash
# 直接用 B2 官方 API 验证 application key 是否有效（绕开 Worker 和我们的签名代码）
# 用法：bash scripts/verify-b2-key.sh <keyID> <applicationKey>
#
# 这会调用 b2_authorize_account，如果密钥对有效会返回 accountId 和 authToken。
# 若返回错误，说明密钥本身有问题（不是 PhotoVault 代码的问题）。

set -e
KEYID="${1}"
APPKEY="${2}"

if [ -z "$KEYID" ] || [ -z "$APPKEY" ]; then
  echo "用法: bash scripts/verify-b2-key.sh <keyID> <applicationKey>"
  echo "去 B2 控制台 App Keys 页面复制这两个值（注意 keyID 和 applicationKey 是两个不同字段）"
  exit 1
fi

echo "=== 用 keyID 开头验证（不回显完整密钥）==="
echo "keyID 长度: ${#KEYID} | applicationKey 长度: ${#APPKEY}"
echo "keyID 前4位: ${KEYID:0:4}... 后4位: ...${KEYID: -4}"

echo ""
echo "=== 调用 B2 b2_authorize_account ==="
RESP=$(curl -s --max-time 25 -u "$KEYID:$APPKEY" \
  "https://api.backblazeb2.com/b2api/v3/b2_authorize_account")

echo "$RESP" | "C:/Users/admin/.workbuddy/binaries/python/versions/3.13.12/python.exe" -c "
import sys,json
d=json.load(sys.stdin)
if 'accountId' in d:
    print('✅ 密钥有效！')
    print('  accountId:', d['accountId'])
    print('  apiUrl:', d.get('apiUrl'))
    print('  -> 密钥没问题，403 是 PhotoVault 签名代码的问题（M2 相关）')
else:
    print('❌ 密钥无效:', d.get('status'), d.get('message') or d.get('code'))
    print('  -> 这就是 PUT 403 的根因，需要正确的 keyID + applicationKey')
" 2>/dev/null || { echo "响应原文:"; echo "$RESP" | head -c 400; }
