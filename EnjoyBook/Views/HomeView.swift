import SwiftUI

struct HomeView: View {
    @Environment(AccountStore.self) private var store
    @State private var chart = "top100"
    private let charts = [("top100","总榜"),("maodun","茅盾奖"),("short-reads","轻读"),("recent","新书")]
    private var topics: [CollectionInfo] { (store.catalog.collections ?? []).filter { $0.kind == "topic" } }
    private var featured: [Book] {
        let entries = store.catalog.collections?.first { $0.slug == chart }?.items ?? []
        return entries.prefix(4).compactMap { store.book($0.i) }
    }
    var body: some View {
        ScrollView {
            if store.query.isEmpty {
                VStack(alignment: .leading, spacing: 17) {
                    if let book = store.recent.first ?? store.catalog.books.first {
                        Recommendation(book: book)
                    }
                    HStack(spacing: 8) {
                        Button { store.select(1) } label: { shortcut("分类") }
                        NavigationLink { CollectionList(kind: "chart") } label: { shortcut("榜单") }
                        NavigationLink { CollectionList(kind: "topic") } label: { shortcut("书单") }
                        NavigationLink { AuthorsView() } label: { shortcut("作者") }
                    }.buttonStyle(.plain).glassGroup(spacing: 4)
                    if !topics.isEmpty {
                        NavigationLink { CollectionList(kind: "topic") } label: { heading("精选书单", "全部 \(topics.count) 辑") }
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(topics) { topic in
                                    NavigationLink { CollectionPage(list: topic) } label: { TopicCard(list: topic) }
                                }
                            }
                        }.scrollClipDisabled()
                    }
                    NavigationLink { CollectionList(kind: "chart") } label: { heading("榜单精选", "全部榜单") }
                    HStack {
                        ForEach(charts.indices, id: \.self) { index in
                            Chip(text: charts[index].1, selected: chart == charts[index].0) { chart = charts[index].0 }
                        }
                    }.glassGroup(spacing: 4)
                    BookGrid(books: featured, compact: true)
                    ForEach(["中国文学","外国文学","人文社科"], id: \.self) { item in
                        let books = store.catalog.books.filter { $0.cat == item }
                        NavigationLink {
                            ScrollView { BookGrid(books: books).padding() }.navigationTitle(item)
                        } label: { heading(item, "查看全部") }
                        BookGrid(books: Array(books.prefix(4)), compact: true)
                    }
                    Text("最近上架").font(.system(size: 19, weight: .bold))
                    BookGrid(books: Array(store.catalog.books.sorted { ($0.added ?? 0) > ($1.added ?? 0) }.prefix(12)))
                }.padding(.bottom, 20)
            } else { SearchResults() }
        }.scrollDismissesKeyboard(.immediately).refreshable { await store.connect() }
            .safeAreaInset(edge: .top, spacing: 6) { SearchHeader() }
            .padding(.horizontal, 18)
    }

    private func shortcut(_ name: String) -> some View {
        HStack(spacing: 3) { Text(name); Glyph("chevron-right", 11).foregroundStyle(Glacier.muted) }
            .font(.system(size: 13)).frame(maxWidth: .infinity).frame(height: 32).icePill(false)
    }
    private func heading(_ name: String, _ link: String) -> some View {
        HStack(spacing: 3) {
            Text(name).font(.system(size: 19, weight: .bold)).foregroundStyle(Glacier.ink)
            Spacer()
            Text(link).font(.system(size: 13))
            Glyph("chevron-right", 12)
        }.foregroundStyle(Glacier.muted).padding(.top, 5)
    }
}

