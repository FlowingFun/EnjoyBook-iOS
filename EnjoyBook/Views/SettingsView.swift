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
                    HStack {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(user.name).font(.title2.bold()).foregroundStyle(Glacier.title)
                            Text(user.role == "admin" ? "管理员" : "读者").font(.subheadline).foregroundStyle(Glacier.detail)
                        }
                        Spacer()
                        Glyph("user-round", 32).frame(width: 64, height: 64).icePill(true)
                    }
                    HStack {
                        Button { store.shelfRecent = true; store.select(2) } label: { metric("阅读分钟", store.state.time / 60) }
                        Button { store.shelfRecent = false; store.select(2) } label: { metric("书架藏书", store.state.shelf.count) }
                        NavigationLink { NotesView() } label: { metric("笔记与书签", store.state.notes.count) }
                    }.buttonStyle(.plain)
                }
                Section {
                    NavigationLink { NotesView() } label: { Label("读书笔记", image: "eb-notebook-pen") }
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
            } else { Button("登录海盐阅读") { store.login = true } }
            Section("海盐阅读") {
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
        .scrollContentBackground(.hidden)
        .navigationTitle("我")
        .onChange(of: store.account?.uid) { invite = "" }
    }

    private func metric(_ name: String, _ value: Int) -> some View {
        VStack(spacing: 5) {
            Text(String(value)).font(.title3.bold()).foregroundStyle(Glacier.title)
            Text(name).font(.caption).foregroundStyle(Glacier.detail)
        }.frame(maxWidth: .infinity)
    }

    private func progress(_ book: Book) -> Int { store.state.pos[book.i]?.pct ?? 0 }
}
