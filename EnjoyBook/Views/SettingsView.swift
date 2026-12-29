import SwiftUI
import PhotosUI

struct SettingsView: View {
    @Environment(AccountStore.self) private var store
    @State private var avatar = false
    @State private var inviteCodes: [Int: String] = [:]
    @State private var status = ""
    @State private var update: AvailableUpdate?
    @State private var checking = false
    @State private var confirmLogout = false

    var body: some View {
        ScrollView {
            if let user = store.account {
                VStack(spacing: 16) {
                    HStack(spacing: 18) {
                        Button { avatar = true } label: {
                            ProfileFace(size: 66)
                                .overlay(alignment: .bottomTrailing) {
                                    Glyph("camera", 14).foregroundStyle(Glacier.detail)
                                        .padding(5).background(.white, in: Circle()).shadow(color: .black.opacity(0.12), radius: 4)
                                }
                        }.accessibilityLabel("更换个人头像")
                        VStack(alignment: .leading, spacing: 8) {
                            Text(user.name).font(.system(size: 20, weight: .bold))
                            Text(user.role == "admin" ? "管理员" : "读者").font(.system(size: 14)).foregroundStyle(Glacier.detail)
                        }
                        Spacer()
                    }.padding(.vertical, 9)
                    HStack {
                        NavigationLink { RecentReadingView() } label: { metric("阅读分钟", store.browsing.time / 60) }
                        Button { store.showShelf() } label: { metric("书架藏书", store.browsing.shelf.count) }
                        NavigationLink { NotesView() } label: { metric("笔记与书签", store.browsing.notes.count) }
                    }.padding(.vertical, 18).liquid(RoundedRectangle(cornerRadius: 18))
                    WeekChart()
                    VStack(spacing: 0) {
                        NavigationLink { ReadingRankView() } label: { row("trophy", "我的阅读榜单") }
                        NavigationLink { RecentReadingView() } label: { row("history", "最近阅读") }
                        NavigationLink { NotesView() } label: { row("notebook-pen", "读书笔记") }
                        updates
                        if user.role == "admin" {
                            NavigationLink { InvitationManager(codes: $inviteCodes) } label: { row("ticket", "邀请码") }
                        }
                    }.padding(.vertical, 12).liquid(RoundedRectangle(cornerRadius: 18))
                    Button {
                        confirmLogout = true
                    } label: {
                        HStack { Glyph("log-out", 17); Text("退出登录") }.font(.system(size: 15)).foregroundStyle(Glacier.detail)
                            .frame(height: 44)
                    }.disabled(store.busy || store.saving || checking)
                    .confirmationDialog("退出当前账号？", isPresented: $confirmLogout, titleVisibility: .visible) {
                        Button("退出登录", role: .destructive) { Task { await store.logout() } }
                        Button("取消", role: .cancel) {}
                    }
                }
                .buttonStyle(.glacier).padding(18).frame(maxWidth: 720)
            }
        }
        .sheet(isPresented: $avatar) { AvatarPanel().buttonStyle(.glacier).scrollIndicators(.hidden).preferredColorScheme(.light) }
        .task(id: status) {
            guard !status.isEmpty else { return }
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            status = ""
        }
        // Only transient UI needs to observe departure from this tab.
        .onChange(of: status.isEmpty && !confirmLogout ? 3 : store.tab) { _, tab in
            if tab != 3 { status = ""; confirmLogout = false }
        }
        .onChange(of: store.account?.uid) {
            inviteCodes.removeAll()
            update = nil
            status = ""
        }
        .onChange(of: store.account?.role) {
            if store.account?.role != "admin" { inviteCodes.removeAll() }
        }
    }

    @ViewBuilder private var updates: some View {
        Button {
            Task {
                guard !checking, let site = store.client?.site else { return }
                checking = true
                status = ""
                update = nil
                defer { checking = false }
                do {
                    update = try await AppUpdateChecker.check(site: site)
                    status = update == nil ? "已是最新版本" : ""
                } catch { status = "更新源暂不可用" }
            }
        } label: { row("smartphone", checking ? "正在检查…" : "检查更新", detail: AppUpdateChecker.currentVersion) }
        .disabled(checking)
        if let update { Link("安装 \(update.version)", destination: update.sourcePageURL)
            .font(.subheadline.bold()).padding(.horizontal, 22).frame(height: 44).icePill(true) }
        if !status.isEmpty { Text(status).font(.footnote).foregroundStyle(Glacier.detail).padding(.bottom, 10) }
    }

