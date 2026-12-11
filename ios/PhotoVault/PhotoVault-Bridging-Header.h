//
//  PhotoVault-Bridging-Header.h
//  ⚠️ 未在本机验证，需在 Mac/Xcode 确认
//
//  用途：把 CommonCrypto 的 CCKeyDerivationPBKDF 暴露给 Swift
//        （CryptoKit 没有 PBKDF2，而核心算法要求与 Web Crypto 的 PBKDF2-HMAC-SHA256 对齐）
//
//  Xcode 工程设置：
//    Build Settings → Swift Compiler - General
//      → Objective-C Bridging Header = PhotoVault/PhotoVault-Bridging-Header.h
//    （若用 project.yml，已自动配置）
//

#import <CommonCrypto/CommonCrypto.h>
