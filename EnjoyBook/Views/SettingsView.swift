import SwiftUI

struct SettingsView: View {
    @Environment(AccountStore.self) private var store
    @State private var invite = ""
    @State private var status = ""
    @State private var update: AvailableUpdate?
    @State private var working = false

    var body: some View {
        ScrollView {
            if let user = store.account {
                VStack(spacing: 16) {
                    HStack(spacing: 18) {
                        Text(String(user.name.prefix(1)).uppercased()).font(.system(size: 30, weight: .bold))
                            .frame(width: 66, height: 66).icePill(true)
                        VStack(alignment: .leading, spacing: 8) {
                            Text(user.name).font(.system(size: 20, weight: .bold))
                            Text(user.role == "admin" ? "管理员" : "读者").font(.system(size: 14)).foregroundStyle(Glacier.detail)
                        }
                        Spacer()
                    }.padding(.vertical, 9)
                    HStack {
                        Button { store.shelfRecent = true; store.select(2) } label: { metric("阅读分钟", store.state.time / 60) }
                        Button { store.shelfRecent = false; store.select(2) } label: { metric("书架藏书", store.state.shelf.count) }
                        NavigationLink { NotesView() } label: { metric("笔记与书签", store.state.notes.count) }
                    }.padding(.vertical, 18).background(.white, in: RoundedRectangle(cornerRadius: 13))
                    WeekChart()
                    VStack(spacing: 0) {
                        NavigationLink { readingRank } label: { row("trophy", "我的阅读榜单") }
                        Button { store.shelfRecent = true; store.select(2) } label: { row("history", "最近阅读") }
                        NavigationLink { NotesView() } label: { row("notebook-pen", "读书笔记") }
                        updates
                        if user.role == "admin" { invitations }
                    }.padding(.vertical, 12).background(.white, in: RoundedRectangle(cornerRadius: 13))
                    Button {
                        invite = ""
                        Task { await store.logout() }
                    } label: {
                        HStack { Glyph("log-out", 17); Text("退出登录") }.font(.system(size: 15)).foregroundStyle(Glacier.detail)
                            .frame(height: 44)
                    }.disabled(store.busy || store.saving)
                }
                .buttonStyle(.plain).padding(18).frame(maxWidth: 720)
            }
        }
        .onChange(of: store.account?.uid) { invite = "" }
    }

    @ViewBuilder private var invitations: some View {
        Button {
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
        } label: { row("ticket", "生成邀请码") }.disabled(working)
        if !invite.isEmpty {
            Text(invite).font(.body.monospaced()).textSelection(.enabled)
            Button("复制邀请码") { UIPasteboard.general.string = invite }
            Text("7 天内有效，仅可使用一次。").font(.caption)
        }
    }

    @ViewBuilder private var updates: some View {
        Button {
            Task {
                guard let site = store.client?.site else { return }
                do {
                    update = try await AppUpdateChecker.check(site: site)
                    status = update == nil ? "已是最新版本" : ""
                } catch { status = "更新源暂不可用" }
            }
        } label: { row("smartphone", "检查更新 · " + AppUpdateChecker.currentVersion) }
        if let update { Link("安装 \(update.version)", destination: update.sourcePageURL) }
        if !status.isEmpty { Text(status).foregroundStyle(.secondary) }
    }

    private var readingRank: some View {
        List(store.recent.sorted { progress($0) > progress($1) }) { book in
            Button { store.open(book) } label: {
                LabeledContent(book.t, value: "\(progress(book))%")
            }
        }
        .overlay { if store.recent.isEmpty { Text("暂无阅读记录").foregroundStyle(Glacier.detail) } }
        .scrollContentBackground(.hidden).background(Glacier.background.ignoresSafeArea())
        .navigationTitle("我的阅读榜单").navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ icon: String, _ name: String) -> some View {
        HStack(spacing: 13) {
            Glyph(icon, 18)
            Text(name).font(.system(size: 15)).foregroundStyle(Glacier.ink)
            Spacer()
            Glyph("chevron-right", 17).foregroundStyle(Color(rgb: 0xA4B0C2))
        }.padding(.horizontal, 22).frame(height: 52).contentShape(Rectangle())
    }

    private func metric(_ title: String, _ count: Int) -> some View {
        VStack(spacing: 10) {
            Text(String(count)).font(.system(size: 23, weight: .bold))
            Text(title).font(.system(size: 13)).foregroundStyle(Glacier.muted)
        }.frame(maxWidth: .infinity)
    }

    private func progress(_ book: Book) -> Int { store.state.pos[book.i]?.pct ?? 0 }
}

private struct WeekChart: View {
    @Environment(AccountStore.self) private var store
    private let labels = ["周一","周二","周三","周四","周五","周六","周日"]
    var body: some View {
        let seconds = store.week
        let peak = max(seconds.max() ?? 0, 1)
        VStack(spacing: 18) {
            HStack {
                Text("本周阅读").font(.system(size: 16, weight: .bold)).foregroundStyle(Glacier.title)
                Spacer()
                Text("\(seconds.reduce(0, +) / 60) 分钟").font(.system(size: 14)).foregroundStyle(Glacier.muted)
            }
            HStack {
                ForEach(labels.indices, id: \.self) { day in
                    let value = seconds[day]
                    VStack(spacing: 8) {
                        Text(value > 0 ? String(max(1, value / 60)) : "—")
                        Capsule().fill(Color(rgb: 0xEDF3FA)).frame(width: 16, height: 68)
                            .overlay(alignment: .bottom) {
                                Capsule().fill(Glacier.action).frame(width: 16, height: 68 * CGFloat(value) / CGFloat(peak))
                            }
                        Text(labels[day])
                    }.font(.system(size: 12)).foregroundStyle(Glacier.detail).frame(maxWidth: .infinity)
                }
            }
        }.padding(18).background(.white.opacity(0.87), in: RoundedRectangle(cornerRadius: 20))
            .shadow(color: Glacier.nav.opacity(0.04), radius: 9, y: 4)
    }
}
