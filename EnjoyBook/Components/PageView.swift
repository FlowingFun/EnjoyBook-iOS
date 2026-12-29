import SwiftUI
import UIKit

struct Paper: Equatable, Sendable {
    var size: Double
    var lineHeight: Double
    var bold: Bool
    var indent: Bool
    var theme: Int
    var face: ReaderFace
    var scrolling: Bool
    var paragraphGap: Bool

    // TextKit uses points, not Android font metrics. Keep the saved spacing
    // control relative to its middle stop and leave room for tall glyphs.
    func baselineDistance(_ font: UIFont) -> CGFloat {
        let normal: CGFloat
        switch face {
        case .song: normal = font.lineHeight * 1.22
        case .hei: normal = font.lineHeight * 1.20
        case .system: normal = size * 1.72
        case .kai: normal = size * 1.78
        case .xiaoWei: normal = size * 1.70
        }
        let center = min(size * 1.8, max(size * 1.68, normal))
        return max(font.lineHeight, size * 1.32, center + (lineHeight - 1.85) * size)
    }
    // Keep the original three identifiers for readers updating from 1.0.0.
    static let colors: [(name: String, paper: Int, ink: Int, controls: Int)] = [
        ("纯白", 0xFFFFFF, 0x212832, 0x444440),
        ("暖笺", 0xF7F1DA, 0x342E22, 0x554A35),
        ("夜读", 0x1C1C1F, 0xC6C6CA, 0xDEDDD8),
        ("青竹", 0xD6EADB, 0x202E26, 0x354B3E),
        ("墨水屏", 0xEAECE8, 0x1E201D, 0x2F322E),
        ("雾蓝", 0xE1EAF3, 0x233549, 0x3C4850),
        ("藕粉", 0xF3E3E0, 0x402B2B, 0x564343),
        ("深海", 0x172536, 0xBCD0DF, 0xD5DCE0)
    ]
    private var index: Int { Self.colors.indices.contains(theme) ? theme : 0 }
    var night: Bool { index == 2 || index == 7 }
    var ink: UIColor { UIColor(Color(rgb: Self.colors[index].ink)) }
    var accent: Color { Color(rgb: Self.colors[index].controls) }
    // Slider fills follow the paper. Text keeps the stronger foreground contrast.
    var sliderTint: Color {
        switch index {
        case 1: Color(rgb: 0x8B703F)
        case 2: Color(rgb: 0xA9B9CA)
        case 3: Color(rgb: 0x467961)
        case 4: Color(rgb: 0x50564E)
        case 6: Color(rgb: 0x9C6265)
        case 7: Color(rgb: 0x89B6D8)
        default: Color(rgb: 0x3F78AD)
        }
    }
    var background: Color { Color(rgb: Self.colors[index].paper) }
}

// Keep the original intact for switching themes and sharing. Generate a
// monochrome copy only for the visible chapter, and reuse it after reflow.
final class ReaderImage: @unchecked Sendable {
    // Background reflows may overlap when the font slider moves.
    private let lock = NSLock()
    let original: UIImage
    init(_ image: UIImage) { original = image }

    private lazy var monochrome: UIImage = {
        guard let source = original.cgImage,
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return original }
        let width = source.width, height = source.height
        let format = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space, bitmapInfo: format),
              let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return original }
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        for y in 0..<height {
            let row = pixels.advanced(by: y * context.bytesPerRow)
            for x in 0..<width {
                let p = row.advanced(by: 4 * x)
                let shade = InkDisplay.gray(p[0], p[1], p[2], alpha: p[3], x: x, y: y)
                p[0] = shade
                p[1] = shade
                p[2] = shade
            }
        }
        guard let result = context.makeImage() else { return original }
        return UIImage(cgImage: result, scale: original.scale, orientation: original.imageOrientation)
    }()

    func display(on paper: Paper) -> UIImage {
        guard paper.eink else { return original }
        return lock.withLock { monochrome }
    }
}

extension Paper {
    var eink: Bool { theme == 4 }
    var titleInk: UIColor { eink ? UIColor(Color(rgb: 0x161815)) : ink }
    var runningInk: Color { eink ? Color(rgb: 0x60645F) : Color(uiColor: ink).opacity(0.74) }
    var toolbarInk: Color { eink ? Color(rgb: 0x1D201C) : accent }
    // Prefer the system typeface's native weight to outlining every glyph.
    var systemWeight: UIFont.Weight {
        if eink { return bold ? .bold : .medium }
        return bold ? .semibold : .regular
    }
    var stroke: CGFloat {
        if face == .system { return 0 }
        if bold { return -2 }
        if !eink { return 0 }
        // TextKit expresses stroke as a percentage of the font size.
        return -26 / size
    }

    func surface(texture: Int) -> some View {
        background.overlay {
            if eink && (texture == 0 || texture == 1) {
                Image("InkGrain").resizable(resizingMode: .tile).opacity(0.09)
                    .allowsHitTesting(false).accessibilityHidden(true)
            } else {
                PaperTexture(pattern: texture, night: night).grayscale(eink ? 1 : 0)
            }
        }
    }
}

extension View {
    @ViewBuilder func readerBar(_ paper: Paper) -> some View {
        if paper.eink {
            let shape = RoundedRectangle(cornerRadius: 14)
            self.background {
                shape.fill(Color(rgb: 0xE6E8E4))
                    .overlay(shape.strokeBorder(Color(rgb: 0x1C1F1B).opacity(0.18)))
                    .shadow(color: Color(rgb: 0x121612).opacity(0.08), radius: 7, y: 4)
            }
        } else {
            self.liquid(Capsule(), neutral: true)
        }
    }
}

