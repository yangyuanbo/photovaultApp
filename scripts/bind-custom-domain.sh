#!/usr/bin/env bash
# 给签名 Worker 绑定自定义域名（解决 workers.dev 国内被墙）
# 用法：bash scripts/bind-custom-domain.sh <完整域名>
# 例：  bash scripts/bind-custom-domain.sh sign.photovault-yyb.cc.cd
#
# 前置：
#   1) 域名已托管到 Cloudflare 且站点状态 Active（DNS 的 NS 已改到 CF）
#   2) wrangler.toml 已由 scripts/setup-b2-worker.sh 生成
#   3) 已 wrangler login
#
# 做两件事：往 wrangler.toml 追加 [[routes]] 配置 + 重新 deploy
# 官方语法已核实：routes[].pattern + custom_domain=true，CF 自动建 DNS/证书

set -e
DOMAIN="${1}"

if [ -z "$DOMAIN" ]; then
  echo "用法: bash scripts/bind-custom-domain.sh <完整域名>"
  echo "例如: bash scripts/bind-custom-domain.sh sign.photovault-yyb.cc.cd"
  exit 1
fi

cd "$(dirname "$0")/.."

if [ ! -f wrangler.toml ]; then
  echo "错误：wrangler.toml 不存在，请先跑 scripts/setup-b2-worker.sh"
  exit 1
fi

# 避免重复绑定
if grep -q "custom_domain = true" wrangler.toml; then
  echo "警告：wrangler.toml 已有 custom_domain 配置，当前内容："
  grep -A2 "\[\[routes\]\]" wrangler.toml || true
  echo "如要换域名，请手动编辑 wrangler.toml 里的 pattern 值。"
else
  cat >> wrangler.toml <<EOF

# 自定义域名（解决 workers.dev 国内 DNS 污染）
[[routes]]
pattern = "${DOMAIN}"
custom_domain = true
EOF
  echo "已追加 routes 配置：pattern = ${DOMAIN}"
fi

echo ""
echo "=== 当前 wrangler.toml ==="
cat wrangler.toml

# 选择 node：优先当前 node（>=22.19），否则用本机 managed node
NODE_BIN="$(node --version 2>/dev/null || true)"
if [[ "$NODE_BIN" =~ v([0-9]+)\.([0-9]+) ]] && (( BASH_REMATCH[1] > 22 || (BASH_REMATCH[1] == 22 && BASH_REMATCH[2] >= 19) )); then
  RUNNER="npx"
  echo "使用当前 node: $(node --version)"
else
  MNODE="/c/Users/admin/.workbuddy/binaries/node/versions/22.22.2/node.exe"
  if [ -x "$MNODE" ]; then
    RUNNER="$MNODE node_modules/wrangler/bin/wrangler.js"
    echo "当前 node 版本不足，使用 managed node: $($MNODE --version)"
  else
    echo "错误：node 版本需 >=22.19，且找不到 managed node。"
    echo "请升级 node 或安装 v22.19+ 后重试。"
    exit 1
  fi
fi

echo ""
echo "=== 重新部署（含新域名）==="
$RUNNER deploy

echo ""
echo "完成后验证： https://${DOMAIN}/health  应返回 {\"ok\":true,\"service\":\"photovault-signer\"}"
