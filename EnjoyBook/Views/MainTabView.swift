import SwiftUI

struct MainTabView: View {
    @Environment(AccountStore.self) private var store
    var body: some View {
        @Bindable var model = store
        // Each tab owns a stable stack. Selection must not tear down its scroll view.
        VStack(spacing: 0) {
            if let issue = store.syncIssue {
                Text(issue).font(.caption).foregroundStyle(Glacier.error)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(.regularMaterial, in: Capsule())
            }
            TabView(selection: $model.tab) {
                root(HomeView()).tag(0)
                root(LibraryView()).id(store.libraryRoute).tag(1)
                root(ShelfView()).id(store.shelfRoute).tag(2)
                root(SettingsView()).id(store.profileRoute).tag(3)
            }
            .id(store.navigationSession)
            .safeAreaInset(edge: .bottom, spacing: 0) { BookDock() }
        }
        .background(Glacier.background.ignoresSafeArea())
        .scrollIndicators(.hidden)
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
        .sheet(isPresented: $model.login) { LoginView().scrollIndicators(.hidden).preferredColorScheme(.light) }
        .fullScreenCover(item: $model.reading) { reading in
            if let client = store.client { ReaderView(reading: reading, api: client).scrollIndicators(.hidden) }
        }
    }

    private func root<Content: View>(_ content: Content) -> some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .foregroundStyle(Glacier.ink)
                .background(Glacier.background.ignoresSafeArea())
                .toolbar(.hidden, for: .navigationBar)
        }
        .toolbar(.hidden, for: .tabBar)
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
            let preview = min(items.count - 1, Int(x / max(1, width)))
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Glacier.ice.opacity(dragX == nil ? 0.96 : 0.82))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.8), lineWidth: 1))
                    .frame(width: width, height: 54)
                    .scaleEffect(dragX == nil || reduceMotion ? 1 : 1.09)
                    .offset(x: x - width / 2)
                    .animation(reduceMotion || dragX != nil ? nil : .spring(duration: 0.22, bounce: 0.08), value: x)
                HStack(spacing: 0) {
                    ForEach(items.indices, id: \.self) { i in
                        let active = preview == i
                        Button { store.select(i) } label: {
                            DockLabel(icon: items[i].0, title: items[i].1, active: active)
                                .equatable()
                                .frame(width: width, height: 54)
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityAddTraits(store.tab == i ? .isSelected : [])
                    }
                }
            }
            .contentShape(Capsule())
            .highPriorityGesture(DragGesture(minimumDistance: 8)
                .updating($dragX) { value, state, _ in
                    if abs(value.translation.width) > abs(value.translation.height) { state = value.location.x }
                }
                .onEnded { value in
                    guard abs(value.translation.width) > abs(value.translation.height) else { return }
                    store.select(min(items.count - 1, max(0, Int(value.location.x / max(1, width)))))
                })
        }
        .frame(height: 54).padding(4).frame(maxWidth: 480)
        .liquid(Capsule())
        .background(.white.opacity(0.65), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.7), lineWidth: 0.7))
        .sensoryFeedback(.selection, trigger: store.tab)
        .padding(.horizontal, 16).padding(.bottom, 6).padding(.top, 8)
        .background {
            LinearGradient(colors: [.clear, Color(rgb: 0xF6F7F8).opacity(0.65), Color(rgb: 0xFAFAFB)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .bottom).allowsHitTesting(false)
        }
    }
}

// Dragging changes the highlight position continuously, but only two labels
// need to change when the finger crosses into another tab.
private struct DockLabel: View, Equatable {
    let icon: String
    let title: String
    let active: Bool

    var body: some View {
        VStack(spacing: 2) {
            Glyph(icon + (active ? "-selected" : ""), 22)
            Text(title).font(.system(size: 11, weight: active ? .semibold : .medium))
        }
        .foregroundStyle(active ? Glacier.action : Glacier.nav)
    }
}
