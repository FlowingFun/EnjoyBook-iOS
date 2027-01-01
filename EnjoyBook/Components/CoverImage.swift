import SwiftUI
import ImageIO

struct CoverImage: View {
    @Environment(AccountStore.self) private var store
    let book: Book

    var body: some View {
        // Reserve a stable frame before decoding. Only the rounded shape casts
        // a shadow, so a thumbnail arriving cannot change the grid row height.
        RoundedRectangle(cornerRadius: 5).fill(.white)
        .aspectRatio(0.71, contentMode: .fit)
        .shadow(color: .black.opacity(0.14), radius: 5, y: 3)
        .overlay {
            CachedCover(url: store.client?.site.appending(path: book.cover)) { image in
                image.resizable().scaledToFit()
            } placeholder: {
                ZStack {
                    LinearGradient(colors: [Color(rgb: 0xE4F4FB), Color(rgb: 0xB7DAF1)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    LinearGradient(colors: [.black.opacity(0.08), .white.opacity(0.2), .clear],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(width: 6).frame(maxWidth: .infinity, alignment: .leading)
                    Text(book.t).font(.system(.caption, design: .serif)).foregroundStyle(Glacier.title).lineLimit(4).padding(6)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 5))
        }
        .accessibilityHidden(true)
    }
}

struct BookGrid: View {
    @Environment(\.horizontalSizeClass) private var width
    let books: [Book]
    var compact = false
    var selection: Binding<Set<String>>?
    private var columns: [GridItem] {
        // Home previews request four titles. An adaptive grid would leave holes on iPad.
        if compact {
            return Array(repeating: GridItem(.flexible(), spacing: width == .regular ? 16 : 10, alignment: .top), count: 4)
        }
        if width == .regular { return [GridItem(.adaptive(minimum: 108, maximum: 150), spacing: 16, alignment: .top)] }
        return Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top), count: 3)
    }
    var body: some View {
        LazyVGrid(columns: columns, spacing: 21) {
            ForEach(books) { book in
                BookCell(book: book, selection: selection)
            }
        }
    }
}

// Keep the lazy grid's ForEach at one child per book. A selection change
// updates the checkmark without rebuilding the cover or its network task.
private struct BookCell: View {
    @Environment(AccountStore.self) private var store
    let book: Book
    let selection: Binding<Set<String>>?

    var body: some View {
        let progress = store.browsing.pos[book.i]?.pct
        if let selection {
            let chosen = selection.wrappedValue.contains(book.i)
            Button {
                var ids = selection.wrappedValue
                if !ids.insert(book.i).inserted { ids.remove(book.i) }
                selection.wrappedValue = ids
            } label: {
                BookTile(book: book, chosen: chosen, pct: progress).equatable()
            }.buttonStyle(.glacierCard).accessibilityAddTraits(chosen ? .isSelected : [])
        } else {
            BookTile(book: book, chosen: nil, pct: progress).equatable()
            .contextMenu {
                Button(store.browsing.pos[book.i] == nil ? "开始阅读" : "继续阅读") { store.open(book) }
                ShelfButton(book: book)
            }
        }
    }
}

private struct BookTile: View, Equatable {
    let book: Book
    let chosen: Bool?
    let pct: Int?

