import SwiftUI

@main
struct EnjoyBookApp: App {
    @State private var store = AccountStore()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environment(store)
                .task { await store.connect() }
                .onChange(of: phase) { old, new in
                    if new == .background {
                        Task { await store.flush() }
                    } else if old == .background {
                        Task {
                            await store.flush()
                            if store.syncIssue == nil && !store.login { await store.connect() }
                        }
                    }
                }
        }
    }
}
