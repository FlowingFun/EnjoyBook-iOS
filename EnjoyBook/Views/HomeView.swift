import SwiftUI

struct HomeView: View {
    @Environment(AccountStore.self) private var store
    private var topics: [CollectionInfo] { (store.catalog.collections ?? []).filter { $0.kind == "topic" } }
    private var featured: [Book] {
        let entries = store.catalog.collections?.first { $0.slug == "top100" }?.items ?? []
        return entries.prefix(4).compactMap { store.book($0.i) }
    }
    var body: some View {
        VStack(spacing: 0) {
            SearchHeader().padding(.horizontal, 18).frame(maxWidth: 820)
            ScrollViewReader { proxy in
                ScrollView {
                    if store.query.isEmpty {
                        LazyVStack(alignment: .leading, spacing: 17) {
                            if let book = store.mostRecent ?? store.catalog.books.first {
                                Recommendation(book: book)
                            }
                            HStack(spacing: 8) {
                                NavigationLink { CategoryList() } label: { shortcut("分类") }
                                NavigationLink { CollectionList(kind: "chart") } label: { shortcut("榜单") }
                                NavigationLink { CollectionList(kind: "topic") } label: { shortcut("书单") }
                                NavigationLink { AuthorsView() } label: { shortcut("作者") }
                            }.buttonStyle(.glacierSurface)
                            if !topics.isEmpty {
                                NavigationLink { CollectionList(kind: "topic") } label: { heading("精选书单", "全部 \(topics.count) 辑") }
                                TopicShelf(topics: topics)
                            }
                            NavigationLink { CollectionList(kind: "chart") } label: { heading("榜单精选", "全部榜单") }
                            BookGrid(books: featured, compact: true)
                            ForEach(["中国文学","外国文学","人文社科"], id: \.self) { item in
                                let books = store.catalog.byCategory[item] ?? []
                                NavigationLink {
                                    CategoryBooks(category: item)
                                } label: { heading(item, "查看全部") }
                                BookGrid(books: Array(books.prefix(4)), compact: true)
                            }
                            Text("最近上架").font(.system(size: 19, weight: .bold))
                            BookGrid(books: Array(store.catalog.latest.prefix(12)))
                        }.buttonStyle(.glacier).padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 20)
                            .frame(maxWidth: 820)
                    } else {
                        SearchResults().padding(.horizontal, 18).frame(maxWidth: 820).id("results")
                    }
                }
                .scrollDismissesKeyboard(.immediately)
                .refreshable { await store.connect() }
                .onChange(of: store.query) {
                    if !store.query.isEmpty { proxy.scrollTo("results", anchor: .top) }
                }
            }
        }
    }

    private func shortcut(_ name: String) -> some View {
        HStack(spacing: 3) { Text(name); Glyph("chevron-right", 11).foregroundStyle(Glacier.muted) }
            .font(.system(size: 13)).frame(maxWidth: .infinity).frame(height: 32).icePill(false)
            .frame(minHeight: 44).contentShape(Rectangle())
    }
    private func heading(_ name: String, _ link: String) -> some View {
        HStack(spacing: 3) {
            Text(name).font(.system(size: 19, weight: .bold)).foregroundStyle(Glacier.ink)
            Spacer()
            Text(link).font(.system(size: 13))
            Glyph("chevron-right", 12)
        }.foregroundStyle(Glacier.muted).frame(minHeight: 44).contentShape(Rectangle())
    }
}

