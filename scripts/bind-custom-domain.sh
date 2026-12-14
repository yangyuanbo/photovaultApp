#!/usr/bin/env bash
# 给签名 Worker 绑定自定义域名（解决 workers.dev 国内被墙）
# 用法：bash scripts/bind-custom-domain.sh <完整域名> [根域名]
# 例：  bash scripts/bind-custom-domain.sh sign.photovault-yyb.cc.cd photovault-yyb.cc.cd
#
# 前置（关键！否则报 10082 Can't infer zone from route）：
#   域名必须先作为站点加到 Cloudflare、把 NS 改到 CF、且状态变 Active。
#   zone 未 Active 时绑域名一定失败——wrangler 没有建 zone 的命令，只能网页做。
#
# 做三件事：检查 zone→修正 wrangler.toml 的 routes→重新 deploy

set -e
DOMAIN="${1}"
# 根域名默认取域名的后两段（sign.photovault-yyb.cc.cd → photovault-yyb.cc.cd）
ROOT="${2:-$(echo "$DOMAIN" | awk -F. '{print $(NF-1)"."$NF}')}"

if [ -z "$DOMAIN" ]; then
  echo "用法: bash scripts/bind-custom-domain.sh <完整域名> [根域名]"
  echo "例如: bash scripts/bind-custom-domain.sh sign.photovault-yyb.cc.cd"
  exit 1
fi

cd "$(dirname "$0")/.."

if [ ! -f wrangler.toml ]; then
  echo "错误：wrangler.toml 不存在，请先跑 scripts/setup-b2-worker.sh"
  exit 1
fi

echo "域名: $DOMAIN  |  根域名(zone): $ROOT"

# ---- 前置检查：zone 是否已 Actived（用 NS 查询判断，不依赖 API token）----
echo ""
echo "=== 前置检查：域名的 NS 是否已指向 Cloudflare ==="
NS=$(nslookup -type=NS "$ROOT" 2>/dev/null | grep -oE '[a-z0-9-]+\.ns\.cloudflare\.com' | sort -u | head -2 || true)
if [ -n "$NS" ]; then
  echo "  ✅ NS 已指向 Cloudflare:"; echo "$NS" | sed 's/^/     /'
  echo "  但请务必在 Cloudflare 网页确认站点状态是 Active（不是 Pending）。"
else
  echo "  ❌ 未查到 Cloudflare NS——zone 可能还没建或 NS 没改。"
  echo "     请先做：Cloudflare → Add a site → 填 $ROOT → 复制 NS → 到域名注册商改 NS → 等 Active。"
  echo "     zone 不是 Active 时绑域名会报 10082，建议现在先去完成这一步。"
  read -r -p "     如果你确认 zone 已 Active，输入 yes 继续: " CONFIRM
  [ "$CONFIRM" = "yes" ] || { echo "已取消。"; exit 1; }
fi

# ---- 修正 wrangler.toml：删掉旧的 routes 块，写新的（含 zone_name）----
echo ""
echo "=== 更新 wrangler.toml 的 routes 配置 ==="
PY="C:/Users/admin/.workbuddy/binaries/python/versions/3.13.12/python.exe"
if [ -x "$PY" ]; then
"$PY" - "$ROOT" "$DOMAIN" <<'PYEOF'
import sys
root, domain = sys.argv[1], sys.argv[2]
p = "wrangler.toml"
lines = open(p, encoding="utf-8").read().splitlines()
# 删除已有的 [[routes]] 及其后续属性行
out, skip = [], False
for ln in lines:
    if ln.strip().startswith("[[routes]]"):
        skip = True
        continue
    if skip:
        s = ln.strip()
        if s.startswith(("pattern", "custom_domain", "zone_name", "zone_id")):
            continue
        if s == "" or s.startswith("#"):
            skip = False
            out.append(ln)
            continue
        skip = False
    out.append(ln)
while out and out[-1].strip() == "":
    out.pop()
out += ["", "# 自定义域名（解决 workers.dev 国内 DNS 污染）", "[[routes]]",
        f'pattern = "{domain}"', f'zone_name = "{root}"', "custom_domain = true"]
open(p, "w", encoding="utf-8").write("\n".join(out) + "\n")
PYEOF
PY_OK=0
else
PY_OK=1
fi
if [ "$PY_OK" != "0" ]; then
  echo "  python3 不可用，改用追加方式（若已有旧配置请先手动删除）"
  if ! grep -q "custom_domain = true" wrangler.toml; then
    cat >> wrangler.toml <<EOF

[[routes]]
pattern = "${DOMAIN}"
zone_name = "${ROOT}"
custom_domain = true
EOF
  fi
fi
echo "已写入 routes（含 zone_name=$ROOT）："
grep -A4 "\[\[routes\]\]" wrangler.toml || true

# ---- 选择 node ----
NODE_BIN="$(node --version 2>/dev/null || true)"
if [[ "$NODE_BIN" =~ v([0-9]+)\.([0-9]+) ]] && (( BASH_REMATCH[1] > 22 || (BASH_REMATCH[1] == 22 && BASH_REMATCH[2] >= 19) )); then
  RUNNER="npx"; echo "使用 node: $(node --version)"
else
  MNODE="/c/Users/admin/.workbuddy/binaries/node/versions/22.22.2/node.exe"
  [ -x "$MNODE" ] || { echo "错误：node 需 >=22.19，且找不到 managed node"; exit 1; }
  RUNNER="$MNODE node_modules/wrangler/bin/wrangler.js"
  echo "当前 node 版本不足，使用 managed node: $($MNODE --version)"
fi

echo ""
echo "=== 重新部署（含新域名）==="
$RUNNER deploy

echo ""
echo "完成后验证： https://${DOMAIN}/health  应返回 {\"ok\":true,\"service\":\"photovault-signer\"}"