    private func row(_ icon: String, _ name: String, detail: String? = nil) -> some View {
        HStack(spacing: 13) {
            Glyph(icon, 18)
            Text(name).font(.system(size: 15)).foregroundStyle(Glacier.ink)
            Spacer()
            if let detail { Text(detail).font(.footnote.monospacedDigit()).foregroundStyle(Glacier.detail) }
            Glyph("chevron-right", 17).foregroundStyle(Glacier.muted)
        }.padding(.horizontal, 22).frame(height: 52).contentShape(Rectangle())
    }

    private func metric(_ title: String, _ count: Int) -> some View {
        VStack(spacing: 10) {
            Text(String(count)).font(.system(size: 23, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
            Text(title).font(.system(size: 13)).foregroundStyle(Glacier.muted)
        }.frame(maxWidth: .infinity, minHeight: 52).contentShape(Rectangle())
            .accessibilityElement(children: .ignore).accessibilityLabel(title).accessibilityValue(String(count))
    }
}

private struct InviteRecord: Decodable, Identifiable {
    let id: Int
    let tail: String?
    let created, expires: Int
    let status: String
    let changed: Int?

    var label: String {
        switch status {
        case "active": "可使用"
        case "used": "已使用"
        case "expired": "已过期"
        case "revoked": "已撤销"
        default: "未知状态"
        }
    }

    var tint: Color {
        switch status {
        case "active": Glacier.action
        case "used": Color(rgb: 0x216849)
        case "revoked": Glacier.error
        default: Glacier.detail
        }
    }

    func date(_ seconds: Int) -> String {
        Date(timeIntervalSince1970: TimeInterval(seconds))
            .formatted(.dateTime.year().month(.twoDigits).day(.twoDigits).hour().minute())
    }

    var timeline: String {
        switch status {
        case "used": changed.map { date($0) + " 使用" } ?? "已使用"
        case "revoked": changed.map { date($0) + " 撤销" } ?? "已撤销"
        default: date(expires) + " 到期"
        }
    }
}

private struct InviteResponse: Decodable {
    let items: [InviteRecord]
    let id: Int?
    let code: String?
}

private struct InvitationManager: View {
    @Environment(AccountStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var codes: [Int: String]
    @State private var expanded = true
    @State private var records: [InviteRecord] = []
    @State private var pending: InviteRecord?
    @State private var busy = false
    @State private var generating = false
    @State private var loaded = false
    @State private var issue = ""
    @State private var copied: Int?
    @State private var filter = "全部"
    private let filters = ["全部", "可使用", "已使用", "已过期", "已撤销"]

    private var visible: [InviteRecord] {
        filter == "全部" ? records : records.filter { $0.label == filter }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                composer
                HStack {
                    Text("邀请记录").font(.headline)
                    Text("\(visible.count)").font(.subheadline.monospacedDigit()).foregroundStyle(Glacier.muted)
                    Spacer()
                    Menu {
                        Picker("状态", selection: $filter) {
                            ForEach(filters, id: \.self) { Text($0).tag($0) }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(filter == "全部" ? "全部状态" : filter)
                            Glyph("chevron-down", 14)
                        }.font(.subheadline).foregroundStyle(Glacier.action)
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                }.padding(.bottom, -6)
                if !issue.isEmpty {
                    HStack {
                        Text(issue).font(.footnote).foregroundStyle(Glacier.error)
                        Spacer()
                        Button("刷新") { Task { await request() } }.frame(minHeight: 44).disabled(busy)
                    }
                }
                if !loaded && busy {
                    ProgressView().frame(maxWidth: .infinity).padding()
                } else if loaded && visible.isEmpty {
                    Text(records.isEmpty ? "还没有生成过邀请码" : "没有符合条件的记录")
                        .foregroundStyle(Glacier.muted).frame(maxWidth: .infinity).padding(.vertical, 36)
                }
                ForEach(visible) { item in record(item) }
            }
            .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 18).frame(maxWidth: 720)
        }
        .foregroundStyle(Glacier.ink)
        .background(Glacier.background.ignoresSafeArea())
        .navigationTitle("邀请码").navigationBarTitleDisplayMode(.inline)
        .task { await request() }
        .refreshable { await request() }
        .onChange(of: scenePhase) { if scenePhase == .active { Task { await request() } } }
        .onChange(of: filter) { copied = nil }
        .onDisappear { copied = nil; pending = nil }
        .task(id: copied) {
            guard copied != nil else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { copied = nil }
        }
        .alert("撤销邀请码 #\(pending?.id ?? 0)？", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }
        ), presenting: pending) { item in
            Button("撤销", role: .destructive) { Task { await request("invite-revoke", id: item.id) } }
            Button("取消", role: .cancel) {}
        } message: { _ in Text("撤销后，这个邀请码将无法用于注册。") }
    }

    private var composer: some View {
        HStack(spacing: 10) {
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { expanded.toggle() }
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 7) {
                        Glyph("ticket", 18).foregroundStyle(Glacier.action)
                        Text("邀请新读者").font(.headline)
                        Glyph("chevron-right", 14).rotationEffect(.degrees(expanded ? 90 : 0))
                            .foregroundStyle(Glacier.muted)
                    }
                    if expanded {
                        Text("7 天有效 · 仅可使用一次").font(.footnote).foregroundStyle(Glacier.detail)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.glacier).accessibilityValue(expanded ? "已展开" : "已收起")
            if expanded {
                Button {
                    Task { await request("invite") }
                } label: {
                    HStack(spacing: 5) {
                        if generating { ProgressView().controlSize(.small) }
                        else { Image(systemName: "plus").font(.system(size: 13, weight: .semibold)) }
                        Text(generating ? "生成中" : "生成")
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .padding(.horizontal, 15).frame(height: 36).icePill(true)
                    .frame(minHeight: 44).fixedSize().contentShape(Rectangle())
                }.buttonStyle(.glacierSurface).disabled(busy || !loaded)
                    .accessibilityLabel(generating ? "正在生成邀请码" : "生成邀请码")
            }
        }.padding(.horizontal, 16).padding(.vertical, expanded ? 12 : 6)
            .liquid(RoundedRectangle(cornerRadius: 20))
    }

    private func revokeButton(_ item: InviteRecord) -> some View {
        Button { pending = item } label: {
            Text("撤销").frame(minWidth: 48, minHeight: 44, alignment: .trailing)
                .foregroundStyle(Glacier.error).contentShape(Rectangle())
        }.buttonStyle(.glacier).font(.system(size: 14, weight: .semibold)).disabled(busy)
            .accessibilityLabel("撤销邀请码 #\(item.id)")
    }

    private func record(_ item: InviteRecord) -> some View {
        let active = item.status == "active"
        let code = active ? codes[item.id] : nil
        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("邀请码 #\(item.id)").font(.system(size: 15, weight: .semibold))
                if let tail = item.tail, code == nil {
                    Text("•••• " + tail).font(.footnote.monospaced()).foregroundStyle(Glacier.detail)
                }
                Spacer(minLength: 2)
                Text(item.label).font(.caption.bold()).foregroundStyle(item.tint)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(item.tint.opacity(0.09), in: Capsule())
            }
            if let code {
                Text(code).font(.system(size: 16, weight: .medium, design: .monospaced))
                    .lineLimit(1).minimumScaleFactor(0.68).textSelection(.enabled).privacySensitive()
                Text("请及时复制，完整码仅本次可见。").font(.footnote).foregroundStyle(Glacier.detail)
            }
            HStack {
                Text(item.timeline).font(.footnote.monospacedDigit()).foregroundStyle(Glacier.detail)
                if active && code == nil {
                    Spacer(minLength: 0)
                    revokeButton(item).padding(.vertical, -8)
                }
            }
            if let code {
                HStack {
                    Button {
                        UIPasteboard.general.string = code
                        copied = item.id
                    } label: {
                        HStack(spacing: 5) {
                            Glyph(copied == item.id ? "check" : "copy", 16)
                            Text(copied == item.id ? "已复制" : "复制邀请码")
                        }.padding(.horizontal, 14).frame(height: 36).icePill(true)
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.glacierSurface).font(.system(size: 14, weight: .semibold))
                    Spacer()
                    revokeButton(item)
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 13)
        .background(.white.opacity(0.84), in: RoundedRectangle(cornerRadius: 18))
    }

    private func request(_ path: String = "invites", id: Int? = nil) async {
        guard !busy, let user = store.account, user.role == "admin", let api = store.client else { return }
        busy = true
        generating = path == "invite"
        issue = ""
        defer { busy = false; generating = false }
        do {
            let data = try JSONEncoder().encode(id.map { ["id": $0] } ?? [:])
            let result: InviteResponse = try await api.fetch(path, method: path == "invites" ? "GET" : "POST",
                                                             body: path == "invites" ? nil : data)
            guard store.account?.uid == user.uid, store.account?.role == "admin" else { return }
            records = result.items
            loaded = true
            let active = Set(records.filter { $0.status == "active" }.map(\.id))
            codes = codes.filter { active.contains($0.key) }
            if let code = result.code, let key = result.id {
                codes[key] = code
                copied = nil
                filter = "全部"
            }
            if id != nil { filter = "全部" }
        } catch {
            if Task.isCancelled { return }
            if case ServiceError.http(409) = error, path == "invite-revoke" {
                busy = false
                await request()
                if issue.isEmpty { issue = "邀请码状态已变化，列表已更新。" }
            } else {
                issue = error.localizedDescription
            }
        }
    }
}