private struct Recommendation: View {
    @Environment(AccountStore.self) private var store
    let book: Book
    private var minutes: Int { store.week.reduce(0, +) / 60 }
    var body: some View {
        let mark = store.browsing.pos[book.i]
        Button { store.open(book) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Text((mark == nil ? "今日推荐" : "继续阅读") + "　·　本周 \(minutes) 分钟")
                        .font(.caption).foregroundStyle(Color(rgb: 0x4C5C59))
                    Text(book.t).font(.system(size: 21, weight: .bold)).lineLimit(2).foregroundStyle(Color(rgb: 0x273C3E))
                    HStack(spacing: 8) {
                        if let author = book.a, !author.isEmpty { Text(author) }
                        if let pct = mark?.pct {
                            Text(pct >= 100 ? "已读完" : "已读 \(pct)%")
                                .monospacedDigit().fixedSize().foregroundStyle(Glacier.action)
                        }
                    }
                        .font(.caption).foregroundStyle(Glacier.detail).lineLimit(1)
                    HStack(spacing: 6) {
                        Text(mark == nil ? "开始阅读" : "接着读").font(.system(size: 14, weight: .semibold))
                        Glyph("arrow-right", 15)
                    }.padding(.horizontal, 15).frame(height: 36).icePill(true).padding(.top, 5)
                }.frame(maxWidth: .infinity, alignment: .leading)
                CoverImage(book: book).frame(width: 86).rotationEffect(.degrees(5)).padding(.trailing, 7)
                    .shadow(color: .black.opacity(0.20), radius: 9, y: 6)
            }.padding(.horizontal, 18).padding(.vertical, 16).frame(minHeight: 171)
            .background {
                ZStack {
                    Color.white
                    CachedCover(url: store.client?.site.appending(path: book.cover)) { image in
                        image.resizable().scaledToFill().blur(radius: 24).opacity(0.45)
                    } placeholder: { Color.clear }
                    LinearGradient(stops: [.init(color: .white, location: 0),
                                           .init(color: .white.opacity(0.85), location: 0.67),
                                           .init(color: .white.opacity(0.12), location: 1)],
                                   startPoint: .leading, endPoint: .trailing)
                }
            }.clipShape(RoundedRectangle(cornerRadius: 24))
        }.buttonStyle(.glacierCard)
    }
}

private struct TopicShelf: View {
    let topics: [CollectionInfo]
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var currentID: String?

    var body: some View {
        if sizeClass == .regular {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 286), spacing: 16)], spacing: 16) {
                ForEach(topics) { link($0) }
            }
        } else if topics.count == 1 {
            link(topics[0])
        } else {
            // One scroll target per viewport. Keep gutters inside each page so
            // adjacent cards stay outside the screen even after rotation.
            VStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        ForEach(topics) { topic in
                            link(topic)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 14)
                                .containerRelativeFrame(.horizontal)
                                .id(topic.slug)
                        }
                    }
                    .scrollTargetLayout()
                }
                // Let the glass shadow fade past the vertical bounds of the rail.
                .scrollClipDisabled()
                .scrollTargetBehavior(.paging)
                .scrollPosition(id: $currentID)
                .padding(.top, -14)

                HStack(spacing: 0) {
                    ForEach(topics) { topic in
                        let active = topic.slug == (currentID ?? topics.first?.slug)
                        Button {
                            guard !active else { return }
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                                currentID = topic.slug
                            }
                        } label: {
                            Capsule().fill(active ? Glacier.action : Glacier.detail.opacity(0.28))
                                .frame(width: active ? 14 : 5, height: 5)
                                .frame(maxWidth: 44).frame(height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.glacier)
                        .accessibilityLabel("切换到书单，" + topic.title)
                        .accessibilityAddTraits(active ? .isSelected : [])
                    }
                }.padding(.top, -12).padding(.bottom, -12)
            }
            .padding(.horizontal, -18)
        }
    }

    private func link(_ topic: CollectionInfo) -> some View {
        NavigationLink { CollectionPage(list: topic) } label: { TopicCard(list: topic) }
            .buttonStyle(.glacierSurface)
    }
}

private struct TopicCard: View {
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
                Text(list.title).font(.system(size: 16, weight: .bold)).foregroundStyle(Glacier.title).lineLimit(2)
                Text(list.subtitle ?? "").font(.system(size: 12)).lineLimit(2).foregroundStyle(Glacier.detail)
                Text("\(list.items.count) 部精选").font(.caption.bold()).foregroundStyle(Glacier.action)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.padding(14).frame(maxWidth: .infinity, minHeight: 112)
        .background(.white.opacity(0.5), in: RoundedRectangle(cornerRadius: 18))
        .liquid(RoundedRectangle(cornerRadius: 18), interactive: true)
    }
}

