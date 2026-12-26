import SwiftUI

struct CoverImage: View {
    @Environment(AccountStore.self) private var store
    let book: Book

    var body: some View {
        AsyncImage(url: store.client?.site.appending(path: book.cover)) { image in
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
    var showCategory = false
    private var columns: [GridItem] {
        if width == .regular { return [GridItem(.adaptive(minimum: 108, maximum: 150), spacing: 16, alignment: .top)] }
        return Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top), count: compact ? 4 : 3)
    }
    var body: some View {
        LazyVGrid(columns: columns, spacing: 24) {
            ForEach(books) { book in
                NavigationLink {
                    BookDetail(book: book)
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        CoverImage(book: book).padding(.bottom, 4)
                        Text(book.t).font(.system(size: 14, weight: .semibold)).lineLimit(1).foregroundStyle(Glacier.ink)
                        Text(book.a ?? "").font(.caption).foregroundStyle(Glacier.muted).lineLimit(1)
                        if showCategory, let sub = book.sub {
                            Text(sub).font(.caption).foregroundStyle(Color(rgb: 0x869BB7)).lineLimit(1)
                        }
                        if let pct = store.state.pos[book.i]?.pct {
                            ProgressView(value: Double(pct), total: 100)
                        }
                    }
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
        let onShelf = store.state.shelf.contains(book.i)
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
                    let others = store.catalog.books.filter { $0.a == author && $0.i != book.i }
                    if !others.isEmpty {
                        Text("同一作者").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                        BookGrid(books: others)
                    }
                }
            }.padding(22).frame(maxWidth: 780)
        }.navigationBarTitleDisplayMode(.inline).background(Glacier.background.ignoresSafeArea())
    }

    @ViewBuilder private var actions: some View {
        Button(store.state.pos[book.i] == nil ? "开始阅读" : "继续阅读") {
            store.open(book)
        }.fixedSize().padding(.horizontal, 20).padding(.vertical, 12).icePill(true)
        ShelfButton(book: book).fixedSize().padding(.horizontal, 14).padding(.vertical, 12).icePill(false)
    }
}