// Construct each independent TextKit stack on one worker thread. Only immutable
// attributed content and integer ranges leave that worker, never the layout manager.
final class Pages: @unchecked Sendable {
    @MainActor private var anchors: [Passage:NSRange] = [:]
    @MainActor func resolved(_ passage: Passage) -> NSRange? {
        if let match = anchors[passage] { return match.location == NSNotFound ? nil : match }
        let match = passage.resolve(in: bodyText)
        if anchors.count >= 2048 { anchors.removeAll(keepingCapacity: true) }
        anchors[passage] = match ?? NSRange(location: NSNotFound, length: 0)
        return match
    }
    private(set) var header = 0
    private(set) var bodyText: NSString = ""
    private(set) var separators: [Int] = []
    func bodyPosition(at ratio: Double) -> Int {
        if ratio <= 0 { return 0 }
        if ratio >= 1 { return bodyText.length }
        var n = Int((ratio * Double(max(1, bodyText.length - separators.count))).rounded())
        for gap in separators {
            if gap > n { break }
            n += 1
        }
        return min(bodyText.length, n)
    }
    func fraction(_ position: Int) -> Double {
        let start = min(bodyText.length, max(0,position))
        let gaps = separators.firstIndex(where: { $0 >= start }) ?? separators.count
        return Double(start - gaps) / Double(max(1, bodyText.length - separators.count))
    }
    private let slices = NSCache<NSNumber, NSAttributedString>()
    private(set) var text = NSAttributedString(string: "")
    private(set) var ranges: [NSRange] = []
    private(set) var starts: [Double] = []
    private(set) var size = CGSize.zero

    init() {}

    init(_ chapter: Chapter, images: [Int: ReaderImage], paper: Paper, size: CGSize) {
        self.size = size
        let font = paper.face.postScriptName.flatMap { UIFont(name: $0, size: paper.size) }
            ?? UIFont.systemFont(ofSize: paper.size, weight: paper.systemWeight)
        let style = NSMutableParagraphStyle()
        let height = paper.baselineDistance(font)
        style.minimumLineHeight = height
        style.maximumLineHeight = height
        style.paragraphSpacing = paper.paragraphGap ? paper.size * 0.5 : 0
        style.lineBreakStrategy = .standard
        // Do not run the hyphenation engine for CJK-only chapters.
        if chapter.body.contains(where: { $0.utf8.contains(where: { (65...90).contains($0) || (97...122).contains($0) }) }) {
            style.hyphenationFactor = 0.65
        }
        style.lineBreakMode = .byWordWrapping
        style.alignment = .justified
        style.firstLineHeadIndent = paper.indent ? paper.size * 2 : 0
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font, .paragraphStyle: style, .foregroundColor: paper.ink,
            .baselineOffset: max(0, (height - font.lineHeight) / 2),
            .strokeWidth: paper.stroke
        ]
        let title = NSMutableParagraphStyle()
        let titleSize = paper.size * 1.26
        let space = size.height < 330 ? titleSize * 0.25 : titleSize * 0.95
        title.minimumLineHeight = titleSize * 1.4
        title.paragraphSpacing = space
        let storage = NSTextStorage()
        storage.beginEditing()
        if !chapter.heading.isEmpty {
            let spacer = NSMutableParagraphStyle()
            spacer.minimumLineHeight = space
            spacer.maximumLineHeight = space
            storage.append(NSAttributedString(string: "\n", attributes: [.font: UIFont.systemFont(ofSize: 1), .paragraphStyle: spacer]))
            storage.append(NSAttributedString(string: chapter.heading + "\n", attributes: [
                .font: UIFont.systemFont(ofSize: titleSize, weight: .semibold), .foregroundColor: paper.titleInk,
                .paragraphStyle: title, .kern: titleSize * (paper.eink ? 0.025 : 0.02), .baselineOffset: titleSize * 0.14
            ]))
        }
        let header = storage.length
        var separators: [Int] = []
        for (line, paragraph) in chapter.body.enumerated() {
            if Task.isCancelled { storage.endEditing(); return }
            let image = images[line]
            guard image != nil || !paragraph.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            if storage.length > header {
                separators.append(storage.length)
                let last = storage.attributes(at: storage.length - 1, effectiveRange: nil)
                storage.append(NSAttributedString(string: "\n", attributes: [
                    .font: font, .paragraphStyle: last[.paragraphStyle] ?? style
                ]))
            }
            if let image {
                let attachment = NSTextAttachment()
                attachment.image = image.display(on: paper)
                let scale = min(size.width / image.original.size.width, size.height * 0.82 / image.original.size.height)
                attachment.bounds = CGRect(x: 0, y: 0, width: image.original.size.width * scale, height: image.original.size.height * scale)
                let imageStyle = NSMutableParagraphStyle()
                imageStyle.alignment = .center
                imageStyle.paragraphSpacing = style.paragraphSpacing
                let fragment = NSMutableAttributedString(attachment: attachment)
                fragment.addAttribute(.paragraphStyle, value: imageStyle, range: NSRange(location: 0, length: 1))
                storage.append(fragment)
            } else {
                storage.append(NSAttributedString(string: paragraph, attributes: attributes))
            }
        }
        storage.endEditing()
        self.header = header
        self.bodyText = (storage.string as NSString).substring(from: header) as NSString
        self.separators = separators.map { $0 - header }
        text = NSAttributedString(attributedString: storage)
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let count = Double(max(1, storage.length - header - separators.count))
        var skipped = 0
        var offset = 0
        while offset < storage.length {
            if Task.isCancelled { return }
            let container = NSTextContainer(size: size)
            container.lineFragmentPadding = 0
            layout.addTextContainer(container)
            let glyphs = layout.glyphRange(for: container)
            let range = layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
            guard NSMaxRange(range) > offset else { break }
            while skipped < separators.count && separators[skipped] < range.location { skipped += 1 }
            starts.append(Double(max(0, range.location - header - skipped)) / count)
            ranges.append(range)
            offset = NSMaxRange(range)
        }
        // Chapter boundaries are prepared on the layout worker before a swipe.
        slices.countLimit = 9
        if !paper.scrolling && !Task.isCancelled {
            for i in ranges.indices.prefix(2) { _ = slice(i) }
            for i in ranges.indices.suffix(2) { _ = slice(i) }
        }
    }

    // A page may begin halfway through a paragraph. Do not indent that line again.
    func slice(_ page: Int) -> NSAttributedString {
        let key = NSNumber(value: page)
        if let cached = slices.object(forKey: key) { return cached }
        let range = ranges[page]
        let fragment = text.attributedSubstring(from: range)
        var immutable = fragment
        if range.location > 0, (text.string as NSString).character(at: range.location - 1) != 10,
           let style = fragment.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle,
           let adjusted = style.mutableCopy() as? NSMutableParagraphStyle {
            let result = NSMutableAttributedString(attributedString: fragment)
            adjusted.firstLineHeadIndent = 0
            let first = (result.string as NSString).paragraphRange(for: NSRange(location: 0, length: 0))
            result.addAttribute(.paragraphStyle, value: adjusted, range: first)
            immutable = NSAttributedString(attributedString: result)
        }
        slices.setObject(immutable, forKey: key)
        return immutable
    }

    func index(at ratio: Double) -> Int {
        if ratio <= 0 { return 0 }
        return starts.lastIndex { $0 <= ratio + 0.0000001 } ?? 0
    }
}

