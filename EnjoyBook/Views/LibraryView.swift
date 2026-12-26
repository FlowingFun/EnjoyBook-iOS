import SwiftUI

struct LibraryView: View {
    @Environment(AccountStore.self) private var store
    @State private var query = ""
    @State private var category = ""
    @State private var ranked = false

    private var matches: [Book] {
        let filtered = store.catalog.books.filter { book in
            let fields = [book.t, book.a, book.sub, book.edition].compactMap { $0 } + (book.tags ?? [])
            return (category.isEmpty || book.cat == category) &&
                (query.isEmpty || fields.joined(separator: " ").localizedCaseInsensitiveContains(query))
        }
        return ranked ? filtered.filter { $0.rank != nil }.sorted { ($0.rank ?? 0) < ($1.rank ?? 0) } : filtered
    }

    var body: some View {
        let books = matches
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach([""] + Set(store.catalog.books.compactMap(\.cat)).sorted(), id: \.self) { item in
                            Button(item.isEmpty ? "全部" : item) { category = item }
                                .font(.subheadline.bold()).buttonStyle(.bordered).buttonBorderShape(.capsule)
                                .tint(category == item ? Color.accentColor : .secondary)
                                .accessibilityAddTraits(category == item ? .isSelected : [])
                        }
                    }
                }
                if books.isEmpty { ContentUnavailableView.search(text: query) }
                BookGrid(books: books)
            }.padding()
        }.navigationTitle("书库")
        .searchable(text: $query, prompt: "搜索书名、作者或标签")
        .toolbar { Toggle("TOP 100", isOn: $ranked).toggleStyle(.button) }
    }
}

struct ShelfView: View {
    @Environment(AccountStore.self) private var store
    @State private var recent = false
    var body: some View {
        Group {
            if store.account == nil { SignInPrompt() }
            else {
                let books = recent ? store.recent : store.state.shelf.compactMap { store.book($0) }
                ScrollView {
                    Picker("查看", selection: $recent) {
                        Text("我的收藏").tag(false)
                        Text("最近阅读").tag(true)
                    }.pickerStyle(.segmented).padding()
                    if books.isEmpty {
                        ContentUnavailableView(recent ? "暂无阅读记录" : "书架还是空的", systemImage: "books.vertical")
                    }
                    BookGrid(books: books).padding(.horizontal)
                }
            }
        }.navigationTitle("书架")
    }
}

struct NotesView: View {
    @Environment(AccountStore.self) private var store
    @State private var query = ""
    var body: some View {
        Group {
            if store.account == nil { SignInPrompt() }
            else if store.state.notes.isEmpty { ContentUnavailableView("还没有笔记与书签", systemImage: "note.text") }
            else {
                List {
                    ForEach(store.state.notes, id: \.self) { mark in
                        let book = store.book(mark.i ?? "")
                        let title = book?.t ?? "暂不可用的图书"
                        let fields = [title, mark.heading, mark.text, mark.quote].compactMap { $0 }
                        if query.isEmpty || fields.joined().localizedCaseInsensitiveContains(query) {
                            Button {
                                if let book { store.open(book, at: mark) }
                            } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    Label(title, systemImage: mark.pin == true ? "bookmark.fill" : "quote.opening").font(.headline)
                                    Text(mark.heading ?? "").font(.caption).foregroundStyle(.secondary)
                                    if let quote = mark.quote, !quote.isEmpty {
                                        Text(quote).foregroundStyle(.secondary).lineLimit(5)
                                    }
                                    Text(mark.text ?? "").foregroundStyle(.primary)
                                }.padding(.vertical, 6)
                            }.disabled(book == nil)
                            .swipeActions {
                                Button("删除", role: .destructive) {
                                    store.change { $0.notes.removeAll { $0 == mark } }
                                }
                            }
                        }
                    }
                }.searchable(text: $query, prompt: "搜索书名、笔记或摘录")
            }
        }.navigationTitle("笔记")
    }
}
