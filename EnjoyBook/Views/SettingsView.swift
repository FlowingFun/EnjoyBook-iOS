import SwiftUI
import PhotosUI

struct SettingsView: View {
    @Environment(AccountStore.self) private var store
    @State private var avatar = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var inviteExpanded = false
    @State private var invite = ""
    @State private var status = ""
    @State private var update: AvailableUpdate?
    @State private var working = false
    @State private var checking = false
    @State private var copied = false
    @State private var inviteError = ""
    @State private var confirmLogout = false

    var body: some View {
        ScrollViewReader { proxy in profile(proxy) }
    }

    private func profile(_ proxy: ScrollViewProxy) -> some View {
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
                        if user.role == "admin" { invitations(proxy) }
                    }.padding(.vertical, 12).liquid(RoundedRectangle(cornerRadius: 18))
                    Button {
                        confirmLogout = true
                    } label: {
                        HStack { Glyph("log-out", 17); Text("退出登录") }.font(.system(size: 15)).foregroundStyle(Glacier.detail)
                            .frame(height: 44)
                    }.disabled(store.busy || store.saving || working || checking)
                    .confirmationDialog("退出当前账号？", isPresented: $confirmLogout, titleVisibility: .visible) {
                        Button("退出登录", role: .destructive) { Task { await store.logout() } }
                        Button("取消", role: .cancel) {}
                    }
                    // The floating dock overlays the bottom of the scroll viewport.
                    .padding(.bottom, inviteExpanded ? 80 : 0)
                    .id("invitationEnd")
                }
                .buttonStyle(.plain).padding(18).frame(maxWidth: 720)
            }
        }
        .sheet(isPresented: $avatar) { AvatarPanel().scrollIndicators(.hidden).preferredColorScheme(.light) }
        .onChange(of: store.account?.uid) {
            resetInvitation()
            update = nil
            status = ""
        }
        .onChange(of: store.account?.role) {
            if store.account?.role != "admin" { resetInvitation() }
        }
    }

    private func resetInvitation() {
        inviteExpanded = false
        invite = ""
        inviteError = ""
        copied = false
    }

    private func toggleInvitation() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            inviteExpanded.toggle()
        }
    }

    @ViewBuilder private func invitations(_ proxy: ScrollViewProxy) -> some View {
        Button(action: toggleInvitation) {
            row("ticket", "邀请码", expanded: inviteExpanded)
        }
        .accessibilityValue(inviteExpanded ? "已展开" : "已收起")
        .accessibilityHint(inviteExpanded ? "收起邀请码面板" : "展开后可生成邀请码")
        if inviteExpanded {
            VStack(spacing: 10) {
                if !invite.isEmpty {
                    Text(invite).font(.system(size: 15, weight: .medium, design: .monospaced))
                        .lineLimit(1).minimumScaleFactor(0.7).textSelection(.enabled)
                        .foregroundStyle(Glacier.ink).privacySensitive()
                }
                Text("有效期 7 天，仅可使用一次。").font(.footnote).foregroundStyle(Glacier.detail)
                if !inviteError.isEmpty {
                    Text(inviteError).font(.footnote).foregroundStyle(Glacier.error)
                }
                HStack(spacing: 10) {
                    if !invite.isEmpty {
                        Button {
                            UIPasteboard.general.string = invite
                            copied = true
                        } label: {
                            HStack(spacing: 6) {
                                Glyph(copied ? "check" : "copy", 16)
                                Text(copied ? "已复制" : "复制邀请码")
                            }
                            .frame(maxWidth: .infinity, minHeight: 44).icePill(true).contentShape(Capsule())
                        }
                        .task(id: copied) {
                            guard copied else { return }
                            try? await Task.sleep(for: .seconds(2))
                            if !Task.isCancelled { copied = false }
                        }
                        .onDisappear { copied = false }
                    }
                    Button(action: generateInvitation) {
                        HStack(spacing: 6) {
                            if working { ProgressView().controlSize(.small) }
                            Text(working ? "生成中…" : (invite.isEmpty ? "生成邀请码" : "再生成一个"))
                        }
                        .frame(maxWidth: .infinity, minHeight: 44).icePill(invite.isEmpty).contentShape(Capsule())
                    }.disabled(working)
                }
                .font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(14).frame(maxWidth: .infinity)
            .background(Glacier.ice.opacity(0.36), in: RoundedRectangle(cornerRadius: 16))
            .padding(.horizontal, 16).padding(.bottom, 6)
            .transition(.opacity)
            .task(id: [invite, inviteError]) {
                // Wait for the panel layout before revealing controls near the bottom of a small screen.
                if !reduceMotion { try? await Task.sleep(for: .milliseconds(200)) }
                guard !Task.isCancelled, inviteExpanded else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                    proxy.scrollTo("invitationEnd", anchor: .bottom)
                }
            }
        }
    }

    private func generateInvitation() {
        guard inviteExpanded, !working, let user = store.account, user.role == "admin",
              let api = store.client else { return }
        working = true
        inviteError = ""
        Task {
            defer { working = false }
            do {
                struct Code: Decodable { let code: String }
                let result: Code = try await api.fetch("invite", method: "POST", body: Data("{}".utf8))
                guard store.account?.uid == user.uid, store.account?.role == "admin" else { return }
                invite = result.code
                copied = false
            } catch {
                guard store.account?.uid == user.uid, store.account?.role == "admin" else { return }
                inviteError = error.localizedDescription
            }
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

    private func row(_ icon: String, _ name: String, detail: String? = nil, expanded: Bool = false) -> some View {
        HStack(spacing: 13) {
            Glyph(icon, 18)
            Text(name).font(.system(size: 15)).foregroundStyle(Glacier.ink)
            Spacer()
            if let detail { Text(detail).font(.footnote.monospacedDigit()).foregroundStyle(Glacier.detail) }
            Glyph("chevron-right", 17).foregroundStyle(expanded ? Glacier.action : Glacier.muted)
                .rotationEffect(.degrees(expanded ? 90 : 0))
        }.padding(.horizontal, 22).frame(height: 52).contentShape(Rectangle())
    }

    private func metric(_ title: String, _ count: Int) -> some View {
        VStack(spacing: 10) {
            Text(String(count)).font(.system(size: 23, weight: .bold))
            Text(title).font(.system(size: 13)).foregroundStyle(Glacier.muted)
        }.frame(maxWidth: .infinity)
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
                        Text(value > 0 ? String(max(1, value / 60)) : "—")
                        Capsule().fill(Glacier.track).frame(width: 16, height: 68)
                            .overlay(alignment: .bottom) {
                                Capsule().fill(Glacier.progress).frame(width: 16, height: value > 0 ? max(4, 68 * CGFloat(value) / CGFloat(peak)) : 0)
                            }
                        Text(labels[day])
                    }.font(.system(size: 12)).foregroundStyle(Glacier.detail).frame(maxWidth: .infinity)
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
                        }.buttonStyle(.plain).font(.subheadline)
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
            guard let data = try? await photo.loadTransferable(type: Data.self), !Task.isCancelled,
                  let image = UIImage(data: data), let small = await image.byPreparingThumbnail(ofSize: CGSize(width: 220, height: 220)),
                  let jpg = small.jpegData(compressionQuality: 0.72), jpg.count <= 48_750 else { failed = true; return }
            if !Task.isCancelled { set("data:image/jpeg;base64," + jpg.base64EncodedString()) }
        }
    }
}
