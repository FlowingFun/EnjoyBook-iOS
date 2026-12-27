// App entry point in the temporary simulator build only.
import SwiftUI
import UIKit

@MainActor final class FrameProbe: NSObject {
    static let shared = FrameProbe()
    private var timer: CADisplayLink?
    private var samples: [Double] = []
    private var start = 0.0
    private var previous = 0.0
    private var step: ((Double) -> Void)?
    var results: [String: [Double]] = [:]

    @objc private func tick(_ link: CADisplayLink) {
        let now = link.timestamp
        if previous > 0 && now > previous { samples.append((now - previous) * 1000) }
        if previous == 0 { start = now }
        previous = now
        step?(now - start)
    }
    func begin(_ step: ((Double) -> Void)? = nil) async {
        self.step = step
        samples = []
        previous = 0
        let timer = CADisplayLink(target: self, selector: #selector(tick(_:)))
        timer.preferredFramesPerSecond = 60
        self.timer = timer
        timer.add(to: .main, forMode: .common)
        while previous == 0 { try? await Task.sleep(for: .milliseconds(10)) }
    }
    func end(_ key: String) {
        timer?.invalidate()
        timer = nil
        step = nil
        precondition(!samples.isEmpty)
        results[key] = samples
    }
    func save() {
        let data = try! JSONEncoder().encode(results)
        try! data.write(to: URL.documentsDirectory.appending(path: "motion.json"), options: .atomic)
    }
}

enum CoverFixture {
    @MainActor static let data: Data = {
        let size = CGSize(width: 256, height: 360)
        let config = UIGraphicsImageRendererFormat()
        config.scale = 1
        return UIGraphicsImageRenderer(size: size, format: config).jpegData(withCompressionQuality: 0.8) { renderer in
            UIColor.systemBlue.setFill()
            renderer.fill(CGRect(origin: .zero, size: size))
            UIColor.orange.setFill()
            renderer.cgContext.fillEllipse(in: CGRect(x: 4, y: 30, width: 250, height: 250))
        }
    }()
    static func fetch(_ url: URL) async throws -> (Data, URLResponse) {
        try await Task.sleep(for: .milliseconds(36))
        return (await data, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}

extension EnvironmentValues { @Entry var forcedPress = false }

@MainActor @Observable final class Contact {
    static let shared = Contact()
    var down = false
}
struct IsolatedButton: View {
    var body: some View {
        Button {} label: { Glyph("book-open", 22).frame(width: 46, height: 44) }
            .buttonStyle(.glacier)
            .environment(\.forcedPress, Contact.shared.down)
    }
}
@main struct MotionGallery: App {
    @State private var store = AccountStore()
    @State private var started = false
    @State private var isolated = false
    @State private var held: Bool?
    var body: some Scene {
        WindowGroup {
            MainTabView().environment(store).preferredColorScheme(.light)
                .overlay {
                    if isolated { IsolatedButton() } else if let held {
                        Button {} label: { Glyph("book-open", 22).frame(width: 46, height: 44) }
                            .buttonStyle(.glacier)
                            .environment(\.forcedPress, held)
                    }
                }
                .task {
                    guard !started else { return }
                    started = true
                    store.setupMotion()
                    await exercise()
                }
        }
    }

    private func libraryScroll() -> UIScrollView? {
        func find(_ view: UIView) -> UIScrollView? {
            if let scroll = view as? UIScrollView, scroll.contentSize.height > 4000 && scroll.bounds.height > 240 {
                return scroll
            }
            for child in view.subviews {
                if let scroll = find(child) { return scroll }
            }
            return nil
        }
        for scene in UIApplication.shared.connectedScenes {
            if let window = (scene as? UIWindowScene)?.keyWindow, let scroll = find(window) { return scroll }
        }
        return nil
    }

    private func exercise() async {
        let probe = FrameProbe.shared
        for tab in [0, 1, 2, 3, 0] {
            store.select(tab)
            try? await Task.sleep(for: .milliseconds(620))
        }
        held = false
        try? await Task.sleep(for: .milliseconds(500))
        await probe.begin()
        for n in 0..<60 {
            held = n.isMultiple(of: 2)
            try? await Task.sleep(for: .milliseconds(85))
        }
        probe.end("press")
        held = nil
        isolated = true
        try? await Task.sleep(for: .milliseconds(500))
        await probe.begin()
        for n in 0..<60 {
            Contact.shared.down = n.isMultiple(of: 2)
            try? await Task.sleep(for: .milliseconds(85))
        }
        probe.end("isolated")
        isolated = false
        try? await Task.sleep(for: .milliseconds(500))
        await probe.begin()
        for tab in [1, 2, 3, 0, 2, 1, 3, 1, 0, 2, 3, 1] {
            store.select(tab)
            try? await Task.sleep(for: .milliseconds(280))
            precondition(store.tab == tab)
        }
        probe.end("tabs")
        try? await Task.sleep(for: .milliseconds(500))
        guard let scroll = libraryScroll() else { preconditionFailure("No library grid") }
        let distance = min(7200, scroll.contentSize.height - scroll.bounds.height - 10)
        await probe.begin { elapsed in
            let progress = min(1, elapsed / 5)
            scroll.contentOffset.y = distance * (1 - cos(progress * 2 * Double.pi)) * 0.5
        }
        try? await Task.sleep(for: .milliseconds(5150))
        probe.end("grid")
        scroll.contentOffset.y = 670
        try? await Task.sleep(for: .milliseconds(340))
        let y = scroll.contentOffset.y
        store.select(2)
        try? await Task.sleep(for: .milliseconds(400))
        store.select(1)
        try? await Task.sleep(for: .milliseconds(450))
        probe.results["scrollDrift"] = [Double(abs((libraryScroll()?.contentOffset.y ?? -1) - y))]
        store.open(store.catalog.books[0])
    }
}
