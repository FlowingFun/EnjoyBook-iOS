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
    var stroke: CGFloat {
        if face != .system && bold { return -2 }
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
    private let slices = NSCache<NSNumber, NSAttributedString>()
    private(set) var text = NSAttributedString(string: "")
    private(set) var ranges: [NSRange] = []
    private(set) var starts: [Double] = []
    private(set) var size = CGSize.zero

    init() {}

    init(_ chapter: Chapter, images: [Int: ReaderImage], paper: Paper, size: CGSize) {
        self.size = size
        let font = paper.face.postScriptName.flatMap { UIFont(name: $0, size: paper.size) }
            ?? UIFont.systemFont(ofSize: paper.size, weight: paper.bold ? .semibold : .regular)
        let style = NSMutableParagraphStyle()
        let height = paper.baselineDistance(font)
        style.minimumLineHeight = height
        style.maximumLineHeight = height
        style.paragraphSpacing = paper.paragraphGap ? paper.size * 0.5 : 0
        style.lineBreakStrategy = .standard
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
        let result = NSMutableAttributedString(attributedString: text.attributedSubstring(from: range))
        if range.location > 0, (text.string as NSString).character(at: range.location - 1) != 10,
           let style = result.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle,
           let adjusted = style.mutableCopy() as? NSMutableParagraphStyle {
            adjusted.firstLineHeadIndent = 0
            let first = (result.string as NSString).paragraphRange(for: NSRange(location: 0, length: 0))
            result.addAttribute(.paragraphStyle, value: adjusted, range: first)
        }
        let immutable = NSAttributedString(attributedString: result)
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
    let annotate: (String, Bool) -> Void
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
                               position: { _ in }, selectionChanged: { active in
            if offset == 0 { selecting = active }
        }, annotate: annotate, turn: { value in turn(focus ? value : 0) })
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
                   focus: focus, selecting: selecting, paper: paper, texture: texture, margin: margin, turn: turn)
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

// Only this layer observes continuous finger motion. Text, selection handlers
// and page identities are constructed by PageSpread outside the gesture loop.
private struct PageMotion: View {
    typealias Leaf = PageSpread.Leaf
    let neighbors: [Leaf]
    let current: Leaf.ID
    let size: CGSize
    let enteringBackwards: Bool
    let focus: Bool
    let selecting: Bool
    let paper: Paper
    let texture: Int
    let margin: CGFloat
    let turn: (Int) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var translation: CGFloat = 0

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
            ForEach(neighbors) { leaf in
                leaf.content
                    .frame(width: size.width, height: size.height)
                    .clipped()
                    .padding(.horizontal, margin)
                    .contentShape(Rectangle())
                    .background { if !paper.eink { paper.surface(texture: texture) } }
                    .overlay(alignment: .trailing) {
                        LinearGradient(colors: [.black.opacity(0.15), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: 24).offset(x: 24).allowsHitTesting(false)
                            .opacity(abs(position(leaf)) < width ? 1 : 0)
                    }
                    .allowsHitTesting(leaf.offset == 0)
                    .accessibilityHidden(leaf.offset != 0)
                    .offset(x: position(leaf))
                    .zIndex(-Double(leaf.offset))
                    .transition(insertion(leaf))
            }
        }
        .frame(width: width, height: size.height)
        .clipped()
        .contentShape(Rectangle())
        .overlay {
            HStack(spacing: 0) {
                Color.clear.frame(width: margin).contentShape(Rectangle())
                    .onTapGesture { if !selecting { turn(focus ? -1 : 0) } }
                Spacer()
                Color.clear.frame(width: margin).contentShape(Rectangle())
                    .onTapGesture { if !selecting { turn(focus ? 1 : 0) } }
            }.accessibilityHidden(true)
        }
        .simultaneousGesture(DragGesture(minimumDistance: 12)
            .updating($translation) { value, state, _ in
                if !paper.eink && !reduceMotion && !selecting && abs(value.translation.width) > abs(value.translation.height) {
                    state = value.translation.width
                }
            }
            .onEnded { value in
                guard !selecting, abs(value.translation.width) > abs(value.translation.height) else { return }
                let distance = value.translation.width
                let projected = value.predictedEndTranslation.width
                guard abs(distance) > width * 0.22 || abs(projected) > width * 0.35 else { return }
                turn(distance < 0 ? 1 : -1)
            })
        .animation(paper.eink || reduceMotion ? nil : .easeOut(duration: 0.22), value: current)
        .animation(paper.eink || reduceMotion || translation != 0 ? nil : .easeOut(duration: 0.16), value: translation == 0)
        .accessibilityScrollAction { edge in
            if edge == .leading || edge == .trailing { turn(edge == .trailing ? 1 : -1) }
        }
    }
}

