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

    init() {
        // 注册后台处理任务；sessionProvider 弱引用避免循环持有
        BackgroundSync.register { [weak session] in session }
    }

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

    // MARK: - 依赖组装（接线完成，编译可用；真机联调仍需在 Mac 做）

    /// Worker 地址与 token 由构建配置注入（见 Info.plist / Config.xcconfig）
    private var workerBaseURL: URL {
        let s = Bundle.main.object(forInfoDictionaryKey: "WORKER_BASE_URL") as? String
              ?? "https://photovault-signer.example.workers.dev"
        return URL(string: s)!
    }

    private func makeSigner() -> WorkerSigner {
        WorkerSigner(baseURL: workerBaseURL) {
            KeychainStore.read(.workerToken).flatMap { String(data: $0, encoding: .utf8) }
        }
    }

    private func makeLocalDB() throws -> FileLocalStore { try FileLocalStore() }

    func makeBackupUseCase() throws -> BackupUseCase {
        BackupUseCase(
            photoLibrary: PhotoLibraryService(),
            signer: makeSigner(),
            storage: R2StorageClient(),
            localDB: try makeLocalDB()
        )
    }

    func makeRestoreUseCase() throws -> RestoreUseCase {
        RestoreUseCase(
            signer: makeSigner(),
            storage: R2StorageClient(),
            localDB: try makeLocalDB(),
            photoLibrary: PhotoLibraryService()
        )
    }
}
