import Foundation

struct Catalog: Decodable, Sendable {
    let books: [Book]
    let collections: [CollectionInfo]?
    let byID: [String: Book]
    let byAuthor: [String: [Book]]
    let byCategory: [String: [Book]]
    let authors: [String]
    let latest: [Book]
    private let recommended: [Book]
    private let shortest: [Book]
    private let fields: [String]
    private let hanIndex: [UInt64: [Int]]
    private let sortRanks: [String: [Int]]
    private let authorFields: [String: String]

    enum CodingKeys: CodingKey { case books, collections }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(books: try c.decode([Book].self, forKey: .books),
                  collections: try c.decodeIfPresent([CollectionInfo].self, forKey: .collections))
    }

    // Built once during API decoding, not during a SwiftUI body or a scroll.
    init(books: [Book], collections: [CollectionInfo]?) {
        self.books = books
        self.collections = collections
        byID = Dictionary(books.map { ($0.i, $0) }, uniquingKeysWith: { first, _ in first })
        byCategory = Dictionary(grouping: books, by: { $0.cat ?? "" })
        var groups = [String: [Book]]()
        for book in books {
            for person in book.credits { groups[person, default: []].append(book) }
        }
        byAuthor = groups
        authors = groups.keys.sorted {
            let lhs = groups[$0]?.count ?? 0, rhs = groups[$1]?.count ?? 0
            return lhs == rhs ? $0 < $1 : lhs > rhs
        }
        authorFields = groups.mapValues { list in
            Self.normalize(list.map { $0.t + " " + ($0.aliases ?? []).joined(separator: " ") }.joined(separator: "\n"))
        }
        fields = books.map { book in
            let parts = [book.t, book.a, book.sub, book.edition].compactMap { $0 } + (book.tags ?? [])
            return Self.normalize((parts + book.credits + (book.aliases ?? [])).joined(separator: "\n"))
        }
        // Index single characters and adjacent pairs once, preserving stable catalog order.
        var postings: [UInt64: [Int]] = [:]
        for (id, field) in fields.enumerated() {
            var previous: UInt64 = 0
            for scalar in field.unicodeScalars {
                guard Self.isHan(scalar) else { previous = 0; continue }
                let current = UInt64(scalar.value)
                if postings[current]?.last != id { postings[current, default: []].append(id) }
                let pair = previous << 32 | current
                if previous != 0, postings[pair]?.last != id { postings[pair, default: []].append(id) }
                previous = current
            }
        }
        hanIndex = postings
        latest = books.sorted { ($0.added ?? 0) > ($1.added ?? 0) }
        shortest = books.sorted { ($0.n ?? Int.max) < ($1.n ?? Int.max) }
        recommended = books.sorted { a, b in
            let foreign = (a.lang ?? "zh") != "zh"
            if foreign != ((b.lang ?? "zh") != "zh") { return !foreign }
            if a.rank != b.rank { return (a.rank ?? Int.max) < (b.rank ?? Int.max) }
            return (a.added ?? 0) > (b.added ?? 0)
        }
        func ranks(_ order: [Book]) -> [Int] {
            let positions = Dictionary(order.enumerated().map { ($1.i, $0) }, uniquingKeysWith: min)
            return books.map { positions[$0.i] ?? 0 }
        }
        sortRanks = ["推荐排序": ranks(recommended), "篇幅最短": ranks(shortest), "最新上架": ranks(latest)]
    }

    private static func isHan(_ scalar: Unicode.Scalar) -> Bool {
        (0x4E00...0x9FFF).contains(scalar.value)
    }

    private static func normalize(_ input: String) -> String {
        input.filter { !" ·•・.".contains($0) }.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
    }

    func search(_ query: String, sort: String? = nil) -> [Book] {
        let ordered: [Book]
        switch sort {
        case "推荐排序": ordered = recommended
        case "篇幅最短": ordered = shortest
        case "最新上架": ordered = latest
        default: ordered = books
        }
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return ordered }
        var matches: [Int]
        if query.unicodeScalars.allSatisfy(Self.isHan) {
            var it = query.unicodeScalars.makeIterator()
            guard let first = it.next() else { return ordered }
            var key = UInt64(first.value)
            if let second = it.next() { key = key << 32 | UInt64(second.value) }
            guard let candidates = hanIndex[key] else { return [] }
            matches = it.next() == nil ? candidates : candidates.filter { fields[$0].contains(query) }
        } else {
            let needle = Self.normalize(query)
            matches = fields.indices.filter { fields[$0].contains(needle) }
        }
        if let sort, let ranks = sortRanks[sort] { matches.sort { ranks[$0] < ranks[$1] } }
        return matches.map { books[$0] }
    }

    func searchPeople(_ query: String, books: [Book]) -> [String] {
        let key = Self.normalize(query)
        guard !key.isEmpty else { return [] }
        var exact = [String](), partial = [String](), related = [String]()
        var seen = Set<String>()
        for book in books {
            for name in book.credits where seen.insert(name).inserted {
                let terms = ([name] + (book.aliases ?? [])).map(Self.normalize)
                if terms.contains(key) { exact.append(name) }
                else if terms.contains(where: { $0.contains(key) }) { partial.append(name) }
                else if Self.normalize(book.t).contains(key) { related.append(name) }
                else { seen.remove(name) }
            }
        }
        return exact + partial + related
    }

    func matchingAuthors(_ query: String, filter: String) -> [String] {
        let needle = Self.normalize(query)
        guard filter != "全部" || !query.isEmpty else { return authors }
        return authors.filter { name in
            guard let list = byAuthor[name] else { return false }
            let match = filter == "全部" || (filter == "多作名家" && list.count > 1) || list.contains { $0.cat == filter }
            return match && (needle.isEmpty || Self.normalize(name).contains(needle) || authorFields[name]?.contains(needle) == true)
        }
    }
}