private struct Recommendation: View {
    @Environment(AccountStore.self) private var store
    let book: Book
    private var minutes: Int { store.week.reduce(0, +) / 60 }
    var body: some View {
        let mark = store.state.pos[book.i]
        Button { store.open(book) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Text((mark == nil ? "今日推荐" : "继续阅读") + "　·　本周 \(minutes) 分钟")
                        .font(.caption).foregroundStyle(Color(rgb: 0x4C5C59))
                    Text(book.t).font(.system(size: 21, weight: .bold)).lineLimit(2).foregroundStyle(Color(rgb: 0x273C3E))
                    Text((book.a ?? "") + (mark.map { "　已读 \($0.pct ?? 0)%" } ?? ""))
                        .font(.caption).foregroundStyle(Glacier.detail).lineLimit(1)
                    HStack(spacing: 6) {
                        Text(mark == nil ? "开始阅读" : "接着读").font(.system(size: 14, weight: .semibold))
                        Glyph("arrow-right", 15)
                    }.padding(.horizontal, 15).frame(height: 36).icePill(true).padding(.top, 5)
                }.frame(maxWidth: .infinity, alignment: .leading)
                CoverImage(book: book).frame(width: 86).rotationEffect(.degrees(5)).padding(.trailing, 7)
                    .shadow(color: .black.opacity(0.20), radius: 9, y: 6)
            }.padding(.horizontal, 21).frame(minHeight: 171)
            .background {
                ZStack {
                    Color.white
                    AsyncImage(url: store.client?.site.appending(path: book.cover)) { image in
                        image.resizable().scaledToFill().blur(radius: 24).opacity(0.45)
                    } placeholder: { Color.clear }
                    LinearGradient(colors: [.white, .white.opacity(0.83), .white.opacity(0.12)], startPoint: .leading, endPoint: .trailing)
                }
            }.clipShape(RoundedRectangle(cornerRadius: 24))
        }.buttonStyle(.plain)
    }
}

private struct TopicCard: View {
    var expanded: Bool = false
    let list: CollectionInfo
    @Environment(AccountStore.self) private var store
    var body: some View {
        HStack(spacing: 14) {
            ZStack(alignment: .bottomLeading) {
                ForEach(Array(list.items.indices.prefix(3).reversed()), id: \.self) { i in
                    if let book = store.book(list.items[i].i) {
                        CoverImage(book: book).frame(width: CGFloat(52 - i * 5)).offset(x: CGFloat(i * 19))
                    }
                }
            }.frame(width: 84, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                Text(list.title).font(.system(size: 16, weight: .bold)).foregroundStyle(Glacier.title).lineLimit(1)
                Text(list.subtitle ?? "").font(.system(size: 12)).lineLimit(2).foregroundStyle(Glacier.detail)
                Text("\(list.items.count) 部精选").font(.caption.bold()).foregroundStyle(Glacier.action)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.padding(14).frame(width: expanded ? nil : 286).frame(minHeight: 112)
        .background(.white.opacity(0.5), in: RoundedRectangle(cornerRadius: 18))
        .liquid(RoundedRectangle(cornerRadius: 18), interactive: true)
    }
}

struct CollectionList: View {
    @Environment(AccountStore.self) private var store
    let kind: String
    var body: some View {
        let lists = (store.catalog.collections ?? []).filter { $0.kind == kind }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                Text("共 \(lists.count) 辑，涵盖 \(Set(lists.flatMap { $0.items.map(\.i) }).count) 部作品")
                    .font(.system(size: 14)).foregroundStyle(Glacier.detail)
                ForEach(lists) { list in
                    NavigationLink { CollectionPage(list: list) } label: {
                        TopicCard(expanded: true, list: list)
                    }.buttonStyle(.plain)
                }
            }.padding(18).frame(maxWidth: 760)
        }.navigationTitle(kind == "chart" ? "榜单中心" : "精选书单")
            .background(Glacier.background.ignoresSafeArea())
    }
}

struct BookRow: View {
    let book: Book
    var order: Int?
    var note: String?
    var progress: Int?
    var body: some View {
        NavigationLink {
            BookDetail(book: book)
        } label: {
            HStack(alignment: .top, spacing: 11) {
                if let order {
                    Text("\(order)").font(.system(size: 19, weight: .bold, design: .serif)).italic()
                        .foregroundStyle(order <= 3 ? Glacier.action : Glacier.muted).padding(.top, 18)
                }
                CoverImage(book: book).frame(width: 62)
                VStack(alignment: .leading, spacing: 6) {
                    Text(book.t).font(.system(size: 16, weight: .semibold)).lineLimit(2).foregroundStyle(Glacier.title)
                    Text([book.a, book.sub].compactMap { $0 }.joined(separator: "　·　")).font(.caption).lineLimit(1)
                    if let progress {
                        ProgressView(value: Double(progress), total: 100)
                        Text("已读 \(progress)%").font(.caption)
                    } else {
                        if let summary = note ?? book.summary {
                            Text(summary).font(.system(size: 13)).lineSpacing(3).lineLimit(2)
                        }
                        Tags(book: book)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
                Glyph("chevron-right", 14)
            }.foregroundStyle(Glacier.detail).padding(.vertical, 15)
        }.buttonStyle(.plain)
    }
}

struct Tags: View {
    let book: Book
    var body: some View {
        if let tags = book.tags, !tags.isEmpty {
            HStack(spacing: 5) {
                ForEach(Array(tags.prefix(3)), id: \.self) { tag in
                    Text(tag).lineLimit(1).font(.system(size: 11))
                        .foregroundStyle(Glacier.detail).padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Color(rgb: 0xE9F2FC), in: Capsule())
                }
            }
        }
    }
}

struct CollectionPage: View {
    @Environment(AccountStore.self) private var store
    let list: CollectionInfo
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(list.subtitle ?? list.title).font(.system(size: 14)).foregroundStyle(Glacier.detail)
                    Spacer()
                    Text("共 \(list.items.count) 部").font(.caption.bold()).foregroundStyle(Glacier.action)
                }.padding(.vertical, 12)
                ForEach(list.items.indices, id: \.self) { i in
                    if let book = store.book(list.items[i].i) {
                        BookRow(book: book, order: list.kind == "chart" ? i + 1 : nil, note: list.items[i].note)
                        Divider()
                    }
                }
            }.padding(.horizontal, 18).background(.white.opacity(0.84), in: RoundedRectangle(cornerRadius: 20))
                .padding(16).frame(maxWidth: 760)
        }.navigationTitle(list.title).background(Glacier.background.ignoresSafeArea())
    }
}

