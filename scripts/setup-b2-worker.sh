#!/usr/bin/env bash
# 生成 wrangler.toml（B2 版签名 Worker 配置）
# 用法：bash scripts/setup-b2-worker.sh <bucket名> <region> [worker名]
# 例：  bash scripts/setup-b2-worker.sh photovault-photos us-east-005
#
# 前置：你已在 Backblaze B2 建好桶，并从桶详情看到 region。
# 之后还需：npx wrangler login → 3 条 secret put → npx wrangler deploy

set -e
BUCKET="${1}"
REGION="${2}"
WORKER="${3:-photovault-signer}"

if [ -z "$BUCKET" ] || [ -z "$REGION" ]; then
  echo "用法: bash scripts/setup-b2-worker.sh <bucket名> <region> [worker名]"
  echo "例如: bash scripts/setup-b2-worker.sh photovault-photos us-east-005"
  echo "（region 在 B2 桶详情页可见，形如 us-east-005，不能填 auto）"
  exit 1
fi

cd "$(dirname "$0")/.."
ENDPOINT="https://s3.${REGION}.backblazeb2.com"

cat > wrangler.toml <<EOF
# 由 scripts/setup-b2-worker.sh 生成（B2 版）
# 密钥不写在本文件，用 npx wrangler secret put ...
name = "${WORKER}"
main = "packages/worker/src/index.ts"
compatibility_date = "2026-12-01"

[vars]
R2_BUCKET = "${BUCKET}"
R2_REGION = "${REGION}"
R2_ENDPOINT = "${ENDPOINT}"
MAX_TTL = "900"
EOF

echo "已生成 wrangler.toml："
cat wrangler.toml
echo ""
echo "下一步："
echo "  1) npx wrangler login        # 弹浏览器授权（免费层不绑卡）"
echo "  2) npx wrangler secret put R2_ACCESS_KEY_ID       # 粘贴 B2 keyID"
echo "  3) npx wrangler secret put R2_SECRET_ACCESS_KEY   # 粘贴 B2 applicationKey"
echo "  4) npx wrangler secret put APP_TOKEN              # 自编共享密钥"
echo "  5) npx wrangler deploy"