// Keep the home drill-down independent of the library tab's filters and scroll position.
struct CategoryList: View {
    @Environment(AccountStore.self) private var store

    var body: some View {
        let catalog = store.catalog
        ScrollView {
            LazyVStack(spacing: 12) {
                NavigationLink { CategoryBooks(category: "全部") } label: {
                    HStack(spacing: 8) {
                        Text("全部图书").font(.headline).foregroundStyle(Glacier.title)
                        Spacer()
                        count(catalog.books.count)
                    }.frame(minHeight: 44).contentShape(Rectangle())
                }
                ForEach(LibraryView.categories.dropFirst(), id: \.self) { category in
                    if let books = catalog.byCategory[category], let first = books.first {
                        NavigationLink { CategoryBooks(category: category) } label: {
                            HStack(spacing: 14) {
                                CoverImage(book: first).frame(width: 46)
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(category).font(.headline).foregroundStyle(Glacier.title)
                                    Text(books.prefix(2).map { "《\($0.t)》" }.joined())
                                        .lineLimit(2).font(.caption).foregroundStyle(Glacier.detail)
                                }.frame(maxWidth: .infinity, alignment: .leading)
                                count(books.count)
                            }.padding(14)
                                .background(.white.opacity(0.85), in: RoundedRectangle(cornerRadius: 17))
                                .contentShape(Rectangle())
                        }
                    }
                }
            }.buttonStyle(.glacierCard).padding(.horizontal, 18).padding(.bottom, 20).frame(maxWidth: 760)
        }.navigationTitle("图书分类").background(Glacier.background.ignoresSafeArea())
    }

    private func count(_ total: Int) -> some View {
        HStack(spacing: 6) {
            Text("\(total) 部").font(.subheadline.weight(.medium)).foregroundStyle(Glacier.action).fixedSize()
            Glyph("chevron-right", 14).foregroundStyle(Glacier.muted)
        }
    }
}

struct CategoryBooks: View {
    @Environment(AccountStore.self) private var store
    let category: String