struct ReadingRankView: View {
    @Environment(AccountStore.self) private var store
    var body: some View {
        let positions = store.browsing.pos
        let books = positions.keys.sorted { lhs, rhs in
            let left = positions[lhs], right = positions[rhs]
            let a = left?.pct ?? 0, b = right?.pct ?? 0
            return a == b ? (left?.at ?? 0) > (right?.at ?? 0) : a > b
        }.compactMap { store.book($0) }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                Text(books.isEmpty ? "开始阅读后，这里会按进度记录你读过的每一本书" :
                        "共 \(books.count) 本已读作品　·　按阅读进度排序")
                    .font(.subheadline).foregroundStyle(Glacier.detail)
                if books.isEmpty {
                    ContentUnavailableView {
                        VStack(spacing: 18) {
                            Glyph("trophy", 48).foregroundStyle(Color(rgb: 0x60AAFF))
                            Text("从第一本书开始").font(.title3.bold())
                        }
                    } description: { Text("打开任意图书开始阅读，你的阅读进度榜单会自动生成。") }
                    actions: { BrowseLibraryButton() }
                    .padding(.top, 70)
                }
                ForEach(books.indices, id: \.self) { index in
                    BookRow(book: books[index], order: index + 1, progress: progress(books[index]))
                        .padding(.horizontal, 15).background(.white.opacity(0.83), in: RoundedRectangle(cornerRadius: 16))
                }
            }.padding(18).frame(maxWidth: 760)
        }
        .background(Glacier.background.ignoresSafeArea()).navigationTitle("我的阅读榜单")
    }

    private func progress(_ book: Book) -> Int { store.browsing.pos[book.i]?.pct ?? 0 }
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
                        Text(value > 0 ? String(max(1, value / 60)) : "—").monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
                        Capsule().fill(Glacier.track).frame(width: 16, height: 68)
                            .overlay(alignment: .bottom) {
                                Capsule().fill(Glacier.progress).frame(width: 16, height: value > 0 ? max(4, 68 * CGFloat(value) / CGFloat(peak)) : 0)
                            }
                        Text(labels[day])
                    }.font(.system(size: 12)).foregroundStyle(Glacier.detail).frame(maxWidth: .infinity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(labels[day])
                        .accessibilityValue("\(value / 60) 分 \(value % 60) 秒")
                }
            }
        }.padding(18).liquid(RoundedRectangle(cornerRadius: 20))
    }
}