    private var face: some View {
        VStack(alignment: .leading, spacing: 4) {
            CoverImage(book: book)
                .overlay {
                    if chosen == true {
                        RoundedRectangle(cornerRadius: 5)
                            .strokeBorder(Glacier.action, lineWidth: 2)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if let chosen {
                        Circle().fill(chosen ? Glacier.action : .white)
                            .overlay(Circle().strokeBorder(chosen ? .white : Glacier.detail.opacity(0.4), lineWidth: 1.5))
                            .overlay { if chosen { Glyph("check", 16).foregroundStyle(.white) } }
                            .frame(width: 24, height: 24).padding(6)
                    }
                }
                .padding(.bottom, 4)
            HighlightedTitle(title: book.t).font(.system(size: 14, weight: .semibold))
                .lineLimit(2).fixedSize(horizontal: false, vertical: true).foregroundStyle(Glacier.ink)
        }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if chosen == nil {
                NavigationLink { BookDetail(book: book) } label: { face }.buttonStyle(.glacierCard)
            } else { face }
            HStack(spacing: 3) {
                if chosen == nil { CreditLinks(book: book) } else { Text(book.a ?? "佚名").lineLimit(1).frame(height: 30) }
                if let pct, pct > 0 {
                    Spacer(minLength: 0)
                    Text(pct >= 100 ? "读完" : "\(pct)%")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .fixedSize().foregroundStyle(Glacier.action)
                        .accessibilityLabel("已读百分之\(pct)")
                }
            }.font(.caption).foregroundStyle(Glacier.muted).frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

struct ShelfButton: View {
    @Environment(AccountStore.self) private var store
    let book: Book
    var body: some View {
        let onShelf = store.browsing.shelf.contains(book.i)
        Button { store.toggle(book) } label: {
            Label(onShelf ? "移出书架" : "加入书架", image: onShelf ? "eb-library" : "eb-book-plus")
        }
    }
}

struct BookDetail: View {
    @Environment(AccountStore.self) private var store
    let book: Book
    var body: some View {
        let saved = store.browsing.pos[book.i]
        let onShelf = store.browsing.shelf.contains(book.i)
        ScrollView {
            VStack(spacing: 18) {
                VStack(spacing: 10) {
                    CoverImage(book: book).frame(width: 136).padding(.vertical, 8)
                    Text(book.t).font(.title2.bold()).foregroundStyle(Glacier.title)
                    CreditLinks(book: book, expanded: true).font(.subheadline)
                    if let edition = book.edition { Text(edition).font(.caption).foregroundStyle(Glacier.detail) }
                    Tags(book: book)
                }.multilineTextAlignment(.center)
                if let pct = saved?.pct, pct > 0 {
                    Text(pct >= 100 ? "已读完" : "已读 \(pct)%").font(.subheadline.weight(.medium)).foregroundStyle(Glacier.action)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { actions(saved != nil, onShelf) }
                    VStack(spacing: 10) { actions(saved != nil, onShelf) }
                }.buttonStyle(.glacierSurface)
                if let summary = book.summary, !summary.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("内容简介").font(.headline).foregroundStyle(Glacier.title)
                        Text(summary).font(.body).lineSpacing(6).foregroundStyle(Glacier.body).textSelection(.enabled)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(18)
                        .background(.white.opacity(0.82), in: RoundedRectangle(cornerRadius: 18))
                }
                if let author = book.credits.first {
                    let others = (store.catalog.byAuthor[author] ?? []).filter { $0.i != book.i }
                    if !others.isEmpty {
                        Text("同一作者").font(.headline).foregroundStyle(Glacier.title).frame(maxWidth: .infinity, alignment: .leading)
                        BookGrid(books: others)
                    }
                }
            }.padding(18).frame(maxWidth: 760)
        }.navigationTitle("图书详情").navigationBarTitleDisplayMode(.inline)
            .background(Glacier.background.ignoresSafeArea())
    }

    @ViewBuilder private func actions(_ resume: Bool, _ onShelf: Bool) -> some View {
        Button { store.open(book) } label: {
            HStack(spacing: 7) { Glyph("book-open", 18); Text(resume ? "继续阅读" : "开始阅读") }
                .font(.system(size: 15, weight: .semibold)).fixedSize()
                .padding(.horizontal, 20).frame(height: 46).icePill(true).contentShape(Capsule())
        }
        Button { store.toggle(book) } label: {
            HStack(spacing: 7) { Glyph(onShelf ? "check" : "book-plus", 18); Text(onShelf ? "已在书架" : "加入书架") }
                .font(.system(size: 15, weight: .medium)).fixedSize()
                .padding(.horizontal, 16).frame(height: 46).icePill(false).contentShape(Capsule())
        }.accessibilityAddTraits(onShelf ? .isSelected : []).accessibilityHint(onShelf ? "从书架移除" : "加入我的书架")
            .sensoryFeedback(.selection, trigger: onShelf)
    }
}

// Only public cover thumbnails go here. Reader images stay in the reading window.
@MainActor
private final class CoverCache {
    static let shared = CoverCache()
    private let images = NSCache<NSURL, UIImage>()
    private final class Request {
        var clients: [UUID: CheckedContinuation<UIImage?, Never>] = [:]
        var worker: Task<Void, Never>?
    }
    private var pending: [URL: Request] = [:]
    private var waiting: [URL] = []
    private var running = 0

    private init() {
        images.totalCostLimit = 40 * 1024 * 1024
        images.countLimit = 160
    }

    func cached(_ url: URL) -> UIImage? { images.object(forKey: url as NSURL) }

    func image(_ url: URL) async -> UIImage? {
        if let hit = cached(url) { return hit }
        guard !Task.isCancelled else { return nil }
        let token = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if let request = pending[url] {
                    request.clients[token] = continuation
                } else {
                    let request = Request()
                    request.clients[token] = continuation
                    pending[url] = request
                    waiting.append(url)
                    drain()
                }
            }
        } onCancel: {
            Task { @MainActor in self.cancel(url, token) }
        }
    }

