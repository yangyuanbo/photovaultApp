// swift-tools-version: 5.9
// ⚠️ 未在本机编译（Windows 无 Swift），需 macOS runner / Xcode 验证
//
// PhotoVaultCore — 跨平台核心模块（macOS + iOS）
// 只依赖 Foundation + CryptoKit + Security，无 CommonCrypto / 无第三方包。
// 目的：让 GitHub Actions 的 macOS runner 能真编译并跑 XCTest，
//       同时 iOS App 可直接 SPM 依赖本包，避免核心逻辑两份代码漂移。

import PackageDescription

let package = Package(
    name: "PhotoVaultCore",
    platforms: [
        .macOS(.v12),
        .iOS(.v16),
    ],
    products: [
        .library(name: "PhotoVaultCore", targets: ["PhotoVaultCore"]),
    ],
    targets: [
        .target(name: "PhotoVaultCore"),
        .testTarget(
            name: "PhotoVaultCoreTests",
            dependencies: ["PhotoVaultCore"]
        ),
    ]
)
