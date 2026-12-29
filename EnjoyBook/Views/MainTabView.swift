import SwiftUI

struct MainTabView: View {
    @Environment(AccountStore.self) private var store
    @State private var warmUntil = ContinuousClock.now.advanced(by: .milliseconds(850))

    var body: some View {
        @Bindable var model = store
        // Each tab owns a stable stack. Selection must not tear down its scroll view.
        VStack(spacing: 0) {
            if let issue = store.syncIssue {
                Text(issue).font(.caption).foregroundStyle(Glacier.error)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(.regularMaterial, in: Capsule())
            }
            TabRoots(warmUntil: warmUntil)
                .id(store.navigationSession)
            // Reserve the actual dock height even when a pushed destination resets safe-area insets.
            BookDock().fixedSize(horizontal: false, vertical: true)
        }
        .background(InputDismissal())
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
        .buttonStyle(.glacier)
        .sheet(isPresented: $model.login) { LoginView().scrollIndicators(.hidden).preferredColorScheme(.light) }
        .fullScreenCover(item: $model.reading) { reading in
            if let client = store.client { ReaderView(reading: reading, api: client).scrollIndicators(.hidden) }
        }
    }
}

// Mount each navigation stack on first use. Returning to a tab changes only
// visibility, without detaching its scroll view or restarting image tasks.
private struct TabRoots: View {
    @Environment(AccountStore.self) private var store
    let warmUntil: ContinuousClock.Instant
    @State private var visited: Set<Int> = []

    var body: some View {
        let current = store.tab
        ZStack {
            root(0, current) { HomeView() }
            root(1, current) { LibraryView() }.id(store.libraryRoute)
            root(2, current) { ShelfView() }.id(store.shelfRoute)
            root(3, current) { SettingsView() }.id(store.profileRoute)
        }
        .task(id: store.catalog.books.isEmpty) {
            // Use the launch screen's idle interval for the most common first switch.
            guard !store.catalog.books.isEmpty, current == 0 else { return }
            do { try await Task.sleep(for: .milliseconds(260)) } catch { return }
            if store.tab == 0 && !visited.contains(1) { visited.insert(1) }

            // Use only the existing one-second splash budget. Stagger the
            // account tabs, never extend launch or warm them on reconnect.
            guard store.account != nil, !ProcessInfo.processInfo.isLowPowerModeEnabled else { return }
            for index in [2, 3] {
                do { try await Task.sleep(for: .milliseconds(145)) } catch { return }
                guard ContinuousClock.now < warmUntil, store.tab == 0, !store.login,
                      store.account != nil, store.reading == nil else { return }
                if !visited.contains(index) { visited.insert(index) }
            }
        }
        .onChange(of: current, initial: true) { _, new in
            if !visited.contains(new) { visited.insert(new) }
        }
    }

    @ViewBuilder private func root<Content: View>(_ index: Int, _ current: Int,
                                                @ViewBuilder content: () -> Content) -> some View {
        if current == index || visited.contains(index) {
            TabStack(index: index, root: content()).equatable()
                .opacity(current == index ? 1 : 0)
                .allowsHitTesting(current == index)
                .accessibilityHidden(current != index)
                .transition(.identity)
        }
    }
}

// The four roots are parameterless. Route/session IDs sit outside this
// boundary, so explicit navigation can still reset a stack. Observation
// continues to update individual descendants when their data changes.
private struct TabStack<Root: View>: View, Equatable {
    let index: Int
    let root: Root

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool { lhs.index == rhs.index }

    var body: some View {
        NavigationStack {
            root
                .buttonStyle(.glacier)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .foregroundStyle(Glacier.ink)
                .background(Glacier.background.ignoresSafeArea())
                .toolbar(.hidden, for: .navigationBar)
        }
    }
}

private struct BookDock: View {
    @Environment(AccountStore.self) private var store
    fileprivate static let items = [("book-open", "阅读"), ("layout-grid", "书库"), ("library", "书架"), ("user-round", "我")]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var dragX: CGFloat?

    var body: some View {
        GeometryReader { proxy in
            let items = Self.items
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
                DockButtons(width: width, preview: preview, selection: store.tab).equatable()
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
        .background { Color.clear.liquid(Capsule()) }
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

private struct DockButtons: View, Equatable {
    @Environment(AccountStore.self) private var store
    let width: CGFloat
    let preview: Int
    let selection: Int

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.width == rhs.width && lhs.preview == rhs.preview && lhs.selection == rhs.selection
    }

    var body: some View {
        let items = BookDock.items
        HStack(spacing: 0) {
            ForEach(items.indices, id: \.self) { i in
                Button { store.select(i) } label: {
                    DockLabel(icon: items[i].0, title: items[i].1, active: preview == i)
                        .equatable()
                        .frame(width: width, height: 54)
                        .contentShape(Rectangle())
                }.buttonStyle(.glacier).accessibilityAddTraits(selection == i ? .isSelected : [])
            }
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

// A single observer per scene, including presented sheets. There is no
// window gesture while the user is browsing, selecting prose or turning pages.
private struct InputDismissal: UIViewRepresentable {
    @Environment(AccountStore.self) private var store
    func makeUIView(context: Context) -> Observer {
        let observer = Observer()
        observer.isUserInteractionEnabled = false
        return observer
    }
    func updateUIView(_ uiView: Observer, context: Context) {
        uiView.select(store.tab)
    }

    @MainActor final class Observer: UIView, UIGestureRecognizerDelegate {
        private weak var input: UIView?
        private var currentTab: Int?

        // Don't walk the whole responder chain on every switch, especially
        // during interactive dock drags with no field being edited.
        func select(_ tab: Int) {
            defer { currentTab = tab }
            guard let currentTab, currentTab != tab, let field = input else { return }
            Task { @MainActor [weak field] in
                if field?.isFirstResponder == true { field?.resignFirstResponder() }
            }
        }
        private lazy var outside: UITapGestureRecognizer = {
            let tap = UITapGestureRecognizer(target: self, action: #selector(finishEditing))
            tap.cancelsTouchesInView = false
            tap.delaysTouchesEnded = false
            tap.delegate = self
            return tap
        }()

        override func didMoveToWindow() {
            super.didMoveToWindow()
            let center = NotificationCenter.default
            center.removeObserver(self)
            detach()
            guard window != nil else { return }
            for name in [UITextField.textDidBeginEditingNotification, UITextView.textDidBeginEditingNotification] {
                center.addObserver(self, selector: #selector(began(_:)), name: name, object: nil)
            }
            for name in [UITextField.textDidEndEditingNotification, UITextView.textDidEndEditingNotification] {
                center.addObserver(self, selector: #selector(ended(_:)), name: name, object: nil)
            }
        }

        @objc private func began(_ note: Notification) {
            guard let field = note.object as? UIView, let window, field.window === window else { return }
            if let text = field as? UITextView, !text.isEditable { return }
            input = field
            if outside.view !== window { window.addGestureRecognizer(outside) }
        }
        @objc private func ended(_ note: Notification) {
            if let field = note.object as? UIView, input === field { detach() }
        }
        private func detach() {
            outside.view?.removeGestureRecognizer(outside)
            input = nil
        }
        @objc private func finishEditing() {
            guard let input, input.isFirstResponder else { detach(); return }
            input.resignFirstResponder()
        }
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let input, input.isFirstResponder, touch.window === window else { return false }
            var current = touch.view
            while let view = current {
                if view === input || view is UITextField || view is UITextView { return false }
                current = view.superview
            }
            return !input.bounds.contains(touch.location(in: input))
        }
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}