    private func cancel(_ url: URL, _ token: UUID) {
        guard let request = pending[url], let client = request.clients.removeValue(forKey: token) else { return }
        client.resume(returning: nil)
        if request.clients.isEmpty {
            pending[url] = nil
            if let worker = request.worker { worker.cancel() }
            else { waiting.removeAll { $0 == url } }
        }
    }

    private func drain() {
        while running < 5, !waiting.isEmpty {
            let url = waiting.removeFirst()
            guard let request = pending[url] else { continue }
            running += 1
            request.worker = Task {
                let image = await Self.decode(url)
                running -= 1
                if pending[url] === request {
                    pending[url] = nil
                    if let image, let cg = image.cgImage {
                        images.setObject(image, forKey: url as NSURL, cost: cg.bytesPerRow * cg.height)
                    }
                    for client in request.clients.values { client.resume(returning: image) }
                }
                drain()
            }
        }
    }

    // The nonisolated async function performs ImageIO work off the main actor.
    private nonisolated static func decode(_ url: URL) async -> UIImage? {
        guard !Task.isCancelled, let (data, response) = try? await URLSession.shared.data(from: url),
              !Task.isCancelled, (response as? HTTPURLResponse)?.statusCode == 200,
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 480
        ]
        guard !Task.isCancelled, let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}

struct CachedCover<Content: View, Placeholder: View>: View {
    let url: URL?
    @ViewBuilder let content: (Image) -> Content
    @ViewBuilder let placeholder: () -> Placeholder
    @State private var loaded: (URL, UIImage)?

    var body: some View {
        let image = loaded?.0 == url ? loaded?.1 : url.flatMap { CoverCache.shared.cached($0) }
        Group {
            if let image {
                content(Image(uiImage: image))
            } else if let url {
                // Keep the fixed cover geometry. A cache hit never installs
                // a task, and fast flings skip typesetting placeholder titles.
                CoverMiss(url: url, loaded: $loaded, placeholder: placeholder)
            } else {
                placeholder()
            }
        }
        .onDisappear { if loaded != nil { loaded = nil } }
    }
}

private struct CoverMiss<Placeholder: View>: View {
    let url: URL
    @Binding var loaded: (URL, UIImage)?
    let placeholder: () -> Placeholder
    @State private var slow: URL?

    var body: some View {
        Group {
            if slow == url { placeholder() }
            else { Color(rgb: 0xE4F4FB) }
        }
        .task(id: url) {
            do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
            if let value = await CoverCache.shared.image(url), !Task.isCancelled {
                loaded = (url, value)
            } else if !Task.isCancelled {
                slow = url
            }
        }
        .task(id: url) {
            do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
            slow = url
        }
    }
}