struct AuthorsView: View {
    @Environment(AccountStore.self) private var store
    @State private var query = ""
    @State private var filter = "全部"
    private var groups: [String: [Book]] {
        Dictionary(grouping: store.catalog.books, by: { $0.a ?? "未知作者" })
    }

    var body: some View {
        let all = groups
        let names = all.keys.filter { name in
            let books = all[name] ?? []
            let match = filter == "全部" || (filter == "多作名家" && books.count > 1) || books.contains { $0.cat == filter }
            return match && (query.isEmpty || name.localizedCaseInsensitiveContains(query)
                             || books.contains { $0.t.localizedCaseInsensitiveContains(query) })
        }.sorted { a, b in
            let lhs = all[a]?.count ?? 0, rhs = all[b]?.count ?? 0
            return lhs == rhs ? a < b : lhs > rhs
        }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                Text("共 \(all.count) 位作者，收录 \(store.catalog.books.count) 部可读作品")
                    .foregroundStyle(Glacier.detail).font(.subheadline)
                HStack {
                    Glyph("search", 17)
                    TextField("搜索作者或作品", text: $query).font(.system(size: 16))
                    if !query.isEmpty { Button { query = "" } label: { Glyph("x", 16) }.accessibilityLabel("清空") }
                }.foregroundStyle(Glacier.detail).padding(.horizontal, 16).frame(height: 44).liquid(Capsule())
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(["全部","多作名家","中国文学","外国文学","人文社科","科幻悬疑","古典与艺术"], id: \.self) { item in
                            Chip(text: item, selected: filter == item) { filter = item }
                        }
                    }.glassGroup(spacing: 4).padding(.vertical, 6)
                }.scrollClipDisabled()
                Text("共 \(names.count) 位作者").font(.footnote).foregroundStyle(Glacier.muted)
                ForEach(names, id: \.self) { author in
                    if let books = all[author], let first = books.first {
                        NavigationLink {
                            ScrollView {
                                LazyVStack(spacing: 0) {
                                    ForEach(books) { book in BookRow(book: book); Divider() }
                                }.padding(.horizontal, 20).frame(maxWidth: 760)
                            }.background(Glacier.background.ignoresSafeArea()).navigationTitle(author)
                        } label: {
                            HStack(spacing: 14) {
                                CoverImage(book: first).frame(width: 45)
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(author).font(.headline).foregroundStyle(Glacier.title)
                                    Text(books.prefix(2).map { "《" + $0.t + "》" }.joined(separator: "、"))
                                        .font(.caption).lineLimit(1).foregroundStyle(Glacier.detail)
                                    Text(first.cat ?? "").font(.caption).foregroundStyle(Glacier.muted)
                                }
                                Spacer(minLength: 0)
                                Text("\(books.count) 部").font(.caption.bold()).foregroundStyle(Glacier.detail)
                            }.padding(14).background(.white.opacity(0.85), in: RoundedRectangle(cornerRadius: 17))
                        }.buttonStyle(.plain)
                    }
                }
            }.padding(18).frame(maxWidth: 760)
        }.scrollDismissesKeyboard(.immediately)
            .navigationTitle("作者名录").background(Glacier.background.ignoresSafeArea())
    }
}
