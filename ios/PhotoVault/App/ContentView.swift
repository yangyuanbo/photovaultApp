// ⚠️ 未在本机编译，需在 Mac/Xcode 验证
// ContentView.swift — MVP 最小 UI：相册网格 + 上传按钮 + 恢复包导出入口
// 纯 UI 骨架；真实图片网格/播放器需 Xcode 里接 PHImageManager 与缓存。

import SwiftUI

struct LockView: View {
    @ObservedObject var session: AppSession
    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "lock.shield")
                .font(.system(size: 64))
                .foregroundStyle(.blue)
            Text("云相册").font(.title2)
            if let err = session.errorMessage {
                Text(err).font(.caption).foregroundStyle(.red)
            }
            Button("解锁（Face ID）") {
                Task { await session.unlock() }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
        .onAppear { session.bootstrap() }
    }
}

struct ContentView: View {
    @ObservedObject var session: AppSession
    @State private var showRecoveryExport = false
    @State private var showBackupList = false
    @State private var backupResult: String?
    @State private var isBackingUp = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Image(systemName: "photo.stack")
                    .font(.system(size: 56))
                    .foregroundStyle(.teal)
                Text("备份就绪").font(.title3)
                Text("照片在本地加密后上传，云端只存密文。")
                    .font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                Button(isBackingUp ? "备份中…" : "立即备份") {
                    isBackingUp = true
                    Task {
                        let r = await BackgroundSync.runNow(session: session)
                        backupResult = "成功 \(r.succeeded) / 失败 \(r.failed)"
                        isBackingUp = false
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isBackingUp)

                if let backupResult { Text(backupResult).font(.caption) }

                Button("查看/恢复备份") { showBackupList = true }
                    .buttonStyle(.bordered)

                Button("导出恢复包") { showRecoveryExport = true }
                    .buttonStyle(.bordered)

                Button("锁定") { session.lock() }
                    .buttonStyle(.bordered)
            }
            .padding()
            .navigationTitle("云相册")
            .sheet(isPresented: $showBackupList) {
                BackupListView(session: session)
            }
            .sheet(isPresented: $showRecoveryExport) {
                RecoveryExportView(session: session)
            }
        }
    }
}

struct RecoveryExportView: View {
    @ObservedObject var session: AppSession
    @State private var password = ""
    @State private var message = ""
    @State private var shareURL: URL?

    var body: some View {
        VStack(spacing: 16) {
            Text("恢复包").font(.headline)
            Text("设置一个你记得住的恢复密码。恢复包需存到手机以外的地方（打印 / 密码管理器 / 可信的人）。")
                .font(.caption).foregroundStyle(.secondary)
            SecureField("恢复密码", text: $password).textFieldStyle(.roundedBorder)
            Button("生成恢复包") {
                do {
                    let data = try session.exportRecoveryPack(password: password)
                    // 写到临时文件，交给系统分享面板（用户存到文件App/密码管理器）
                    let url = FileManager.default.temporaryDirectory
                        .appendingPathComponent("photovault-recovery.json")
                    try data.write(to: url)
                    shareURL = url
                    message = "请在分享面板中存到手机外。"
                } catch {
                    message = "失败：\(error.localizedDescription)"
                }
            }
            .buttonStyle(.borderedProminent)
            if let shareURL {
                ShareLink(item: shareURL) { Label("分享恢复包", systemImage: "square.and.arrow.up") }
            }
            Text(message).font(.caption).foregroundStyle(.secondary)
        }
        .padding()
    }
}