struct CollectionInfo: Decodable, Identifiable {
    struct Entry: Decodable {
        let i: String
        var note: String?
    }
    let slug, title: String
    let kind, subtitle: String?
    let items: [Entry]
    var id: String { slug }
}

struct Book: Decodable, Identifiable, Hashable {
    let i, t: String
    var writers: [String]? = nil
    var aliases: [String]? = nil
    var authorBio: String? = nil
    var credits: [String] { writers ?? (a ?? "").split(separator: "、").map(String.init) }
    let a, cat, sub, summary, edition, lang: String?
    let tags: [String]?
    let rank, pages, added, n, revision, previousPages: Int?
    var id: String { i }
    var cover: String { "covers18/" + (rank.map { "r\($0)" } ?? "b\(i)") + ".jpg" }
    var isAlbum: Bool { (pages ?? 0) > 0 }
}

struct ChapterInfo: Decodable {
    let heading, label: String
    let offset, n: Int
    let toc, bodyStart: Int?
}

struct Illustration: Decodable {
    let line: Int
    let path, base64: String?
    init(from decoder: Decoder) throws {
        var row = try decoder.unkeyedContainer()
        line = try row.decode(Int.self)
        _ = try row.decode(JSON.self)
        _ = try row.decode(JSON.self)
        path = try row.decodeIfPresent(String.self)
        base64 = try row.decodeIfPresent(String.self)
    }
}

struct Chapter: Decodable {
    let ch: Int
    let heading: String
    let body: [String]
    let images: [Illustration]?
}

struct Contents: Decodable {
    struct Migration: Decodable {
        let kind: String?
        let join, legacySpans: [[Int]]?
        let restored25273: Double?
    }
    let chapters: [ChapterInfo]
    let chapter: Chapter
    let migration: Migration?
}

// Retain nested browser preferences, including fields unknown to this client.
enum JSON: Sendable, Codable, Equatable {
    case object([String: JSON]), array([JSON]), string(String), number(Double), bool(Bool), null
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let x = try? c.decode(String.self) { self = .string(x) }
        else if let x = try? c.decode(Bool.self) { self = .bool(x) }
        else if let x = try? c.decode(Double.self) { self = .number(x) }
        else if let x = try? c.decode([JSON].self) { self = .array(x) }
        else { self = .object(try c.decode([String: JSON].self)) }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .object(let x): try c.encode(x)
        case .array(let x): try c.encode(x)
        case .string(let x): try c.encode(x)
        case .number(let x): try c.encode(x)
        case .bool(let x): try c.encode(x)
        case .null: try c.encodeNil()
        }
    }
}

struct Mark: Codable, Hashable {
    var ch: Int
    var r: Double
    var joined: Bool?
    var toc, pct, at: Int?
    var i, heading, text, quote: String?
    var pin: Bool?
    var passage: Passage?
    var inkStyle: Int?
    var bodyOffset: Int?
}

