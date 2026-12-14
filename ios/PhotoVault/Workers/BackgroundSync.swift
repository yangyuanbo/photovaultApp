// ⚠️ 未在本机编译，需在 Mac/Xcode 验证（本机 Windows 无 Swift 工具链）
// BackgroundSync.swift — BGTaskScheduler 注册：充电 + WiFi 条件下批量上传
// 对齐方案 §4.5「后台不保证即时，必须提供手动立即备份」

import Foundation
import BackgroundTasks
import Photos
import PhotoVaultCore

enum BackgroundSync {
    static let taskIdentifier = "com.photovault.backup"

    /// 在 App 启动时调用（PhotoVaultApp.init 或 .onAppear）
    static func register(sessionProvider: @escaping () -> AppSession?) {
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: taskIdentifier,
            using: nil
        ) { task in
            handle(task: task as? BGProcessingTask, sessionProvider: sessionProvider)
        }
    }

    /// 提交下一次后台任务；系统自行决定何时执行
    static func schedule() {
        let request = BGProcessingTaskRequest(identifier: taskIdentifier)
        request.requiresNetworkConnectivity = true
        request.requiresExternalPower = true   // 仅充电时，避免耗电
        request.earliestBeginDate = Date().addingTimeInterval(3600)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// 手动「立即备份」：供 UI 主动调用，不等系统调度
    static func runNow(session: AppSession) async -> BackupBatchResult {
        await performBatch(session: session)
    }

    private static func handle(task: BGProcessingTask?, sessionProvider: @escaping () -> AppSession?) {
        guard let task else { return }
        var expired = false
        task.expirationHandler = {
            expired = true   // 系统即将终止：标记，performBatch 按批边界收尾
        }

        Task { @MainActor in
            guard let session = sessionProvider(), session.isUnlocked, session.mk != nil else {
                task.setTaskCompleted(success: false)
                schedule()
                return
            }
            let result = await performBatch(session: session)
            task.setTaskCompleted(success: !expired && result.failed == 0)
            schedule()
        }
    }

    /// 批量上传：只处理已解锁会话，逐批推进，失败不中断其他项
    @MainActor
    private static func performBatch(session: AppSession) async -> BackupBatchResult {
        var result = BackupBatchResult()
        guard let mk = session.mk else { return result }
        guard let useCase = try? session.makeBackupUseCase(),
              let store = try? FileLocalStore() else {
            return result
        }

        let pending = (try? store.pendingUploads()) ?? []
        // 按 phAssetId 反查 PHAsset。PHFetchResult 不是 Sequence，需用 enumerateObjects
        var byId: [String: PHAsset] = [:]
        let fetch = PHAsset.fetchAssets(withLocalIdentifiers: pending.map(\.phAssetId), options: nil)
        fetch.enumerateObjects { asset, _, _ in
            byId[asset.localIdentifier] = asset
        }

        for rec in pending {
            guard let asset = byId[rec.phAssetId] else {
                result.failed += 1
                continue
            }
            do {
                _ = try await useCase.backup(asset: asset, mk: mk, onlyWiFi: true)
                result.succeeded += 1
            } catch {
                result.failed += 1
                result.errors.append("\(rec.filename): \(error.localizedDescription)")
            }
        }
        return result
    }
}

struct BackupBatchResult {
    var succeeded = 0
    var failed = 0
    var errors: [String] = []
}
