import SwiftUI

struct SettingsView: View {
    @Environment(AccountStore.self) private var store
    @State private var invite = ""
    @State private var status = ""
    @State private var update: AvailableUpdate?
    @State private var working = false

    var body: some View {
        List {
            if let user = store.account {
                Section {
                    Label(user.name, systemImage: "person.crop.circle").font(.title2.bold())
                    LabeledContent("累计阅读", value: "\(store.state.time / 60) 分钟")
                    LabeledContent("读过", value: "\(store.recent.count) 本")
                    LabeledContent("笔记和书签", value: "\(store.state.notes.count) 条")
                }
                Section("阅读进度") {
                    ForEach(store.recent.sorted { progress($0) > progress($1) }.prefix(10)) { book in
                        Button { store.open(book) } label: {
                            LabeledContent(book.t, value: "\(progress(book))%")
                        }
                    }
                }
                if user.role == "admin" {
                    Section("邀请读者") {
                        Button("生成邀请码") {
                            Task {
                                guard let api = store.client else { return }
                                working = true
                                defer { working = false }
                                do {
                                    struct Code: Decodable { let code: String }
                                    let result: Code = try await api.fetch("invite", method: "POST", body: Data("{}".utf8))
                                    invite = result.code
                                } catch { status = error.localizedDescription }
                            }
                        }.disabled(working)
                        if !invite.isEmpty {
                            Text(invite).font(.body.monospaced()).textSelection(.enabled)
                            Button("复制邀请码") { UIPasteboard.general.string = invite }
                            Text("7 天内有效，仅可使用一次。").font(.caption)
                        }
                    }
                }
                Button("退出登录", role: .destructive) {
                    invite = ""
                    Task { await store.logout() }
                }.disabled(store.busy || store.saving)
            } else { Button("登录或设置服务地址") { store.login = true } }
            Section("EnjoyBook") {
                LabeledContent("版本", value: AppUpdateChecker.currentVersion)
                Button("检查更新") {
                    Task {
                        guard let site = store.client?.site else { return }
                        do {
                            update = try await AppUpdateChecker.check(site: site)
                            status = update == nil ? "已是最新版本" : ""
                        } catch { status = "更新源暂不可用" }
                    }
                }
                if let update { Link("安装 \(update.version)", destination: update.sourcePageURL) }
                if !status.isEmpty { Text(status).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("我")
        .onChange(of: store.account?.uid) { invite = "" }
    }

    private func progress(_ book: Book) -> Int { store.state.pos[book.i]?.pct ?? 0 }
}