struct ProfileFace: View {
    static let palettes: [(id: String, name: String, top: Int, bottom: Int, text: Int)] = [
        ("glacier","冰川蓝",0xFFFFFF,0xBFE8FF,0x1855B0), ("amber","暖笺金",0xFFFAF0,0xF3D8A7,0x7C5319),
        ("bamboo","青竹翠",0xF3FCF6,0xBFE6CC,0x1E6246), ("blush","藕粉霞",0xFFF6F6,0xF4C7CC,0x8B3746),
        ("indigo","墨海蓝",0x334E70,0x18283E,0xE4F1FF), ("iris","薰衣草",0xF9F5FF,0xD6C6FA,0x50368C)
    ]
    @Environment(AccountStore.self) private var store
    let size: CGFloat
    var preview: String?
    @State private var decoded: (String, UIImage)?
    private var value: String {
        if let preview { return "preset:" + preview }
        if case let .string(string) = store.browsing.prefs["avatar"] { return string }
        return ""
    }
    var body: some View {
        let value = self.value
        let color = Self.palettes.first { "preset:" + $0.id == value } ?? Self.palettes[0]
        ZStack {
            LinearGradient(colors: [Color(rgb: color.top), Color(rgb: color.bottom)], startPoint: .topLeading, endPoint: .bottomTrailing)
            if let decoded, decoded.0 == value {
                Image(uiImage: decoded.1).resizable().scaledToFill()
            } else {
                Text(String((store.account?.name ?? "读").prefix(1)).uppercased())
                    .font(.system(size: size * 0.46, weight: .bold)).foregroundStyle(Color(rgb: color.text))
            }
        }
        .task(id: value) {
            guard value.hasPrefix("data:image/") else { decoded = nil; return }
            if decoded?.0 == value { return }
            let avatar = await Task.detached(priority: .utility) { () -> UIImage? in
                guard let encoded = value.split(separator: ",").last,
                      let data = Data(base64Encoded: String(encoded)), let image = UIImage(data: data) else { return nil }
                return image.preparingForDisplay() ?? image
            }.value
            if let avatar, !Task.isCancelled { decoded = (value, avatar) }
        }
        .frame(width: size, height: size).clipShape(Circle())
        .overlay(Circle().strokeBorder(.white.opacity(0.8)))
        .shadow(color: Glacier.action.opacity(0.13), radius: 6, y: 3)
    }
}