// Keep adjacent pages laid out during the gesture. The page underneath stays
// in place while the leading sheet and its edge shadow travel with the finger.
struct PageSpread: View {
    let pages: Pages
    let page: Int
    let previous: Pages?
    let next: Pages?
    let enteringBackwards: Bool
    let focus: Bool
    let paper: Paper
    let texture: Int
    let margin: CGFloat
    let links: ReaderLinks
    let turn: (Int) -> Void
    @State private var selecting = false

    fileprivate struct Leaf: Identifiable {
        struct ID: Hashable {
            let layout: ObjectIdentifier
            let index: Int
        }
        let id: ID
        let offset: Int
        let content: PageView
    }

    private func makeLeaf(_ layout: Pages, _ index: Int, _ offset: Int) -> Leaf {
        let content = PageView(viewport: pages.size, text: layout.slice(index), scroll: false, ratio: 0,
                               selectionChanged: { active in
            if offset == 0 { selecting = active }
        }, links: links.forPage(layout, offset: offset), base: layout.ranges[index].location, turn: { value in
            if offset == 0 { turn(focus ? value : 0) }
        })
        return Leaf(id: .init(layout: ObjectIdentifier(layout), index: index), offset: offset, content: content)
    }

    private var neighbors: [Leaf] {
        var leaves = [makeLeaf(pages, page, 0)]
        if paper.eink { return leaves }
        if page > 0 {
            leaves.insert(makeLeaf(pages, page - 1, -1), at: 0)
        } else if let previous, let last = previous.ranges.indices.last {
            leaves.insert(makeLeaf(previous, last, -1), at: 0)
        }
        if page + 1 < pages.ranges.count {
            leaves.append(makeLeaf(pages, page + 1, 1))
        } else if let next, !next.ranges.isEmpty {
            leaves.append(makeLeaf(next, 0, 1))
        }
        return leaves
    }

    var body: some View {
        let id = Leaf.ID(layout: ObjectIdentifier(pages), index: page)
        PageMotion(neighbors: neighbors, current: id, size: pages.size, enteringBackwards: enteringBackwards,
                   canGoBack: links.chapter > 0, canAdvance: links.chapter + 1 < links.chapterCount, focus: focus, selecting: selecting, capture: links.capture, paper: paper, texture: texture, margin: margin, turn: turn)
            .onChange(of: id) { selecting = false }
            .task(id: id, priority: .utility) {
                // Prepare the pages just outside the visible stack. Fast consecutive
                // turns cancel superseded work, and the cache remains bounded.
                do { try await Task.sleep(for: .milliseconds(32)) } catch { return }
                let layout = pages, anchor = page, distance = paper.eink ? 1 : 2
                await Task.detached(priority: .utility) {
                    for index in [anchor + distance, anchor - distance] where layout.ranges.indices.contains(index) {
                        _ = layout.slice(index)
                    }
                }.value
            }
    }
}

private struct LeafContent: View {
    let leaf: PageSpread.Leaf
    let revealed: Bool
    @State private var prepared: Bool

    init(leaf: PageSpread.Leaf, revealed: Bool) {
        self.leaf = leaf
        self.revealed = revealed
        _prepared = State(initialValue: revealed)
    }

    var body: some View {
        // A new far neighbor starts fully occluded. Keep TextKit creation
        // out of the commit frame. Never defer a visible or dragged page.
        ZStack {
            if prepared || revealed {
                // A cold chapter can arrive during a slide. Its text must
                // already be opaque in the first exposed strip of the page.
                leaf.content.transition(.identity)
            }
        }
        .task(id: revealed) {
            guard !prepared else { return }
            if !revealed {
                do { try await Task.sleep(for: .milliseconds(48)) } catch { return }
            }
            prepared = true
        }
    }
}

// A second backward turn may interrupt the first before it fills the screen.
// The page now underneath must cover the viewport, even if its old offset
// is still interpolating. Only the top page should slide over it.
private struct LeafSlide: GeometryEffect {
    var x: CGFloat
    var drag: CGFloat
    let offset: Int
    let backwards: Bool

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(x, drag) }
        set { x = newValue.first; drag = newValue.second }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        // On an immediate reversal the backing page becomes current before
        // its old arrival animation ends. Discard that offset, but retain the
        // interactive drag (including springing back after a cancelled drag).
        let resting = offset == 0 && !backwards ? 0 : x
        let shift = offset > 0 ? 0 : resting + drag
        return ProjectionTransform(CGAffineTransform(translationX: shift, y: 0))
    }
}