struct PageView: UIViewRepresentable {
    let viewport: CGSize
    let text: NSAttributedString
    let scroll: Bool
    let ratio: Double
    let position: (Double) -> Void
    let selectionChanged: (Bool) -> Void
    let annotate: (String, Bool) -> Void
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
        context.coordinator.parent = self
        guard context.coordinator.lastText !== text || view.isScrollEnabled != scroll else { return }
        context.coordinator.lastText = text
        view.isScrollEnabled = scroll
        view.showsVerticalScrollIndicator = false
        view.showsHorizontalScrollIndicator = false
        view.attributedText = text
        view.setContentOffset(.zero, animated: false)
        if scroll {
            Task { @MainActor in
                view.layoutIfNeeded()
                view.contentOffset.y = max(0, view.contentSize.height - view.bounds.height) * ratio
            }
        }
    }

    @MainActor final class Coordinator: NSObject, UITextViewDelegate {
        var lastText: NSAttributedString?
        var parent: PageView
        init(_ parent: PageView) { self.parent = parent }
        @objc func swipe(_ gesture: UISwipeGestureRecognizer) {
            guard parent.scroll, let view = gesture.view as? UITextView, view.selectedRange.length == 0 else { return }
            parent.turn(gesture.direction == .left ? 1 : -1)
        }
        @objc func tap(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view as? UITextView, view.selectedRange.length == 0 else { return }
            let x = gesture.location(in: view).x / max(1, view.bounds.width)
            parent.turn(x < 0.28 ? -1 : x > 0.65 ? 1 : 0)
        }
        func textViewDidChangeSelection(_ textView: UITextView) {
            // Moving handles should not copy the selection or rewrite the draft.
            let active = textView.selectedRange.length > 0
            Task { @MainActor in parent.selectionChanged(active) }
        }

        func textView(_ textView: UITextView, editMenuForTextIn range: NSRange,
                      suggestedActions: [UIMenuElement]) -> UIMenu? {
            guard range.location != NSNotFound, range.length > 0,
                  NSMaxRange(range) <= textView.textStorage.length else { return nil }
            let quote = (textView.textStorage.string as NSString).substring(with: range)
                .replacingOccurrences(of: "\u{fffc}", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !quote.isEmpty else { return nil }
            func action(_ title: String, quick: Bool) -> UIAction {
                UIAction(title: title) { [weak self, weak textView] _ in
                    guard let self, let textView, textView.window != nil,
                          textView.selectedRange == range else { return }
                    textView.selectedRange = NSRange(location: range.location, length: 0)
                    self.parent.annotate(quote, quick)
                }
            }
            let tools = UIMenu(options: .displayInline, children: [
                action("写笔记", quick: false), action("摘录", quick: true)
            ])
            return UIMenu(children: [tools] + suggestedActions)
        }
        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { record(scrollView) }
        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate: Bool) {
            if !willDecelerate { record(scrollView) }
        }
        private func record(_ view: UIScrollView) {
            guard parent.scroll else { return }
            parent.position(min(1, max(0, view.contentOffset.y / max(1, view.contentSize.height - view.bounds.height))))
        }
    }
}

struct PlateView: UIViewRepresentable {
    let image: UIImage
    let size: CGSize
    let turn: (Int) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(turn: turn) }
    @MainActor final class Coordinator: NSObject, UIScrollViewDelegate {
        let page = UIImageView()
        var turn: (Int) -> Void
        init(turn: @escaping (Int) -> Void) { self.turn = turn }

        @objc func swipe(_ gesture: UISwipeGestureRecognizer) {
            guard let view = gesture.view as? UIScrollView, view.zoomScale == 1, !view.isZooming else { return }
            turn(gesture.direction == .left ? 1 : -1)
        }
        @objc func toggle() { turn(0) }
        func viewForZooming(in scrollView: UIScrollView) -> UIView? { page }
    }
    func makeUIView(context: Context) -> UIScrollView {
        let view = UIScrollView()
        view.showsVerticalScrollIndicator = false
        view.showsHorizontalScrollIndicator = false
        view.delegate = context.coordinator
        view.maximumZoomScale = 5
        view.addGestureRecognizer(UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.toggle)))
        for direction: UISwipeGestureRecognizer.Direction in [.left, .right] {
            let gesture = UISwipeGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.swipe))
            gesture.direction = direction
            gesture.numberOfTouchesRequired = 1
            view.addGestureRecognizer(gesture)
        }
        context.coordinator.page.contentMode = .scaleAspectFit
        view.addSubview(context.coordinator.page)
        return view
    }
    func updateUIView(_ view: UIScrollView, context: Context) {
        context.coordinator.turn = turn
        let page = context.coordinator.page
        if page.image == nil || page.bounds.size != size {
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
