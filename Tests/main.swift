import Foundation

let decoder = JSONDecoder()
let encoder = JSONEncoder()
let api = try APIClient("https://example.org/enjoy-book/")
precondition(api.origin == "https://example.org")
precondition(URL(string: "book/42/toc?ch=3", relativeTo: api.api)?.absoluteString == "https://example.org/enjoy-reading/api/book/42/toc?ch=3")
for address in ["http://example.org", "https://user@example.org", "https://example.org/?secret=1"] {
    precondition((try? APIClient(address)) == nil)
}
let empty = try decoder.decode(ReaderState.self, from: Data("{}".utf8))
precondition(empty == ReaderState())
var base = empty
base.shelf = ["1", "2"]
base.notes = [Mark(ch: 2, r: 0.1, i: "2", text: "A")]
var local = base
local.notes = []
local.shelf = ["2", "3"]
local.pos["2"] = Mark(ch: 3, r: 0.33, at: 100)
local.time = 30
local.days["Mon Jan 01 2024"] = 30
var remote = base
remote.notes.append(Mark(ch: 3, r: 0.5, i: "4", quote: "B"))
remote.shelf = ["1", "4"]
remote.pos["2"] = Mark(ch: 4, r: 0.5, at: 101)
remote.prefs["print"] = .object(["size": .number(23), "indent": .bool(true)])
remote.time = 60
remote.days["Mon Jan 01 2024"] = 60
let merged = local.merged(over: remote, since: base)
precondition(merged.shelf == ["3", "4"] && merged.notes == [remote.notes[1]])
precondition(merged.time == 90 && merged.days.values.first == 90)
precondition(merged.pos == remote.pos && merged.prefs == remote.prefs)
let roundTrip = try decoder.decode(ReaderState.self, from: encoder.encode(merged))
precondition(roundTrip == merged)
let book = try decoder.decode(Book.self, from: Data(#"{"i":"42","t":"测试"}"#.utf8))
let doc = try decoder.decode(Contents.self, from: Data(#"""
{"chapter":{"ch":0,"heading":"一","body":["测试"],"images":[[0,"1","1",null,"AA=="]]},
 "chapters":[{"heading":"一","label":"一","n":100,"offset":0},{"heading":"二","label":"二","n":100,"offset":100}],
 "migration":{"join":[[0,0,100],[1,0,50],[1,50,50]]}}
"""#.utf8))
precondition(doc.locate(Mark(ch: 2, r: 0.5), in: book) == (1, 0.75))
precondition(doc.locate(Mark(ch: 1, r: 0.5, joined: true), in: book) == (1, 0.5))
precondition(AppUpdateChecker.isNewer("1.0.10", than: "1.0.9"))
for path in CommandLine.arguments.dropFirst() {
    let catalog = try decoder.decode(Catalog.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
    precondition(!catalog.books.isEmpty)
    print("Decoded \(catalog.books.count) editions and \(catalog.collections?.count ?? 0) collections")
}
print("Core checks passed")

var preferences = ReaderPreferences()
precondition(preferences.face == .system && preferences.face.postScriptName == nil)
preferences.restore([:])
precondition(preferences.face == .system && preferences.face.label == "系统字体")
var web: [String: JSON] = ["paper": .number(3), "texture": .number(12), "ink": .bool(false),
    "print": .object(["size": .number(23), "pad": .number(999), "font": .number(0), "other": .string("keep")]),
    "avatar": .string("preset:glacier")]
preferences.restore(web)
precondition(preferences.theme == 2 && preferences.texture == 11 && preferences.scroll)
precondition(preferences.size == 23 && preferences.margin == 36 && preferences.face == .song)
let prior = preferences
let untouched = web
preferences.writeChanges(since: prior, into: &web)
precondition(web == untouched)
preferences.theme = 3
preferences.indent = false
preferences.texture = 3
preferences.writeChanges(since: prior, into: &web)
precondition(web["paper"] == .number(2) && web["texture"] == .number(4))
guard case let .object(typography) = web["print"] else { fatalError() }
precondition(typography["other"] == .string("keep") && web["avatar"] == untouched["avatar"])
var restored = ReaderPreferences()
restored.restore(web)
precondition(restored == preferences)
for face in ReaderFace.allCases {
    var changed = ReaderPreferences()
    changed.face = face
    changed.paragraphGap = false
    changed.size = 21
    var prefs = [String: JSON]()
    changed.writeChanges(since: ReaderPreferences(), into: &prefs)
    var next = ReaderPreferences()
    next.restore(prefs)
    precondition(next.face == face && !next.paragraphGap)
    guard case let .object(values) = prefs["print"] else { fatalError() }
    precondition(values["font"] == .number(face == .system || face == .hei ? 1 : 0))
}
print("Reader preferences round trip passed")

let levels = Set((0...255).map { value -> UInt8 in
    let channel = UInt8(value)
    return InkDisplay.gray(channel, channel, channel, alpha: 255, x: 0, y: 0)
})
precondition(levels == Set(stride(from: 0, through: 255, by: 17).map(UInt8.init)))
precondition(InkDisplay.gray(255, 0, 0, alpha: 0, x: 0, y: 0) == 0)
for i in 0..<16 {
    let shade = InkDisplay.gray(0, 124, 80, alpha: 124, x: i % 4, y: i / 4)
    precondition(shade <= 124)
    precondition(shade == InkDisplay.gray(0, 124, 80, alpha: 124, x: 4 + i % 4, y: 4 + i / 4))
}
print("16-level ink, alpha and stable dithering passed")
let indexed = try decoder.decode(Catalog.self, from: Data(#"""
{"books":[{"i":"1","t":"测试","a":"作家","n":800,"rank":2,"tags":["标签"]},
{"i":"2","t":"Café","a":"作家","n":500,"rank":1},{"i":"3","t":"其他","added":9,"a":"其他人"}]}
"""#.utf8))
precondition(indexed.search("CAFE").map(\.i) == ["2"])
precondition(indexed.search("标签").map(\.i) == ["1"])
precondition(indexed.search("", sort: "篇幅最短").map(\.i) == ["2","1","3"])
precondition(indexed.search("作家", sort: "推荐排序").map(\.i) == ["2","1"])
precondition(indexed.latest.first?.i == "3" && indexed.byID["1"]?.t == "测试")
precondition(indexed.matchingAuthors("测试", filter: "多作名家") == ["作家"])
print("Search, catalog ordering and author indexes passed")

precondition(indexed.search("作", sort: "篇幅最短").map(\.i) == ["2", "1"])
precondition(indexed.search("其他人").map(\.i) == ["3"])
precondition(indexed.search("其他书").isEmpty)
precondition(indexed.search("Ｃａｆｅ").map(\.i) == ["2"])
precondition(indexed.search("作家", sort: "最新上架").map(\.i) == ["1", "2"])
let pictures = try decoder.decode([Illustration].self, from: Data(#"[[5,1,1,"first"],[1,1,1,"a"],[2,1,1,"b"],[5,1,1,"last"]]"#.utf8))
let lines = try await loadIllustrations(pictures) { picture in
    if picture.path == "first" { try await Task.sleep(for: .milliseconds(20)) }
    return picture.path ?? ""
}
precondition(lines == [5: "last", 1: "a", 2: "b"])
print("Ordered illustration loads passed")

let duplicate = "月光落在海上。"
let original = "😀第一节\n\(duplicate)\n另一段\n\(duplicate)天亮了。" as NSString
let secondRange = original.range(of: duplicate, options: .backwards)
let location = Passage(original, secondRange)
precondition(location.resolve(in: original) == secondRange)
let shifted = ("插入了一段文字。" + (original as String)) as NSString
precondition(location.resolve(in: shifted) == shifted.range(of: duplicate, options: .backwards))
precondition(location.resolve(in: "全新内容") == nil)
let linked = Mark(ch: 1, r: 0.5, quote: duplicate, passage: location, inkStyle: 2)
let restoredMark = try decoder.decode(Mark.self, from: encoder.encode(linked))
precondition(restoredMark == linked)
var history = ReadingTrail()
history.remember(.init(chapter: 3, ratio: 0.1, offset: 29))
history.remember(.init(chapter: 4, ratio: 0.6, offset: 9))
precondition(history.origin?.offset == 29)
history.clear()
precondition(history.origin == nil)
print("Passage anchors, repeated text, migration, UTF16 and jump return verified")

for width: CGFloat in [320, 375, 402, 430, 830] {
    for sign: CGFloat in [-1, 1] {
        func swipe(_ travel: CGFloat, _ predicted: CGFloat, vertical: CGFloat = 0, speed: CGFloat = 750) -> Int? {
            PageTurnGesture.direction(width: width, translation: CGSize(width: sign * travel, height: vertical),
                                      predictedX: sign * predicted, velocityX: sign * speed)
        }
        let expected = sign < 0 ? 1 : -1
        precondition(swipe(min(36, width * 0.08), width) == nil)
        precondition(swipe(width * 0.12, width * 0.55) == expected)
        precondition(swipe(width * 0.12, width * 0.12) == nil)
        precondition(swipe(width * 0.12, width, speed: 250) == nil)
        precondition(swipe(width * 0.12, width, speed: 0) == nil)
        precondition(swipe(width * 0.3, width * 0.3) == expected)
        precondition(swipe(width * 0.3, -width) == nil)
        precondition(swipe(width * 0.30, width, vertical: width * 0.31) == nil)
    }
}
print("Page gesture travel, direction, cancellation and flick checks passed")

let peopleCatalog = try decoder.decode(Catalog.self, from: Data(#"""
{"books":[{"i":"1","t":"海边","a":"甲、乙","writers":["甲","乙"]},{"i":"2","t":"夏天","a":"[英]丙","writers":["丙"],"aliases":["Charlie"]}]}
"""#.utf8))
precondition(peopleCatalog.byAuthor["乙"]?.first?.i == "1")
precondition(peopleCatalog.searchPeople("海边", books: peopleCatalog.search("海边")) == ["甲","乙"])
precondition(peopleCatalog.searchPeople("charlie", books: peopleCatalog.search("charlie")) == ["丙"])