// Only this layer observes continuous finger motion. Text, selection handlers
// and page identities are constructed by PageSpread outside the gesture loop.
private struct PageMotion: View {
    typealias Leaf = PageSpread.Leaf
    let neighbors: [Leaf]
    let current: Leaf.ID
    let size: CGSize
    let enteringBackwards: Bool
    let canGoBack: Bool
    let canAdvance: Bool
    let focus: Bool
    let selecting: Bool
    let capture: ScrollCapture
    let paper: Paper
    let texture: Int
    let margin: CGFloat
    let turn: (Int) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private struct Stroke {
        var origin: Leaf.ID?
        var translation: CGFloat = 0
    }
    @GestureState private var stroke = Stroke()
    private var translation: CGFloat { stroke.origin == current ? stroke.translation : 0 }

    private var width: CGFloat { size.width + 2 * margin }
    private var displacement: CGFloat {
        if paper.eink || reduceMotion || selecting { return 0 }
        return min(width, max(-width, translation))
    }
    private func position(_ leaf: Leaf) -> CGFloat {
        if leaf.offset < 0 { return -width + max(0, displacement) }
        if leaf.offset > 0 { return 0 }
        if neighbors.last?.offset != 1 { return 0 }
        return min(0, displacement)
    }
    private func insertion(_ leaf: Leaf) -> AnyTransition {
        // A cold backward turn may insert the leading page for the first time.
        if leaf.offset == 0 && enteringBackwards && !reduceMotion && !paper.eink {
            return .asymmetric(insertion: .offset(x: -width), removal: .identity)
        }
        return .identity
    }
    var body: some View {
        ZStack {
            if paper.eink, let sheet = neighbors.first {
                // No sliding layers in ink mode. Reuse one selectable text
                // view and its recognizers, even when the chapter changes.
                sheet.content
                    .frame(width: size.width, height: size.height)
                    .clipped()
            } else {
                ForEach(neighbors) { leaf in
                    let resting: CGFloat = leaf.offset < 0 ? -width : 0
                    LeafContent(leaf: leaf, revealed: leaf.offset == 0 || displacement != 0)
                        .frame(width: size.width, height: size.height)
                        .clipped()
                        .padding(.horizontal, margin)
                        .contentShape(Rectangle())
                        .background { paper.surface(texture: texture) }
                        .overlay(alignment: .trailing) {
                            LinearGradient(colors: [.black.opacity(0.15), .clear], startPoint: .leading, endPoint: .trailing)
                                .frame(width: 24).offset(x: 24).allowsHitTesting(false)
                                .opacity(abs(position(leaf)) < width ? 1 : 0)
                        }
                        .allowsHitTesting(leaf.offset == 0)
                        .accessibilityHidden(leaf.offset != 0)
                        .modifier(LeafSlide(x: resting, drag: position(leaf) - resting,
                                            offset: leaf.offset, backwards: enteringBackwards))
                        .zIndex(-Double(leaf.offset))
                        .transition(insertion(leaf))
                }
            }
        }
        .frame(width: width, height: size.height)
        .clipped()
        .contentShape(Rectangle())
        .overlay {
            HStack(spacing: 0) {
                Color.clear.frame(width: margin).contentShape(Rectangle())
                    .onTapGesture { if !capture.dismissSelection() && !selecting { turn(focus ? -1 : 0) } }
                Spacer()
                Color.clear.frame(width: margin).contentShape(Rectangle())
                    .onTapGesture { if !capture.dismissSelection() && !selecting { turn(focus ? 1 : 0) } }
            }.accessibilityHidden(true)
        }
        .overlay {
            if (displacement < -12 && canAdvance && neighbors.last?.offset != 1) ||
                (displacement > 12 && canGoBack && neighbors.first?.offset != -1) {
                Text(displacement < 0 ? "下一章" : "上一章")
                    .font(.caption).padding(10).background(.regularMaterial, in: Capsule())
                    .frame(maxWidth: .infinity, alignment: displacement < 0 ? .trailing : .leading)
                    .padding(.horizontal, 8).allowsHitTesting(false)
            }
        }
        .simultaneousGesture(DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .updating($stroke) { value, state, _ in
                if state.origin == nil { state.origin = current }
                if !paper.eink && !reduceMotion && !selecting && state.origin == current {
                    state.translation = abs(value.translation.width) > abs(value.translation.height) ? value.translation.width : 0
                }
            }
            .onChanged { _ in capture.pageDragged = true }
            .onEnded { value in
                // If a pending chapter arrived under the finger, this gesture
                // belongs to the outgoing page. Never advance the new one too.
                guard !selecting, stroke.origin == nil || stroke.origin == current,
                      let delta = PageTurnGesture.direction(width: width, translation: value.translation,
                                                            predictedX: value.predictedEndTranslation.width,
                                                            velocityX: value.velocity.width) else { return }
                turn(delta)
            })
        .animation(paper.eink || reduceMotion ? nil : .easeOut(duration: 0.22), value: current)
        .animation(paper.eink || reduceMotion || translation != 0 ? nil : .easeOut(duration: 0.16), value: translation == 0)
        .accessibilityScrollAction { edge in
            if edge == .leading || edge == .trailing { turn(edge == .trailing ? 1 : -1) }
        }
    }
}

// A chapter owns its immutable text and geometry. Visual marks are temporary
// TextKit attributes, never part of the layout cache.
struct ReaderLinks {
    enum Action { case note, excerpt, lookup, share }
    var layout: Pages
    var chapter: Int
    var preceding: Pages?
    var following: Pages?
    var marks: [Int: [Mark]]
    var focusRange: NSRange?
    var offset: Int?
    var jump: UUID
    func forPage(_ pages: Pages, offset: Int) -> Self {
        var copy = self
        if pages !== layout {
            copy.layout = pages
            copy.chapter += offset
            copy.focusRange = nil
        }
        return copy
    }
    var chapterCount: Int
    var night: Bool
    var mono: Bool
    var capture: ScrollCapture
    var choose: (Int, Passage, String, Action) -> Void
    var edit: (Mark) -> Void
    var move: (Int, Int, Bool) -> Void
}

