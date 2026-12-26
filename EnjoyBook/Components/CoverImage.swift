import SwiftUI
import ImageIO

struct CoverImage: View {
    @Environment(AccountStore.self) private var store
    let book: Book

    var body: some View {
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
        .aspectRatio(0.71, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .shadow(color: .black.opacity(0.14), radius: 5, y: 3)
        .accessibilityHidden(true)
    }
}

struct BookGrid: View {
    @Environment(AccountStore.self) private var store
    @Environment(\.horizontalSizeClass) private var width
    let books: [Book]
    var compact = false
    private var columns: [GridItem] {
        if width == .regular { return [GridItem(.adaptive(minimum: 108, maximum: 150), spacing: 16, alignment: .top)] }
        return Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top), count: compact ? 4 : 3)
    }
    var body: some View {
        LazyVGrid(columns: columns, spacing: 21) {
            ForEach(books) { book in
                NavigationLink {
                    BookDetail(book: book)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        CoverImage(book: book).padding(.bottom, 5)
                        Text(book.t).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                            .foregroundStyle(Glacier.ink)
                        HStack(spacing: 4) {
                            Text(book.a ?? book.sub ?? "佚名").lineLimit(1)
                            if let pct = store.browsing.pos[book.i]?.pct, pct > 0 {
                                Spacer(minLength: 0)
                                Text(pct >= 100 ? "读完" : "\(pct)%")
                                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                                    .fixedSize().foregroundStyle(Glacier.action)
                                    .accessibilityLabel("已读百分之\(pct)")
                            }
                        }.font(.caption).foregroundStyle(Glacier.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
                .contextMenu {
                    Button("阅读") { store.open(book) }
                    ShelfButton(book: book)
                }
            }
        }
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
        ScrollView {
            VStack(spacing: 16) {
                CoverImage(book: book).frame(width: 148).padding(.vertical)
                Text(book.t).font(.title2.bold()).multilineTextAlignment(.center)
                Text([book.a, book.edition].compactMap { $0 }.joined(separator: " · ")).foregroundStyle(Glacier.detail)
                Tags(book: book)
                ViewThatFits(in: .horizontal) {
                    HStack { actions }
                    VStack { actions }
                }.buttonStyle(.plain)
                if let summary = book.summary { Text(summary).lineSpacing(7).padding(.vertical) }
                if let author = book.a {
                    let others = (store.catalog.byAuthor[author] ?? []).filter { $0.i != book.i }
                    if !others.isEmpty {
                        Text("同一作者").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                        BookGrid(books: others)
                    }
                }
            }.padding(22).frame(maxWidth: 780)
        }.navigationBarTitleDisplayMode(.inline).background(Glacier.background.ignoresSafeArea())
    }

    @ViewBuilder private var actions: some View {
        Button(store.browsing.pos[book.i] == nil ? "开始阅读" : "继续阅读") {
            store.open(book)
        }.fixedSize().padding(.horizontal, 20).padding(.vertical, 12).icePill(true)
        ShelfButton(book: book).fixedSize().padding(.horizontal, 14).padding(.vertical, 12).icePill(false)
    }
}

// Only public cover thumbnails go here. Reader images stay in the reading window.
@MainActor
private final class CoverCache {
    static let shared = CoverCache()
    private let images = NSCache<NSURL, UIImage>()
    private var pending = [URL: Task<UIImage?, Never>]()

    private init() {
        images.totalCostLimit = 40 * 1024 * 1024
        images.countLimit = 160
    }

    func cached(_ url: URL) -> UIImage? { images.object(forKey: url as NSURL) }

    func image(_ url: URL) async -> UIImage? {
        if let hit = cached(url) { return hit }
        if let existing = pending[url] { return await existing.value }
        let task = Task.detached(priority: .utility) { () -> UIImage? in
            guard let (data, response) = try? await URLSession.shared.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: 480
            ]
            guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
            return UIImage(cgImage: cg)
        }
        pending[url] = task
        let result = await task.value
        pending[url] = nil
        if let result, let cg = result.cgImage {
            images.setObject(result, forKey: url as NSURL, cost: cg.bytesPerRow * cg.height)
        }
        return result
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
            if let image { content(Image(uiImage: image)) }
            else { placeholder() }
        }
        .onDisappear { if loaded != nil { loaded = nil } }
        .task(id: url) {
            guard let url, image == nil else { return }
            // Skip cells already off screen during a fast fling.
            do { try await Task.sleep(for: .milliseconds(35)) } catch { return }
            if let value = await CoverCache.shared.image(url), !Task.isCancelled {
                loaded = (url, value)
            }
        }
    }
}