struct ReaderState: Sendable, Codable, Equatable {
    var shelf: [String] = []
    var pos: [String: Mark] = [:]
    var notes: [Mark] = []
    var days: [String: Int] = [:]
    var time = 0
    var prefs: [String: JSON] = [:]

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // A new account has an empty document. Reject malformed partial saves.
        if c.allKeys.isEmpty { return }
        shelf = try c.decode([String].self, forKey: .shelf)
        pos = try c.decode([String: Mark].self, forKey: .pos)
        notes = try c.decode([Mark].self, forKey: .notes)
        days = try c.decode([String: Int].self, forKey: .days)
        time = try c.decode(Int.self, forKey: .time)
        prefs = try c.decode([String: JSON].self, forKey: .prefs)
    }

    func merged(over remote: Self, since base: Self) -> Self {
        func reconcile<T: Hashable>(_ prior: [T], _ local: [T], _ other: [T]) -> [T] {
            let old = Set(prior), incoming = Set(other)
            var seen = Set<T>()
            return (local.filter { !old.contains($0) || incoming.contains($0) } +
                    other.filter { !old.contains($0) }).filter { seen.insert($0).inserted }
        }
        var result = remote
        result.shelf = reconcile(base.shelf, shelf, remote.shelf)
        result.notes = reconcile(base.notes, notes, remote.notes)
        for (key, mark) in pos where mark != base.pos[key] && (mark.at ?? 0) >= (remote.pos[key]?.at ?? 0) {
            result.pos[key] = mark
        }
        result.time += max(0, time - base.time)
        for (day, value) in days {
            result.days[day, default: 0] += max(0, value - (base.days[day] ?? 0))
        }
        for (key, value) in prefs where value != base.prefs[key] { result.prefs[key] = value }
        return result
    }
}

struct Account: Sendable, Codable {
    let uid: Int
    let name, role: String
    var rev: Int
    var state: ReaderState
}

extension Contents {
    // Translate an old anchor on read. Leave saved quotations untouched.
    func locate(_ mark: Mark?, in book: Book) -> (Int, Double) {
        guard let mark, let last = chapters.last else { return (chapter.ch, 0) }
        let old = max(0, mark.ch)
        var index = old
        var ratio = mark.r
        func proportional(_ fraction: Double, useBody: Bool = false) {
            let offset = fraction * Double(max(1, last.offset + last.n))
            index = chapters.lastIndex { Double($0.offset) <= offset } ?? 0
            let part = chapters[index]
            let start = useBody ? (part.bodyStart ?? part.offset) : part.offset
            ratio = (offset - Double(start)) / Double(max(1, part.offset + part.n - start))
        }
        if let pages = book.previousPages, pages > 0, mark.toc != book.revision {
            proportional(mark.pct.map { Double($0) / 100 } ?? Double(old + 1) / Double(pages))
        } else if migration?.kind == "edition" && mark.toc != book.revision {
            let maps = [
                "25517": [0,1,1,1,2,3,4,5,6,7,8,9,9,12,13,15,15,16],
                "24032": [0,11,18,19,20,20,21,22,23,25],
                "7367": [0,0,1,2,3,4,5,7,9,12,14,15,16,17,18,19,21,24,25,26,27,28,29,32,33,34,35,40,45,47,48,49,51],
                "930039": [0,0,0,0,1,2,3,5,11]
            ]
            if let map = maps[book.i], old < map.count { index = map[old] }
            switch book.i {
            case "24032" where old >= 10: index += 17
            case "25606" where old >= 10: index = old == 10 ? 45 : old + 36
            case "25347" where old >= 14: index += 2
            case "26920" where old >= 20: index += 1
            case "27292": index += old >= 10 ? 2 : 1
            case "23822", "27582", "25225": index -= 1
            case "25385" where old <= 31: index -= 1
            case "24264":
                if old == 16 || old == 17 { ratio = (Double(old - 16) + ratio) / 2 }
                if old >= 17 { index -= 1 }
            case "930005": index = old < 3 ? 0 : old <= 57 ? old - 2 : old == 112 ? 110 : old - 3
            case "930025": index -= 4
            case "930090", "930020":
                proportional(mark.pct.map { Double($0) / 100 } ?? (Double(old) + ratio) / (book.i == "930090" ? 110 : 49))
            default: break
            }
        } else if migration?.kind == "rebase930032" && mark.toc != 2 {
            let j = old - (mark.toc == 1 ? 0 : 92)
            let span = min(13, Int(ratio * 14))
            index = j < 14 ? j - 2 : j == 14 ? 12 + span : j + 11
            if j < 2 { ratio = 0 }
            if j == 14 { ratio = ratio * 14 - Double(span) }
        } else if let migration {
            if mark.joined != true, let join = migration.join, old < join.count,
               join[old].count == 3, chapters.indices.contains(join[old][0]) {
                let row = join[old]
                index = row[0]
                ratio = (Double(row[1]) + Double(row[2]) * ratio) / Double(max(1, chapters[index].n))
            }
            if let split = migration.restored25273, mark.toc == 1, split > 0, split < 1 {
                if index == 5 {
                    if ratio >= split { index += 1; ratio = (ratio - split) / (1 - split) }
                    else { ratio /= split }
                } else if index > 5 { index += 1 }
            } else if (mark.toc ?? 0) == 0, let spans = migration.legacySpans,
                      index < spans.count, spans[index].count == 2 {
                let span = spans[index]
                proportional((Double(span[0]) + Double(span[1]) * ratio) / Double(max(1, last.offset + last.n)), useBody: true)
            }
        }
        return (min(chapters.count - 1, max(0, index)), min(1, max(0, ratio)))
    }
}