@MainActor final class ScrollCapture {
    // The tap recognizer lives inside TextKit, but the surrounding spread
    // handles drags. Reset per touch, never on a timer or animation end.
    var pageDragged = false
    weak var coordinator: PageView.Coordinator?
    weak var selectionOwner: PageView.Coordinator?
    @discardableResult func dismissSelection() -> Bool {
        guard let owner = selectionOwner else { return false }
        owner.clearSelection()
        return true
    }
    func save() { coordinator?.record() }
}

struct PageView: UIViewRepresentable {
    let viewport: CGSize
    let text: NSAttributedString
    let scroll: Bool
    let ratio: Double
    let selectionChanged: (Bool) -> Void
    let links: ReaderLinks
    var base: Int = 0
    let turn: (Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> UITextView {
        let view = UITextView(usingTextLayoutManager: false)
        view.backgroundColor = .clear
        view.isEditable = false
        view.isSelectable = true
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.contentInsetAdjustmentBehavior = .never
        view.delegate = context.coordinator
        for direction: UISwipeGestureRecognizer.Direction in [.left, .right] where scroll {
            let gesture = UISwipeGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.swipe))
            gesture.direction = direction
            view.addGestureRecognizer(gesture)
        }
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap))
        let track = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.track))
        track.minimumPressDuration = 0
        track.cancelsTouchesInView = false
        track.delegate = context.coordinator
        view.addGestureRecognizer(track)
        tap.delegate = context.coordinator
        tap.cancelsTouchesInView = false
        view.addGestureRecognizer(tap)
        return view
    }
    // Non-scrolling UITextView otherwise proposes its unwrapped intrinsic width.
    // Use the exact text container dimensions on every page, including short final pages.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        viewport
    }

    func updateUIView(_ view: UITextView, context: Context) {
        let owner = context.coordinator
        owner.parent = self
        owner.render(view)
    }

    @MainActor final class Coordinator: NSObject, UITextViewDelegate, UIGestureRecognizerDelegate {
        struct Section {
            let layout: Pages
            let chapter: Int
            let origin: Int
        }
        weak var view: UITextView?
        var lastText: NSAttributedString?
        private weak var tappedText: NSAttributedString?
        private var touchOrigin = CGPoint.zero
        var parent: PageView
        var sections: [Section] = []
        var painted: [(NSRange, Mark)] = []
        var oldMarks: [Int:[Mark]] = [:]
        var oldFocus: NSRange?
        var oldJump: UUID?
        var expanded = false
        var updating = false
        var ignoreTap = false
        var startedWithSelection = false
        var selectionActive = false
        var edgeTask: Task<Void,Never>?
        var direction = 0
        var lastTap = 0.0
        var lastDelta = 0
        var oldPrev: Pages?
        var oldNext: Pages?
        init(_ parent: PageView) { self.parent = parent }

        func render(_ tv: UITextView) {
            view = tv
            let links = parent.links
            let changed = lastText !== parent.text
            if !changed && !parent.scroll && oldFocus == links.focusRange && oldMarks == links.marks { return }
            let jump = oldJump != links.jump
            let updateWindow = parent.scroll && (links.preceding !== oldPrev || links.following !== oldNext)
            if parent.scroll { links.capture.coordinator = self }
            if !changed && !jump && updateWindow && (tv.isDragging || tv.isDecelerating || tv.selectedRange.length > 0) { return }
            if changed || (parent.scroll && (jump || updateWindow)) {
                updating = true
                defer { updating = false }
                let keep = parent.scroll && !jump ? visiblePoint() : nil
                if changed {
                    if links.capture.selectionOwner === self { links.capture.selectionOwner = nil }
                    if !parent.scroll && lastText != nil {
                        if tv.selectedRange.length > 0 { tv.selectedRange = NSRange(location: 0, length: 0) }
                        if tv.isFirstResponder { tv.resignFirstResponder() }
                        lastTap = 0
                    }
                    expanded = false; selectionActive = false; stopEdge()
                }
                lastText = parent.text
                oldJump = links.jump
                oldPrev = links.preceding
                oldNext = links.following
                tv.isScrollEnabled = parent.scroll
                tv.alwaysBounceVertical = parent.scroll
                tv.showsVerticalScrollIndicator = false
                tv.showsHorizontalScrollIndicator = false
                sections = []
                if parent.scroll {
                    let full = NSMutableAttributedString(string: "")
                    func append(_ layout: Pages, _ chapter: Int) {
                        if full.length > 0 { full.append(NSAttributedString(string: "\n")) }
                        sections.append(Section(layout: layout, chapter: chapter, origin: full.length))
                        full.append(layout.text)
                    }
                    if let previous = links.preceding { append(previous, links.chapter - 1) }
                    append(links.layout, links.chapter)
                    if let next = links.following { append(next, links.chapter + 1) }
                    tv.attributedText = full
                    tv.bounds.size = parent.viewport
                    tv.layoutIfNeeded()
                    let target = keep.flatMap { point in
                        sections.first(where: { $0.chapter == point.chapter }).map { $0.origin + point.local }
                    } ?? ((sections.first { $0.chapter == links.chapter }?.origin ?? 0) +
                        ((links.offset ?? 0) > 0 ? links.layout.header + (links.offset ?? 0) : 0))
                    let y = lineY(target) + (keep?.shift ?? 0)
                    let limit = max(0, tv.contentSize.height - tv.bounds.height)
                    tv.setContentOffset(CGPoint(x: 0, y: min(max(0, y), limit)), animated: false)
                } else {
                    sections = [Section(layout: links.layout, chapter: links.chapter, origin: -parent.base)]
                    tv.attributedText = parent.text
                    if tv.contentOffset != .zero { tv.setContentOffset(.zero, animated: false) }
                }
                paint()
            } else if oldMarks != links.marks || oldFocus != links.focusRange { paint() }
        }

        private func lineY(_ index: Int) -> CGFloat {
            guard let tv = view, tv.textStorage.length > 0 else { return 0 }
            let glyph = tv.layoutManager.glyphIndexForCharacter(at: min(tv.textStorage.length - 1, max(0,index)))
            return tv.layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY
        }

        private func visiblePoint() -> (chapter: Int, local: Int, shift: CGFloat)? {
            guard let tv = view, !sections.isEmpty, tv.textStorage.length > 0 else { return nil }
            let y = max(0, tv.contentOffset.y)
            let i = tv.layoutManager.characterIndex(for: CGPoint(x: 1, y: y + 0.5), in: tv.textContainer, fractionOfDistanceBetweenInsertionPoints: nil)
            guard let part = sections.last(where: { $0.origin <= i }) else { return nil }
            return (part.chapter, max(0, i - part.origin), y - lineY(i))
        }

        func record() {
            guard parent.scroll, !updating, let tv = view, let point = visiblePoint(),
                  let part = sections.first(where: { $0.chapter == point.chapter }) else { return }
            if parent.links.preceding !== oldPrev || parent.links.following !== oldNext {
                Task { @MainActor [weak self, weak tv] in
                    if let self, let tv { self.render(tv) }
                }
            }
            let atEnd = tv.contentOffset.y + tv.bounds.height >= tv.contentSize.height - 1
            if atEnd, let last = sections.last, last.chapter > part.chapter {
                // A final short chapter may never reach the top of the viewport.
                parent.links.move(last.chapter, 0, true)
            } else {
                parent.links.move(part.chapter, max(0, point.local - part.layout.header), atEnd)
            }
        }

        private func paint() {
            guard let tv = view else { return }
            let links = parent.links
            // Ordinary turns must not invalidate TextKit layout or open an
            // editing transaction for unannotated pages and their neighbors.
            if links.focusRange == nil && oldFocus == nil && painted.isEmpty &&
                !sections.contains(where: { links.marks[$0.chapter] != nil }) {
                oldMarks = links.marks
                return
            }
            let bounds = NSRange(location: 0, length: tv.textStorage.length)
            let manager = tv.textStorage
            manager.beginEditing()
            defer { manager.endEditing() }
            if !painted.isEmpty || oldFocus != nil {
                for key in [NSAttributedString.Key.underlineStyle, .underlineColor, .backgroundColor] {
                    manager.removeAttribute(key, range: bounds)
                }
            }
            oldMarks = links.marks
            oldFocus = links.focusRange
            painted.removeAll(keepingCapacity: true)
            for part in sections {
                let base = part.origin + part.layout.header
                for mark in links.marks[part.chapter] ?? [] {
                    guard let anchor = mark.passage, let match = part.layout.resolved(anchor) else { continue }
                    let start = base + match.location
                    let end = min(bounds.length, start + match.length)
                    guard end > max(0,start) else { continue }
                    let r = NSRange(location: max(0,start), length: end - max(0,start))
                    let style = mark.inkStyle ?? 0
                    let color: UIColor = links.mono ? .darkGray :
                        style == 1 ? .systemOrange : style == 2 ? .systemTeal : .systemBlue
                    let line: NSUnderlineStyle = style == 1 ? [.single,.patternDash] : style == 2 ? .double : .single
                    manager.addAttributes([.underlineStyle: line.rawValue, .underlineColor: color], range: r)
                    painted.append((r, mark))
                }
                if part.chapter == links.chapter, let range = links.focusRange {
                    let a = base + range.location, b = min(bounds.length, a + range.length)
                    if b > max(a,0) {
                        let highlight: UIColor = links.mono ? .gray : links.night ? .systemTeal : .systemYellow
                        manager.addAttribute(.backgroundColor, value: highlight.withAlphaComponent(0.32),
                            range: NSRange(location: max(a,0), length: b - max(a,0)))
                    }
                }
            }
        }

        @objc func swipe(_ gesture: UISwipeGestureRecognizer) {
            guard parent.scroll, let tv = view, tv.selectedRange.length == 0, !ignoreTap else { return }
            parent.turn(gesture.direction == .left ? 1 : -1)
        }
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            // UIKit may collapse the selection before delivering the reader tap.
            if recognizer is UITapGestureRecognizer {
                tappedText = lastText
                touchOrigin = touch.location(in: nil)
                parent.links.capture.pageDragged = false
                startedWithSelection = selectionActive || (view?.selectedRange.length ?? 0) > 0
            }
            return true
        }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            gestureRecognizer is UILongPressGestureRecognizer || otherGestureRecognizer is UILongPressGestureRecognizer ||
                (startedWithSelection && otherGestureRecognizer is UITapGestureRecognizer)
        }
        func clearSelection() {
            stopEdge()
            if parent.links.capture.selectionOwner === self { parent.links.capture.selectionOwner = nil }
            guard let tv = view else { return }
            updating = true
            if tv.selectedRange.length > 0 {
                tv.selectedRange = NSRange(location: tv.selectedRange.location, length: 0)
            }
            tv.resignFirstResponder()
            updating = false
            selectionActive = false
            parent.selectionChanged(false)
            if expanded { restorePage() }
            else if parent.scroll { render(tv) }
        }
        private func moved(_ gesture: UIGestureRecognizer) -> Bool {
            let point = gesture.location(in: nil)
            return hypot(point.x - touchOrigin.x, point.y - touchOrigin.y) >= 10
        }
        @objc func tap(_ gesture: UITapGestureRecognizer) {
            guard let tv = view else { return }
            if !parent.scroll {
                guard tappedText === lastText, !parent.links.capture.pageDragged, !moved(gesture) else { return }
            }
            handleTap(at: gesture.location(in: tv))
        }
        func handleTap(at point: CGPoint) {
            guard let tv = view else { return }
            if startedWithSelection {
                startedWithSelection = false
                if let selection = tv.selectedTextRange, !selection.isEmpty,
                   tv.selectionRects(for: selection).contains(where: { $0.rect.contains(point) }) { return }
                clearSelection()
                return
            }
            guard tv.selectedRange.length == 0, !ignoreTap, !expanded else { return }
            if !painted.isEmpty {
                let i = tv.layoutManager.characterIndex(for: point, in: tv.textContainer, fractionOfDistanceBetweenInsertionPoints: nil)
                if let found = painted.first(where: { NSLocationInRange(i, $0.0) }) {
                    parent.links.edit(found.1)
                    return
                }
            }
            let x = point.x / max(1, tv.bounds.width)
            let delta = x < 0.28 ? -1 : x > 0.65 ? 1 : 0
            guard CACurrentMediaTime() - lastTap > 0.10 || lastDelta != delta else { return }
            lastTap = CACurrentMediaTime()
            lastDelta = delta
            parent.turn(delta)
        }
        func textViewDidChangeSelection(_ tv: UITextView) {
            guard !updating else { return }
            let active = tv.selectedRange.length > 0
            if !active { stopEdge() }
            guard selectionActive != active else { return }
            selectionActive = active
            if active { parent.links.capture.selectionOwner = self }
            else if parent.links.capture.selectionOwner === self { parent.links.capture.selectionOwner = nil }
            Task { @MainActor [weak self] in
                guard let self, let tv = self.view, (tv.selectedRange.length > 0) == active else { return }
                self.parent.selectionChanged(active)
                if !active && self.expanded { self.restorePage() }
                if !active && self.parent.scroll { self.render(tv) }
            }
        }
        private func stopEdge() {
            edgeTask?.cancel()
            edgeTask = nil
            direction = 0
        }
        // Keep the native selection handles on a single view. Only expand its
        // backing store for an actual cross-page selection, never mid-swipe.
        @objc func track(_ gesture: UILongPressGestureRecognizer) {
            guard let tv = view else { return }
            if gesture.state == .began { ignoreTap = tv.selectedRange.length > 0 || tv.isDecelerating }
            if !parent.scroll && gesture.state == .changed && moved(gesture) {
                parent.links.capture.pageDragged = true
            }
            guard gesture.state == .changed, !parent.scroll, tv.selectedRange.length > 0 else {
                stopEdge()
                return
            }
            ignoreTap = true
            let y = gesture.location(in: tv).y - tv.bounds.minY
            let edge = y < 30 ? -1 : y > tv.bounds.height - 30 ? 1 : 0
            guard direction != edge else { return }
            stopEdge()
            guard edge != 0 else { return }
            direction = edge
            edgeTask = Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .milliseconds(600)) } catch { return }
                for _ in 0..<4 {
                    guard self?.direction == edge else { return }
                    self?.extend(edge)
                    do { try await Task.sleep(for: .milliseconds(900)) } catch { return }
                }
            }
        }
        private func extend(_ edge: Int) {
            guard let tv = view, tv.selectedRange.length > 0 else { return }
            let layout = parent.links.layout
            var range = tv.selectedRange
            if !expanded { range.location += parent.base }
            let index = edge > 0 ? NSMaxRange(range)-1 : range.location
            guard let page = layout.ranges.firstIndex(where: { NSLocationInRange(index,$0) }),
                  layout.ranges.indices.contains(page + edge) else { return }
            let target = layout.ranges[page + edge]
            let cursor = edge > 0 ? target.location : NSMaxRange(target)-1
            let unit = (layout.text.string as NSString).rangeOfComposedCharacterSequence(at: cursor)
            updating = true
            if !expanded {
                expanded = true
                tv.isScrollEnabled = true
                tv.attributedText = layout.text
                sections = [Section(layout: layout, chapter: parent.links.chapter, origin: 0)]
                tv.layoutIfNeeded()
                paint()
            }
            tv.selectedRange = NSUnionRange(range, unit)
            tv.scrollRangeToVisible(unit)
            updating = false
        }
        private func restorePage() {
            expanded = false
            lastText = nil
            if let view { render(view) }
        }
        func textView(_ tv: UITextView, editMenuForTextIn range: NSRange,
                      suggestedActions: [UIMenuElement]) -> UIMenu? {
            guard range.location != NSNotFound, range.length > 0, NSMaxRange(range) <= tv.textStorage.length,
                  let part = sections.last(where: { $0.origin <= range.location }) else { return nil }
            let body = part.layout.bodyText
            let offset = range.location - part.origin - part.layout.header
            guard offset >= 0, offset + range.length <= body.length else { return nil }
            let local = NSRange(location: offset, length: range.length)
            let quote = body.substring(with: local).replacingOccurrences(of: "\u{fffc}", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !quote.isEmpty else { return nil }
            let anchor = Passage(body, local)
            func action(_ title: String, _ intent: ReaderLinks.Action) -> UIAction {
                UIAction(title: title) { [weak self, weak tv] _ in
                    guard let self, let tv, tv.window != nil, tv.selectedRange == range else { return }
                    let choose = self.parent.links.choose
                    self.clearSelection()
                    choose(part.chapter, anchor, quote, intent)
                }
            }
            var items = [action("写笔记", .note), action("摘录", .excerpt), action("搜全书", .lookup), action("分享书摘", .share)]
            if !parent.scroll {
                for (title, edge) in [("向下跨页",1),("向上跨页",-1)] {
                    let i = (edge > 0 ? NSMaxRange(range)-1 : range.location) - part.origin
                    if let page = part.layout.ranges.firstIndex(where: { NSLocationInRange(i,$0) }), part.layout.ranges.indices.contains(page + edge) {
                        items.append(UIAction(title: title) { [weak self] _ in self?.extend(edge) })
                    }
                }
            }
            return UIMenu(children: [UIMenu(options: .displayInline, children: items)] + suggestedActions)
        }
        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { record() }
        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate: Bool) {
            if !willDecelerate { record() }
        }
    }
}

