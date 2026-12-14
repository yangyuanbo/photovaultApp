# PhotoVault — 加密云相册（MVP）

iPhone 照片/视频本地加密后上传 Cloudflare R2 的自用备份工具。明文不出设备，服务端只签名。

> 详细文档见 `F:\yyb personal\Obsidian\photoApp`（项目知识库）。
> 远端仓库：`git@github.com:yangyuanbo/photovaultApp.git`
> CI：push 到 `ios/PhotoVaultCore/**` 触发 macOS runner 编译核心（`iOS Core CI`）。

## 目录
- `packages/core/` — 可验证核心（TypeScript，零依赖）：信封加密、对象模型
- `packages/worker/` — Cloudflare Worker 签名服务（SigV4 预签名）
- `ios/PhotoVault/` — SwiftUI 客户端源码（⚠️ 未在本机编译，需 Mac/Xcode）
- `scripts/` — 电脑端 rclone 冗余同步

## 快速验证（无需任何依赖）
需要 Node >= 22.6（支持 `--experimental-strip-types`）：

```bash
node --test --experimental-strip-types packages/core/test/*.test.ts packages/worker/test/*.test.ts
```

预期：`# pass 28 / # fail 0`。

## 部署
1. Worker：`cp wrangler.toml.example wrangler.toml`，填 bucket/endpoint，`wrangler secret put R2_*`，`wrangler deploy`。
2. iOS：Mac + Xcode 打开 `ios/PhotoVault`，补 Info.plist 权限与 GRDB，真机验证（本机 Windows 无法编译）。
3. 电脑冗余：复制 `scripts/rclone-photo-vault.conf.example` 填凭证，任务计划程序跑 `scripts/sync-backup.ps1`。

## 状态
- ✅ 核心 28 测试全绿
- ⚠️ iOS 源码完成但未编译验证
- ⛔ 上线前必须解决：Worker 真鉴权、SigV4 payload hash 真实 R2 联调、PBKDF2 真机性能（详见知识库 05-代码评审）
