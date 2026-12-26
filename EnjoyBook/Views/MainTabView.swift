import SwiftUI

struct MainTabView: View {
    @Environment(AccountStore.self) private var store
    var body: some View {
        @Bindable var model = store
        NavigationStack {
            Group {
                switch store.tab {
                case 1: LibraryView()
                case 2: ShelfView()
                case 3: SettingsView()
                default: HomeView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(Glacier.ink)
            .background(Glacier.background.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
        }
        .id(store.tab)
        .safeAreaInset(edge: .bottom, spacing: 0) { BookDock() }
        .overlay {
            if store.catalog.books.isEmpty && !store.login {
                if store.busy { ProgressView("正在打开书库…").frame(maxWidth: .infinity, maxHeight: .infinity).background(Glacier.background) }
                else {
                    ContentUnavailableView {
                        Label("连接书库", image: "eb-library")
                    } description: {
                        Text(store.message ?? "正在连接海盐阅读…")
                    } actions: {
                        if !store.usesBundledService { Button("设置服务地址") { store.login = true } }
                        if !store.address.isEmpty { Button("重试") { Task { await store.connect() } } }
                    }.background(Glacier.background)
                }
            }
        }
        .safeAreaInset(edge: .top) {
            if let issue = store.syncIssue {
                Text(issue).font(.caption).foregroundStyle(Glacier.error).padding(8).background(.regularMaterial, in: Capsule())
            }
        }
        .sheet(isPresented: $model.login) { LoginView().preferredColorScheme(.light) }
        .fullScreenCover(item: $model.reading) { reading in
            if let client = store.client { ReaderView(reading: reading, api: client) }
        }
    }

}

private struct BookDock: View {
    @Environment(AccountStore.self) private var store
    private let items = [("book-open", "阅读"), ("layout-grid", "书库"), ("library", "书架"), ("user-round", "我")]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var dragX: CGFloat?

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width / CGFloat(items.count)
            let x = min(max(dragX ?? (CGFloat(store.tab) + 0.5) * width, width / 2), proxy.size.width - width / 2)
            let preview = Int(x / max(1, width))
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Glacier.ice.opacity(dragX == nil ? 0.65 : 0.38))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.8), lineWidth: 1))
                    .frame(width: width, height: 54)
                    .scaleEffect(dragX == nil || reduceMotion ? 1 : 1.09)
                    .offset(x: x - width / 2)
                    .animation(reduceMotion || dragX != nil ? nil : .spring(duration: 0.26, bounce: 0.14), value: x)
                HStack(spacing: 0) {
                    ForEach(items.indices, id: \.self) { i in
                        let active = preview == i
                        Button { store.select(i) } label: {
                            VStack(spacing: 2) {
                                Glyph(items[i].0 + (active ? "-selected" : ""), 22)
                                Text(items[i].1).font(.system(size: 11, weight: active ? .medium : .regular))
                            }
                            .foregroundStyle(active ? Glacier.action : Glacier.nav)
                            .frame(width: width, height: 54)
                            .contentShape(Capsule())
                        }.buttonStyle(.plain).accessibilityAddTraits(store.tab == i ? .isSelected : [])
                    }
                }
            }
            .simultaneousGesture(DragGesture(minimumDistance: 8)
                .updating($dragX) { value, state, _ in
                    if abs(value.translation.width) > abs(value.translation.height) { state = value.location.x }
                }
                .onEnded { value in
                    guard abs(value.translation.width) > abs(value.translation.height) else { return }
                    store.select(min(items.count - 1, max(0, Int(value.location.x / max(1, width)))))
                })
        }
        .frame(height: 54).padding(4).frame(maxWidth: 480)
        .liquid(Capsule(), interactive: true)
        .sensoryFeedback(.selection, trigger: store.tab)
        .padding(.horizontal, 16).padding(.bottom, 6)
    }
}