struct PlateView: UIViewRepresentable {
    let image: UIImage
    let size: CGSize
    let turn: (Int) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(turn: turn) }
    @MainActor final class Coordinator: NSObject, UIScrollViewDelegate, UIGestureRecognizerDelegate {
        let page = UIImageView()
        var turn: (Int) -> Void
        init(turn: @escaping (Int) -> Void) { self.turn = turn }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let view = gestureRecognizer.view as? UIScrollView else { return false }
            return view.zoomScale == 1 && !view.isZooming
        }
        @objc func swipe(_ gesture: UISwipeGestureRecognizer) {
            guard let view = gesture.view as? UIScrollView, view.zoomScale == 1, !view.isZooming else { return }
            turn(gesture.direction == .left ? 1 : -1)
        }
        @objc func toggle() { turn(0) }
        @objc func zoom(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view as? UIScrollView else { return }
            zoomAtPoint(view, at: gesture.location(in: page), animated: !UIAccessibility.isReduceMotionEnabled)
        }
        func zoomAtPoint(_ view: UIScrollView, at point: CGPoint, animated: Bool) {
            if view.zoomScale > 1.01 { view.setZoomScale(1, animated: animated); return }
            let w = view.bounds.width / 2.5, h = view.bounds.height / 2.5
            view.zoom(to: CGRect(x: point.x - w/2, y: point.y - h/2, width: w, height: h),
                      animated: animated)
        }
        func viewForZooming(in scrollView: UIScrollView) -> UIView? { page }
    }
    func makeUIView(context: Context) -> UIScrollView {
        let view = UIScrollView()
        view.showsVerticalScrollIndicator = false
        view.showsHorizontalScrollIndicator = false
        view.delegate = context.coordinator
        view.maximumZoomScale = 5
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.toggle))
        let zoom = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.zoom))
        zoom.numberOfTapsRequired = 2
        tap.require(toFail: zoom)
        view.addGestureRecognizer(tap)
        view.addGestureRecognizer(zoom)
        for direction: UISwipeGestureRecognizer.Direction in [.left, .right] {
            let gesture = UISwipeGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.swipe))
            gesture.direction = direction
            gesture.numberOfTouchesRequired = 1
            gesture.delegate = context.coordinator
            view.addGestureRecognizer(gesture)
        }
        context.coordinator.page.contentMode = .scaleAspectFit
        view.addSubview(context.coordinator.page)
        return view
    }
    func updateUIView(_ view: UIScrollView, context: Context) {
        context.coordinator.turn = turn
        let page = context.coordinator.page
        if page.image !== image || page.bounds.size != size {
            view.zoomScale = 1
            page.frame = CGRect(origin: .zero, size: size)
            view.contentSize = size
        }
        if page.image !== image { page.image = image }
    }
}