enum ReaderFace: String, CaseIterable, Sendable {
    case system, hei, song, kai, xiaoWei

    var label: String {
        switch self {
        case .system: "系统字体"
        case .hei: "思源黑体"
        case .song: "思源宋体"
        case .kai: "霞鹜文楷"
        case .xiaoWei: "站酷小薇"
        }
    }

    var webFont: Double { self == .system || self == .hei ? 1 : 0 }

    var postScriptName: String? {
        switch self {
        case .system: nil
        case .hei: "SourceHanSansCN-Regular"
        case .song: "SourceHanSerifCN-Medium"
        case .kai: "LXGWWenKai-Regular"
        case .xiaoWei: "ZCOOLXiaoWei-Regular"
        }
    }
}

// The first iOS release assigned night paper index 2; the Web app uses 3.
// Web texture 3 is retired. Keep both sets of identifiers stable.
struct ReaderPreferences: Equatable {
    static let papers = [0, 1, 3, 2, 4, 5, 6, 7]
    static let patterns = [0, 1, 2, 4, 5, 6, 7, 8, 9, 10, 11, 12]
    var size = 19.0, line = 1.85, margin = 20.0
    var face: ReaderFace = .system
    var bold = false, indent = true, scroll = false
    var theme = 0, texture = 0, day = 0, night = 2
    var automatic = false
    var paragraphGap = true

    mutating func restore(_ prefs: [String: JSON]) {
        if case let .object(print) = prefs["print"] {
            if case let .number(value) = print["size"] { size = min(32, max(15, value)) }
            if case let .number(value) = print["line"] { line = min(2.4, max(1.4, value)) }
            if case let .number(value) = print["pad"] { margin = min(36, max(12, value)) }
            if case let .number(value) = print["font"] {
                face = value == 0 ? .song : .system
                if case let .string(id) = print["iosFace"],
                   let saved = ReaderFace(rawValue: id), saved.webFont == value { face = saved }
            }
            if case let .number(value) = print["weight"] { bold = value == 1 }
            if case let .bool(value) = print["iosParagraphGap"] { paragraphGap = value }
            if case let .bool(value) = print["indent"] { indent = value }
        }
        if case let .bool(value) = prefs["ink"] { scroll = !value }
        if case let .bool(value) = prefs["autoDark"] { automatic = value }
        func index(_ key: String, _ ids: [Int]) -> Int? {
            guard case let .number(value) = prefs[key] else { return nil }
            return ids.firstIndex { Double($0) == value }
        }
        if let i = index("paper", Self.papers) { theme = i }
        if let i = index("texture", Self.patterns) { texture = i }
        if let i = index("lastDay", Self.papers), i != 2 && i != 7 { day = i }
        if let i = index("lastNight", Self.papers), i == 2 || i == 7 { night = i }
    }

    func writeChanges(since base: Self, into prefs: inout [String: JSON]) {
        var print: [String: JSON] = [:]
        if case let .object(previous) = prefs["print"] { print = previous }
        if size != base.size || line != base.line || margin != base.margin || face != base.face ||
            bold != base.bold || indent != base.indent || paragraphGap != base.paragraphGap {
            print["size"] = .number(size)
            print["line"] = .number(line)
            print["pad"] = .number(margin)
            // Web clients understand 0 (serif) and 1 (system) only.
            print["font"] = .number(face.webFont)
            print["iosFace"] = .string(face.rawValue)
            print["weight"] = .number(bold ? 1 : 0)
            print["indent"] = .bool(indent)
            print["iosParagraphGap"] = .bool(paragraphGap)
            prefs["print"] = .object(print)
        }
        if theme != base.theme && !automatic { prefs["paper"] = .number(Double(Self.papers[theme])) }
        if texture != base.texture { prefs["texture"] = .number(Double(Self.patterns[texture])) }
        if day != base.day { prefs["lastDay"] = .number(Double(Self.papers[day])) }
        if night != base.night { prefs["lastNight"] = .number(Double(Self.papers[night])) }
        if scroll != base.scroll { prefs["ink"] = .bool(!scroll) }
        if automatic != base.automatic { prefs["autoDark"] = .bool(automatic) }
    }
}

