import SwiftUI

struct CoverImage: View {
    @Environment(AccountStore.self) private var store
    let book: Book

    var body: some View {
        AsyncImage(url: store.client?.site.appending(path: book.cover)) { image in
            image.resizable().scaledToFit()
        } placeholder: {
            ZStack {
                LinearGradient(colors: [.cyan.opacity(0.2), .blue.opacity(0.28)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Text(book.t).font(.system(.caption, design: .serif)).lineLimit(4).padding(6)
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
    let books: [Book]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 98, maximum: 156), spacing: 18, alignment: .top)], spacing: 24) {
            ForEach(books) { book in
                NavigationLink {
                    BookDetail(book: book)
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        CoverImage(book: book).padding(.bottom, 4)
                        Text(book.t).font(.subheadline.weight(.semibold)).lineLimit(2)
                        Text(book.a ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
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
        Button(onShelf ? "移出书架" : "加入书架", systemImage: onShelf ? "bookmark.fill" : "bookmark") {
            store.toggle(book)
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
                Text([book.a, book.edition].compactMap { $0 }.joined(separator: " · ")).foregroundStyle(.secondary)
                HStack {
                    Button(store.state.pos[book.i] == nil ? "开始阅读" : "继续阅读") {
                        store.open(book)
                    }.buttonStyle(.borderedProminent)
                    ShelfButton(book: book).buttonStyle(.bordered)
                }.controlSize(.large)
                if let summary = book.summary { Text(summary).lineSpacing(7).padding(.vertical) }
                if let author = book.a {
                    let others = store.catalog.books.filter { $0.a == author && $0.i != book.i }
                    if !others.isEmpty {
                        Text("同一作者").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                        BookGrid(books: others)
                    }
                }
            }.padding(22).frame(maxWidth: 780)
        }
    }
}
