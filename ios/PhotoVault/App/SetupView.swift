// ⚠️ 未在本机编译，需在 Mac/Xcode 验证
// SetupView.swift — 首次启动配置：录入 Worker 地址 + APP_TOKEN，存 Keychain
// 设计要点：token 不写死在程序里；用户输入一次后存 iOS Keychain，
// 之后 App 自动读取。明文不进 UserDefaults / plist / 源码。

import SwiftUI
import PhotoVaultCore

struct SetupView: View {
    @ObservedObject var session: AppSession
    @State private var workerURL = "https://sign.photovault.cc.cd"
    @State private var token = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("首次使用需要连接你的签名服务。地址和你设置的 token 只保存在本机钥匙串（Keychain），不会写进程序或上传。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("签名服务") {
                    TextField("Worker 地址（https://）", text: $workerURL)
                        .textContentType(.URL)
                        .autocapitalization(.none)
                        .keyboardType(.URL)
                    SecureField("APP_TOKEN", text: $token)
                        .textContentType(.password)
                        .autocapitalization(.none)
                }

                Section {
                    Button("完成配置") {
                        session.configure(workerURL: workerURL.trimmingCharacters(in: .whitespaces),
                                          token: token.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(token.isEmpty)
                }

                if let err = session.errorMessage {
                    Section {
                        Text(err).font(.caption).foregroundStyle(.red)
                    }
                }

                Section {
                    Text("token 是你部署 Worker 时用 `wrangler secret put APP_TOKEN` 设的那串值。忘了可去 Cloudflare Worker 的 Settings → Secrets 重新设置。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("云相册设置")
        }
    }
}