struct PaperTexture: View {
    static let names = ["素色", "书纸", "细麻", "点阵", "方格", "晨雾", "桉叶", "樱花", "海浪", "银杏", "飞燕", "薰衣草"]
    static let washes = [0x8BA48A, 0xF4A3AA, 0x81B8C9, 0xEFBF60, 0x8194B1, 0xAC90C4]
    private static let artwork = NSDataAsset(name: "Paper").flatMap { UIImage(data: $0.data) }
    let pattern: Int
    var preview = false
    var night = false
    var body: some View {
        GeometryReader { box in
            if pattern == 5 {
                LinearGradient(colors: [Color(rgb: 0xF2BA76), .clear, Color(rgb: 0x819FCA)],
                               startPoint: .topLeading, endPoint: .bottomTrailing).opacity(preview ? 0.68 : 0.21)
            } else if Self.washes.indices.contains(pattern - 6), let artwork = Self.artwork {
                let index = pattern - 6
                let color = Color(rgb: Self.washes[index])
                let side = preview ? min(box.size.height, box.size.width) : min(300, box.size.width * 0.54)
                LinearGradient(colors: [color, .clear, color], startPoint: .bottomLeading, endPoint: .topTrailing)
                    .opacity(preview ? 0.34 : 0.13)
                Image(uiImage: artwork).resizable().frame(width: side * 3, height: side * 2)
                    .offset(x: -CGFloat(index % 3) * side, y: -CGFloat(index / 3) * side)
                    .frame(width: side, height: side, alignment: .topLeading).clipped()
                    .mask(LinearGradient(colors: [.white, .white.opacity(preview ? 1 : 0)],
                                         startPoint: .bottomLeading, endPoint: .topTrailing))
                    .opacity(preview ? 0.92 : 0.26)
                    .blendMode(night ? .screen : .multiply)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: preview ? .center : .bottomLeading)
            } else if (1...4).contains(pattern) {
                Canvas { context, size in
                    let ink = GraphicsContext.Shading.color(night ? .white : Color(rgb: 0x674C32))
                    if pattern == 1 || pattern == 3 {
                        let step: CGFloat = pattern == 1 ? 4 : 12
                        var dots = Path()
                        for y in stride(from: CGFloat(0), to: size.height, by: step) {
                            for x in stride(from: CGFloat(0), to: size.width, by: step) {
                                let phase = pattern == 1 ? sin(x * 19 + y * 7) * 2 : 0
                                dots.addEllipse(in: CGRect(x: x + phase, y: y - phase, width: 1.4, height: 1.4))
                            }
                        }
                        context.fill(dots, with: ink)
                    } else {
                        let step: CGFloat = pattern == 2 ? 4 : 20
                        var grid = Path()
                        for x in stride(from: CGFloat(0), to: size.width, by: step) {
                            grid.move(to: CGPoint(x: x, y: 0))
                            grid.addLine(to: CGPoint(x: x, y: size.height))
                        }
                        for y in stride(from: CGFloat(0), to: size.height, by: step) {
                            grid.move(to: CGPoint(x: 0, y: y))
                            grid.addLine(to: CGPoint(x: size.width, y: y))
                        }
                        context.stroke(grid, with: ink, lineWidth: 0.7)
                    }
                }.opacity(preview ? 0.28 : 0.08)
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}
