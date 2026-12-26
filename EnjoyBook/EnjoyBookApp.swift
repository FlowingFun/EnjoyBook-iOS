import SwiftUI
import UIKit

@main
struct EnjoyBookApp: App {
    @State private var starting = true
    @State private var store = AccountStore()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environment(store)
                .tint(Glacier.action)
                .preferredColorScheme(.light)
                .overlay {
                    if starting {
                        LaunchView().ignoresSafeArea()
                            .task {
                                // Reveal the existing progress indicator on slow connections.
                                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                                starting = false
                            }
                    }
                }
                .task {
                    let start = ContinuousClock.now
                    if !store.address.isEmpty { await store.connect() }
                    do { try await Task.sleep(until: start.advanced(by: .seconds(1)), clock: .continuous) }
                    catch { return }
                    if store.address.isEmpty { store.login = true }
                    starting = false
                }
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

// Keep the system launch screen in place only while the initial library loads.
private struct LaunchView: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIViewController {
        UIStoryboard(name: "LaunchScreen", bundle: .main).instantiateInitialViewController() ?? UIViewController()
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {}
}
