// ⚠️ 未在本机编译，需在 Mac/Xcode 验证
// PhotoVaultApp.swift — App 入口 + 首启生成 MK + Face ID 解封
// 对齐方案 §4.3.1 密钥生命周期：日常 Face ID，换机靠恢复包

import SwiftUI
import LocalAuthentication
import CryptoKit
import PhotoVaultCore

@main
struct PhotoVaultApp: App {
    @StateObject private var session = AppSession()

    var body: some Scene {
        WindowGroup {
            if session.isUnlocked {
                ContentView(session: session)
            } else {
                LockView(session: session)
            }
        }
    }
}

@MainActor
final class AppSession: ObservableObject {
    @Published var isUnlocked = false
    @Published var errorMessage: String?
    private(set) var mk: SymmetricKey?

    /// 首启：生成 MK 并存 Keychain；已有则直接读
    func bootstrap() {
        if KeychainStore.read(.masterKeySeed) == nil {
            KeychainStore.save(keyData(generateMK()), for: .masterKeySeed)
        }
    }

    /// Face ID / 设备密码解封
    func unlock() async {
        bootstrap()
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            errorMessage = error?.localizedDescription ?? "生物识别不可用"
            return
        }
        do {
            let ok = try await context.evaluatePolicy(
                .deviceOwnerAuthentication,
                localizedReason: "解锁云相册加密密钥"
            )
            guard ok, let seed = KeychainStore.read(.masterKeySeed) else { return }
            mk = SymmetricKey(data: seed)
            isUnlocked = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func lock() {
        mk = nil
        isUnlocked = false
    }

    /// 导出恢复包（用户需存到手机外：打印/密码管理器/可信的人）
    func exportRecoveryPack(password: String) throws -> Data {
        guard let mk else { throw NSError(domain: "PhotoVault", code: -1, userInfo: nil) }
        return try createRecoveryPack(mk: mk, password: password, iterations: 600_000)
    }
}
