# PhotoVault — 加密云相册（MVP）

iPhone 照片/视频本地加密后上传 Backblaze B2 的自用备份工具。明文不出设备，Cloudflare Worker 只签名。两边免费层都不绑卡。

> 详细文档：`F:\yyb personal\Obsidian\photoApp`（项目知识库，含 00~10 全部文档）。
> 远端仓库：`git@github.com:yangyuanbo/photovaultApp.git`（Private）
> GitHub Actions：`iOS Core CI`（核心真编译+测试 ✅）、`iOS App Build`（App 层编译，模拟器免签名）。

## 目录
- `packages/core/` — 可验证核心（TypeScript，零依赖）：信封加密、对象模型
- `packages/worker/` — Cloudflare Worker 签名服务（SigV4 预签名 + APP_TOKEN 恒定时间鉴权）
- `ios/PhotoVaultCore/` — 跨平台 Swift Package（核心加密/对象模型，CI 真编译目标）
- `ios/PhotoVault/` — SwiftUI 客户端（依赖 PhotoVaultCore；需 Mac/Xcode）
- `scripts/` — rclone 冗余同步 + 静态检查 + push 辅助
- `.github/workflows/` — 两个 CI：核心编译测试 / App 层编译

## 快速验证（无需任何依赖）
需要 Node >= 22.6（支持 `--experimental-strip-types`）：

```bash
node --test --experimental-strip-types packages/core/test/*.test.ts packages/worker/test/*.test.ts
```

预期：`# pass 34 / # fail 0`。

## 编译验证（已跑通的部分）
- ✅ **Swift 核心**：GitHub Actions `iOS Core CI` 在 macos-latest 上 `swift build` + `swift test`，15 个 XCTest 真编译真执行通过（run 49224723822）。
- ✅ **iOS App 层**：`iOS App Build` workflow（XcodeGen + xcodebuild 模拟器免签名）真编译通过（run 49231533568，Xcode 26.6）。修了 3 个真实编译错误：缺显式 scheme、PHFetchResult 用 enumerateObjects、HTTPURLResponse.headers → allHeaderFields。
- 本机静态检查（Windows 降级验证）：
  ```bash
  python scripts/check_swift_static.py
  python scripts/check_swiftpm_ci.py
  ```

## 部署
1. Worker：`cp wrangler.toml.example wrangler.toml`，填 B2 的 bucket/region/endpoint（注意 region 不能填 auto），`wrangler secret put R2_ACCESS_KEY_ID` / `R2_SECRET_ACCESS_KEY` / `APP_TOKEN`（填 B2 的 keyID/applicationKey），`wrangler deploy`。**第一次照着点见知识库 `11-R2联调手把手`**（存储已改用 B2）。
2. iOS：`cd ios && brew install xcodegen && xcodegen generate`，Xcode 打开 `PhotoVault.xcodeproj`，选模拟器或真机编译运行。**无需 GRDB**（用 FileLocalStore）；本机 Windows 无法编译。
3. 电脑冗余：复制 `scripts/rclone-photo-vault.conf.example` 填凭证，任务计划程序跑 `scripts/sync-backup.ps1`。

## SSH 密钥（个人项目专用，与工作密钥隔离）
- 专用密钥：`~/.ssh/id_ed25519_github_personal`，通过 `~/.ssh/config` 的 `Host github.com` 绑定。
- 工作密钥 `id_rsa_remote`（code.naxi-tech.cn）未改动。
- 验证：`ssh -G github.com | grep identityfile` 应显示 `id_ed25519_github_personal`。

## 状态（2026-12-14）
- ✅ TS 核心 34 测试全绿（本机）
- ✅ Swift 核心 15 XCTest 真编译真执行通过（macOS CI）
- ✅ Worker M1 鉴权已修（APP_TOKEN 恒定时间比对 + fail-closed）
- ✅ iOS App 层真编译通过（macOS CI，run 49231533568）
- ✅ 云端完整链路打通：Worker 签名 → B2 真实 PUT/GET → 内容逐字节一致；**M2（UNSIGNED-PAYLOAD）验证通过**，走自定义域名 `sign.photovault.cc.cd`
- ⛔ 仍待：PBKDF2 真机性能（M3）、端到端恢复演练、真机运行（Face ID / 后台上传）（详见知识库 05-代码评审）