    var body: some View {
        let catalog = store.catalog
        let books = category == "全部" ? catalog.books : (catalog.byCategory[category] ?? [])
        ScrollView {
            if books.isEmpty {
                ContentUnavailableView("暂无图书", image: "eb-library")
            } else {
                BookGrid(books: books).padding(18)
            }
        }.navigationTitle(category == "全部" ? "全部图书" : category)
            .background(Glacier.background.ignoresSafeArea())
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
                        TopicCard(list: list)
                    }.buttonStyle(.glacierSurface)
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
    var resume = false
    @Environment(AccountStore.self) private var store
    var body: some View {
        Group {
            if resume {
                Button { store.open(book) } label: { row }
                    .accessibilityHint("继续阅读")
            } else {
                NavigationLink { BookDetail(book: book) } label: { row }
            }
        }.buttonStyle(.glacier)
    }
    private var row: some View {
        HStack(alignment: .top, spacing: 11) {
            if let order {
                Text("\(order)").font(.system(size: 19, weight: .bold, design: .serif)).italic().monospacedDigit().frame(minWidth: 32)
                    .foregroundStyle(order <= 3 ? Glacier.action : Glacier.muted).padding(.top, 18)
            }
            CoverImage(book: book).frame(width: 62)
            VStack(alignment: .leading, spacing: 6) {
                Text(book.t).font(.system(size: 16, weight: .semibold)).lineLimit(2).foregroundStyle(Glacier.title)
                Text([book.a, book.sub].compactMap { $0 }.joined(separator: "　·　")).font(.caption).lineLimit(1)
                if let progress {
                    Text(progress >= 100 ? "已读完" : "已读 \(progress)%").font(.caption.monospacedDigit()).foregroundStyle(Glacier.action)
                } else {
                    if let summary = note ?? book.summary {
                        Text(summary).font(.system(size: 13)).lineSpacing(3).lineLimit(2)
                    }
                    Tags(book: book)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            Glyph(resume ? "book-open" : "chevron-right", resume ? 17 : 14).padding(.top, 4)
        }.foregroundStyle(Glacier.detail).padding(.vertical, 15).contentShape(Rectangle())
    }
}

struct Tags: View {
    let book: Book
    var body: some View {
        if let tags = book.tags, !tags.isEmpty {
            ViewThatFits(in: .horizontal) {
                pills(tags.prefix(3))
                pills(tags.prefix(2))
                pills(tags.prefix(1))
            }
        }
    }

    private func pills(_ tags: ArraySlice<String>) -> some View {
        HStack(spacing: 5) {
            ForEach(tags, id: \.self) { tag in
                Text(tag).lineLimit(1).font(.system(size: 11))
                    .foregroundStyle(Glacier.detail).padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Color(rgb: 0xE9F2FC), in: Capsule())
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
                    Text(list.subtitle ?? list.title).font(.system(size: 14)).foregroundStyle(Glacier.detail).lineSpacing(3)
                    Spacer()
                    Text("共 \(list.items.count) 部").font(.caption.bold()).fixedSize().foregroundStyle(Glacier.action)
                }.padding(.vertical, 12)
                ForEach(list.items.indices, id: \.self) { i in
                    if let book = store.book(list.items[i].i) {
                        BookRow(book: book, order: list.kind == "chart" ? i + 1 : nil, note: list.items[i].note)
                        if i + 1 < list.items.count { Divider().padding(.leading, 74) }
                    }
                }
            }.padding(.horizontal, 18).background(.white.opacity(0.84), in: RoundedRectangle(cornerRadius: 20))
                .padding(16).frame(maxWidth: 760)
        }.navigationTitle(list.title).navigationBarTitleDisplayMode(.inline).background(Glacier.background.ignoresSafeArea())
    }
}

struct AuthorsView: View {
    @Environment(AccountStore.self) private var store
    @State private var query = ""
    @State private var filter = "全部"
    var body: some View {
        let all = store.catalog.byAuthor
        let names = store.catalog.matchingAuthors(query, filter: filter)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                Text("共 \(all.count) 位作者，收录 \(store.catalog.books.count) 部可读作品")
                    .foregroundStyle(Glacier.detail).font(.subheadline)
                CatalogSearchField(prompt: "搜索作者或作品", query: $query)
                CatalogMenu(selection: $filter,
                            options: ["全部","多作名家","中国文学","外国文学","人文社科","科幻悬疑","古典与艺术"],
                            title: "全部作者", total: names.count)
                if names.isEmpty {
                    ContentUnavailableView {
                        Label("没有匹配的作者", image: "eb-search")
                    } actions: {
                        Button { query = ""; filter = "全部" } label: { Text("查看全部作者").padding(12).icePill(true) }.buttonStyle(.glacierSurface)
                    }
                }
                ForEach(names, id: \.self) { author in
                    if let books = all[author], let first = books.first {
                        NavigationLink {
                            ScrollView {
                                LazyVStack(spacing: 0) {
                                    ForEach(books) { book in BookRow(book: book); Divider() }
                                }.padding(.horizontal, 18).frame(maxWidth: 760)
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
                                Text("\(books.count) 部").font(.caption.bold()).fixedSize().foregroundStyle(Glacier.action)
                                Glyph("chevron-right", 14).foregroundStyle(Glacier.muted)
                            }.padding(14).background(.white.opacity(0.85), in: RoundedRectangle(cornerRadius: 17))
                        }.buttonStyle(.glacierCard)
                    }
                }
            }.padding(18).frame(maxWidth: 760)
        }.scrollDismissesKeyboard(.immediately)
            .navigationTitle("作者名录").background(Glacier.background.ignoresSafeArea())
    }
}
