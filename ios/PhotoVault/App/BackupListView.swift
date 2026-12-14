// ⚠️ 未在本机编译（Windows 无 Swift），需 CI / Xcode 验证
// BackupListView.swift — 已备份项列表 + 查看（内存解密）/ 下载到相册
// 为 RestoreUseCase 补上 UI 入口，使端到端恢复演练可在真机执行。

import SwiftUI
import PhotoVaultCore

struct BackupListView: View {
    @ObservedObject var session: AppSession
    @State private var records: [AssetRecord] = []
    @State private var errorMessage: String?
    @State private var previewImage: UIImage?
    @State private var previewTitle = ""
    @State private var showPreview = false

    var body: some View {
        NavigationStack {
            Group {
                if records.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "tray").font(.system(size: 48)).foregroundStyle(.secondary)
                        Text("还没有已备份的项目").foregroundStyle(.secondary)
                        Text("先回到首页点「立即备份」。").font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    List(records, id: \.contentHash) { rec in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Image(systemName: rec.mime.hasPrefix("video") ? "video" : "photo")
                                Text(rec.filename).font(.subheadline)
                                Spacer()
                                Text(rec.uploadedAt == nil ? "未上传" : "已备份")
                                    .font(.caption)
                                    .foregroundStyle(rec.uploadedAt == nil ? .orange : .green)
                            }
                            Text(rec.contentHash.prefix(16) + "…")
                                .font(.caption2).foregroundStyle(.secondary)
                            HStack {
                                Button("查看") { Task { await view(rec) } }
                                    .buttonStyle(.bordered)
                                    .disabled(rec.uploadedAt == nil)
                                Button("下载到相册") { Task { await download(rec) } }
                                    .buttonStyle(.bordered)
                                    .disabled(rec.uploadedAt == nil)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle("已备份")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("刷新") { load() }
                }
            }
            .onAppear { load() }
            .alert("提示", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("好", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
            .sheet(isPresented: $showPreview) {
                VStack {
                    if let img = previewImage {
                        Image(uiImage: img).resizable().scaledToFit()
                    } else {
                        Text("不是图片或无法预览").foregroundStyle(.secondary)
                    }
                    Text(previewTitle).font(.caption).padding()
                    Button("关闭") { showPreview = false }.buttonStyle(.borderedProminent)
                }
                .padding()
            }
        }
    }

    private func load() {
        do {
            let all = try FileLocalStore().allAssets()
            records = all.filter { $0.uploadedAt != nil }
        } catch {
            errorMessage = "读取本地记录失败：\(error.localizedDescription)"
        }
    }

    @MainActor
    private func view(_ rec: AssetRecord) async {
        do {
            let useCase = try session.makeRestoreUseCase()
            guard let mk = session.mk else { throw NSError(domain: "PhotoVault", code: -1, userInfo: nil) }
            let data = try await useCase.viewInMemory(contentHash: rec.contentHash, mk: mk)
            previewImage = UIImage(data: data)
            previewTitle = "\(rec.filename) · 内存解密（未写入相册）"
            showPreview = true
        } catch {
            errorMessage = "查看失败：\(error.localizedDescription)"
        }
    }

    @MainActor
    private func download(_ rec: AssetRecord) async {
        do {
            let useCase = try session.makeRestoreUseCase()
            guard let mk = session.mk else { throw NSError(domain: "PhotoVault", code: -1, userInfo: nil) }
            _ = try await useCase.downloadToPhotos(contentHash: rec.contentHash, mk: mk)
            errorMessage = "已下载到系统相册：\(rec.filename)"
        } catch {
            errorMessage = "下载失败：\(error.localizedDescription)"
        }
    }
}