// Convert premultiplied sRGB to sixteen shades. A fixed ordered screen keeps
// quiet gradients smooth without animating the grain when a page is redrawn.
enum InkDisplay {
    static let thresholds = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]

    static func gray(_ r: UInt8, _ g: UInt8, _ b: UInt8, alpha: UInt8, x: Int, y: Int) -> UInt8 {
        let a = Int(alpha)
        guard a > 0 else { return 0 }
        let luma = (54 * Int(r) + 183 * Int(g) + 19 * Int(b)) * 255 / (256 * a)
        // Match grayscale(1) contrast(1.08) brightness(1.01) before quantization.
        let adjusted = max(0, min(255, (10908 * luma - 103020 + 5000) / 10000))
        let threshold = thresholds[(y & 3) * 4 + (x & 3)]
        let level = min(15, (adjusted + threshold + 1) / 17)
        return UInt8((level * a + 7) / 15)
    }
}

// Canonical coordinates use UTF-16, one newline between nonempty paragraphs,
// one object replacement character per illustration and no running header.
struct Passage: Codable, Hashable, Sendable {
    var offset: Int
    var length: Int
    var before: String
    var after: String
    var sample: String
    var tail: String

    init(_ body: NSString, _ range: NSRange) {
        let start = max(0, min(body.length, range.location))
        let end = start + min(max(0, range.length), body.length - start)
        offset = start
        length = end - start
        func piece(_ a: Int, _ b: Int) -> String {
            body.substring(with: NSRange(location: a, length: b - a))
        }
        before = piece(max(0, start - 18), start)
        after = piece(end, min(end + 18, body.length))
        sample = piece(start, min(start + 32, end))
        tail = piece(max(start, end - 16), end)
    }

    func resolve(in body: NSString) -> NSRange? {
        guard length > 0, length <= body.length, !sample.isEmpty else { return nil }
        func matches(_ start: Int) -> Bool {
            guard start >= 0, start <= body.length - length else { return false }
            let candidate = Passage(body, NSRange(location: start, length: length))
            return candidate.sample == sample && candidate.tail == tail
        }
        let range = NSRange(location: offset, length: length)
        if matches(offset), Passage(body, range) == self { return range }
        // Disambiguate repeated sentences after an insertion or edition update.
        var best: NSRange?
        var highest = -1
        var cursor = 0
        while cursor < body.length {
            let found = body.range(of: sample, options: .literal, range: NSRange(location: cursor, length: body.length - cursor))
            if found.location == NSNotFound { break }
            cursor = found.location + max(1, found.length)
            guard matches(found.location) else { continue }
            let r = NSRange(location: found.location, length: length)
            let other = Passage(body, r)
            let score = (other.before == before ? 2 : 0) + (other.after == after ? 2 : 0) + (other.offset == offset ? 1 : 0)
            if score > highest { highest = score; best = r }
            else if score == highest, let b = best, abs(other.offset - max(0, offset)) < abs(b.location - max(0, offset)) { best = r }
        }
        return best
    }
}

struct BookHit: Decodable, Sendable, Identifiable {
    let ch, offset: Int
    let match, before, after: String
    var id: String { "\(ch)-\(offset)" }
}

struct BookMatches: Decodable, Sendable {
    let hits: [BookHit]
    let next: [Int]?
}

struct ReadingTrail: Sendable {
    struct Point: Equatable, Sendable {
        let chapter: Int
        let ratio: Double
        let offset: Int?
    }
    private(set) var origin: Point?
    mutating func remember(_ point: Point) { if origin == nil { origin = point } }
    mutating func clear() { origin = nil }
}

// A predicted endpoint alone can look like a fling even after a small tug
// has stopped. Require real travel before momentum can commit a page.
enum PageTurnGesture {
    static func direction(width: CGFloat, translation: CGSize, predictedX: CGFloat, velocityX: CGFloat) -> Int? {
        let x = translation.width
        let distance = abs(x)
        guard width > 0, distance > abs(translation.height), x * predictedX > 0 else { return nil }
        let minimumFlick = min(48, max(30, width * 0.10))
        let flick = distance >= minimumFlick && abs(predictedX) > width * 0.35 &&
            x * velocityX > 0 && abs(velocityX) >= 400
        guard distance > width * 0.22 || flick else { return nil }
        return x < 0 ? 1 : -1
    }
}
