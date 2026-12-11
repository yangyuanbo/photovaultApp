#!/usr/bin/env bash
# 辅助脚本：把本地仓库推送到 GitHub（在 Git Bash 里运行）
# 用法：bash scripts/push-to-github.sh <你的GitHub用户名> [仓库名]
# 例：  bash scripts/push-to-github.sh yangyuanbo photovault
#
# 前提：你已在 https://github.com/new 建好同名空仓库（不要勾 README/.gitignore/license）

set -e

USERNAME="${1}"
REPO="${2:-photovault}"

if [ -z "$USERNAME" ]; then
  echo "用法: bash scripts/push-to-github.sh <GitHub用户名> [仓库名]"
  echo "例如: bash scripts/push-to-github.sh yangyuanbo photovault"
  exit 1
fi

cd "$(dirname "$0")/.."

URL="https://github.com/${USERNAME}/${REPO}.git"
echo "仓库地址: $URL"

if git remote get-url origin >/dev/null 2>&1; then
  echo "origin 已存在，更新为 $URL"
  git remote set-url origin "$URL"
else
  git remote add origin "$URL"
fi

git branch -M main
echo "推送中（如提示登录，用 GitHub 账号 + Personal Access Token）..."
git push -u origin main

echo "完成。到 https://github.com/${USERNAME}/${REPO}/actions 看 iOS Core CI 结果。"
