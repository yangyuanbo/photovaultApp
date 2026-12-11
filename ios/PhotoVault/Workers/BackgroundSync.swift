// ⚠️ 未在本机编译，需在 Mac/Xcode 验证
// BackgroundSync.swift — BGTaskScheduler 注册：充电 + WiFi 条件下批量上传
// 对齐方案 §4.5「后台不保证即时，必须提供手动立即备份」

import Foundation
import BackgroundTasks

enum BackgroundSync {
    static let taskIdentifier = "com.photovault.backup"

    /// 在 AppDelegate / App init 中调用
    static func register() {
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: taskIdentifier,
            using: nil
        ) { task in
            handle(task: task as? BGProcessingTask)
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

    private static func handle(task: BGProcessingTask?) {
        guard let task else { return }
        task.expirationHandler = {
            // 系统即将终止：保存队列状态，下次续传
            task.setTaskCompleted(success: false)
        }
        // TODO(Xcode): 注入 AppSession + BackupUseCase，批量处理 pendingUploads()
        // 注意：这里不能假设能完成，必须在 expirationHandler 里安全收尾
        task.setTaskCompleted(success: true)
        schedule()
    }
}
