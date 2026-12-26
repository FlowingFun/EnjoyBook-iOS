import SwiftUI
import UIKit

struct Paper: Equatable {
    var size: Double
    var spacing: Double
    var theme: Int
    var serif: Bool
    var scrolling: Bool
    var night: Bool { theme == 2 }
    var ink: UIColor { night ? UIColor(white: 0.83, alpha: 1) : UIColor(white: 0.15, alpha: 1) }
    var background: Color {
        switch theme {
        case 1: Color(red: 0.96, green: 0.93, blue: 0.86)
        case 2: Color(red: 0.10, green: 0.11, blue: 0.13)
        default: Color(red: 0.98, green: 0.985, blue: 0.99)
        }
    }
}

@MainActor
struct Pages {
    var text = NSAttributedString(string: "")
    var ranges: [NSRange] = []
    var starts: [Double] = []
    var size = CGSize.zero

    init() {}

    init(_ chapter: Chapter, images: [Int: UIImage], paper: Paper, size: CGSize) {
        self.size = size
        let font = (paper.serif ? UIFont(name: "Songti SC", size: paper.size) : nil) ?? UIFont.systemFont(ofSize: paper.size)
        let style = NSMutableParagraphStyle()
        style.lineSpacing = paper.spacing
        style.paragraphSpacing = paper.spacing
        style.alignment = .justified
        style.firstLineHeadIndent = paper.size * 2
        let storage = NSTextStorage(string: chapter.heading + "\n\n", attributes: [
            .font: UIFont.boldSystemFont(ofSize: paper.size + 4), .foregroundColor: paper.ink
        ])
        let header = storage.length
        var separators: [Int] = []
        for (line, paragraph) in chapter.body.enumerated() {
            if line > 0 {
                separators.append(storage.length)
                storage.append(NSAttributedString(string: "\n", attributes: [.font: font, .paragraphStyle: style]))
            }
            if let image = images[line] {
                let attachment = NSTextAttachment()
                attachment.image = image
                let scale = min(size.width / image.size.width, size.height * 0.82 / image.size.height)
                attachment.bounds = CGRect(x: 0, y: 0, width: image.size.width * scale, height: image.size.height * scale)
                storage.append(NSAttributedString(attachment: attachment))
            } else {
                storage.append(NSAttributedString(string: paragraph, attributes: [
                    .font: font, .paragraphStyle: style, .foregroundColor: paper.ink
                ]))
            }
        }
        text = NSAttributedString(attributedString: storage)
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let count = Double(max(1, storage.length - header - separators.count))
        var skipped = 0
        var offset = 0
        while offset < storage.length {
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
    }

    // A page may begin halfway through a paragraph. Do not indent that line again.
    func slice(_ page: Int) -> NSAttributedString {
        let range = ranges[page]
        let result = NSMutableAttributedString(attributedString: text.attributedSubstring(from: range))
        if range.location > 0, (text.string as NSString).character(at: range.location - 1) != 10,
           let style = result.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle,
           let adjusted = style.mutableCopy() as? NSMutableParagraphStyle {
            adjusted.firstLineHeadIndent = 0
            let first = (result.string as NSString).paragraphRange(for: NSRange(location: 0, length: 0))
            result.addAttribute(.paragraphStyle, value: adjusted, range: first)
        }
        return result
    }

    func index(at ratio: Double) -> Int {
        if ratio <= 0 { return 0 }
        return starts.lastIndex { $0 <= ratio + 0.0000001 } ?? 0
    }
}

struct PageView: UIViewRepresentable {
    let text: NSAttributedString
    let scroll: Bool
    let ratio: Double
    let position: (Double) -> Void
    let selected: (String) -> Void
    let turn: (Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> UITextView {
        let view = UITextView(usingTextLayoutManager: false)
        view.backgroundColor = .clear
        view.isEditable = false
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.contentInsetAdjustmentBehavior = .never
        view.delegate = context.coordinator
        for direction: UISwipeGestureRecognizer.Direction in [.left, .right] {
            let gesture = UISwipeGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.swipe))
            gesture.direction = direction
            view.addGestureRecognizer(gesture)
        }
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap))
        tap.cancelsTouchesInView = false
        view.addGestureRecognizer(tap)
        return view
    }
    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        guard view.attributedText != text || view.isScrollEnabled != scroll else { return }
        view.isScrollEnabled = scroll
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
        var parent: PageView
        init(_ parent: PageView) { self.parent = parent }
        @objc func swipe(_ gesture: UISwipeGestureRecognizer) {
            guard let view = gesture.view as? UITextView, view.selectedRange.length == 0 else { return }
            parent.turn(gesture.direction == .left ? 1 : -1)
        }
        @objc func tap(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view as? UITextView, view.selectedRange.length == 0 else { return }
            let x = gesture.location(in: view).x / max(1, view.bounds.width)
            parent.turn(x < 0.25 ? -1 : x > 0.75 ? 1 : 0)
        }
        func textViewDidChangeSelection(_ textView: UITextView) {
            guard let range = textView.selectedTextRange, !range.isEmpty else { return }
            let value = textView.text(in: range) ?? ""
            Task { @MainActor in parent.selected(String(value.prefix(4000))) }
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
        let turn: (Int) -> Void
        init(turn: @escaping (Int) -> Void) { self.turn = turn }

        @objc func swipe(_ gesture: UISwipeGestureRecognizer) {
            guard let view = gesture.view as? UIScrollView, view.zoomScale == 1, !view.isZooming else { return }
            turn(gesture.direction == .left ? 1 : -1)
        }
        func viewForZooming(in scrollView: UIScrollView) -> UIView? { page }
    }
    func makeUIView(context: Context) -> UIScrollView {
        let view = UIScrollView()
        view.delegate = context.coordinator
        view.maximumZoomScale = 5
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
        let page = context.coordinator.page
        if page.image !== image || page.bounds.size != size {
            view.zoomScale = 1
            page.image = image
            page.frame = CGRect(origin: .zero, size: size)
            view.contentSize = size
        }
    }
}