private struct AvatarPanel: View {
    @Environment(AccountStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var photo: PhotosPickerItem?
    @State private var failed = false

    private func set(_ value: String) {
        store.change { $0.prefs["avatar"] = .string(value) }
        failed = false
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("个人头像").font(.title3.bold())
                    Spacer()
                    SheetCloseButton { dismiss() }
                }
                HStack(spacing: 16) {
                    ProfileFace(size: 72)
                    VStack(alignment: .leading, spacing: 9) {
                        Text(store.account?.name ?? "").font(.headline)
                        Text("更换后会同步到你的所有登录设备").font(.caption).foregroundStyle(Glacier.detail)
                        HStack {
                            PhotosPicker(selection: $photo, matching: .images) {
                                Text("上传照片")
                            }.padding(10).icePill(true)
                            Button { set("") } label: { Text("恢复默认").padding(10).icePill(false) }
                        }.buttonStyle(.glacierSurface).font(.subheadline)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(14)
                    .background(Glacier.ice.opacity(0.58), in: RoundedRectangle(cornerRadius: 16))
                if failed { Text("图片无法读取，请换一张试试。").font(.footnote).foregroundStyle(Glacier.error) }
                Text("或选择配色头像").font(.subheadline).foregroundStyle(Glacier.detail)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 15) {
                    ForEach(ProfileFace.palettes.indices, id: \.self) { i in
                        let color = ProfileFace.palettes[i]
                        let active = store.browsing.prefs["avatar"] == .string("preset:" + color.id)
                        Button { set("preset:" + color.id) } label: {
                            VStack {
                                ProfileFace(size: 48, preview: color.id)
                                    .overlay(Circle().strokeBorder(active ? Glacier.action : .clear, lineWidth: 2))
                                Text(color.name).font(.caption).foregroundStyle(Glacier.detail)
                            }
                        }.accessibilityAddTraits(active ? .isSelected : [])
                    }
                }
            }.padding(20)
        }
        .presentationDragIndicator(.hidden)
        .presentationDetents([.height(460), .large])
        .task(id: photo) {
            guard let photo else { return }
            failed = false
            guard let data = try? await photo.loadTransferable(type: Data.self), !Task.isCancelled,
                  let image = UIImage(data: data), let small = await image.byPreparingThumbnail(ofSize: CGSize(width: 220, height: 220)),
                  let jpg = small.jpegData(compressionQuality: 0.72), jpg.count <= 48_750 else { if !Task.isCancelled { failed = true }; return }
            if !Task.isCancelled { set("data:image/jpeg;base64," + jpg.base64EncodedString()) }
        }
    }
}
