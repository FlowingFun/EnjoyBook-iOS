
// Appended to ReaderView in a temporary simulator build. Drive the same turn,
// load, pagination and progress paths as the reader, without a network account.
extension ReaderView {
    nonisolated private static func turnFixture(_ index: Int) async throws -> ChapterSource {
        try await Task.sleep(for: .milliseconds(450))
        let sentence = "小船慢慢驶过海湾，阳光落在甲板上，海风从半开的窗户吹进来。"
        let lines = (1...48).map { "第\(index + 1)章第\($0)行　" + sentence }
        return ChapterSource(chapter: Chapter(ch: index, heading: "海边的清晨", body: lines, images: nil))
    }

    private func stressTurns() async {
        let probe = FrameProbe.shared
        while size.width < 60 || size.height < 60 {
            do { try await Task.sleep(for: .milliseconds(20)) } catch { return }
        }
        if ProcessInfo.processInfo.environment["INK_TURNS"] == "1" {
            theme = 4
            try? await Task.sleep(for: .milliseconds(100))
            precondition(paper.eink)
        }
        toc = (0..<2).map { ChapterInfo(heading: "清晨", label: "清晨", offset: $0 * 2000, n: 2000, toc: nil, bodyStart: nil) }
        let first = try! await prepare(0, metrics)
        let last = first.pages.ranges.count - 1
        precondition(last >= 3)
        display(first, at: 0, anchor: 1, pageTurn: false)
        let second = try! await prepare(1, metrics)
        precondition(second.pages.ranges.count >= 4)
        try? await Task.sleep(for: .milliseconds(700))
        if ProcessInfo.processInfo.environment["TURN_GESTURES"] == "1" { return }
        var wrong = 0, empty = 0, crossings = 0, moves = 0, progressErrors = 0
        let check: (Int) -> Void = { expected in
            let expectedChapter = expected <= last ? 0 : 1
            let expectedPage = expected <= last ? expected : expected - last - 1
            if ch != expectedChapter || page != expectedPage { wrong += 1 }
            if !pages.ranges.indices.contains(page) || !hasPage { empty += 1 }
            let mark = store.state.pos[book.i]
            if mark?.ch != ch || mark.map({ pages.index(at: $0.r) }) != page { progressErrors += 1 }
        }

        // Start and finish each sequence on the last page of chapter one.
        for (name, delay) in [("rapid", 85), ("normal", 245)] {
            var position = last
            await probe.begin()
            for _ in 0..<3 {
                for delta in [1,1,1,-1,-1,-1,-1,-1,1,1,1,-1] {
                    let before = ch
                    turn(delta)
                    moves += 1
                    position += delta
                    if ch != before { crossings += 1 }
                    check(position)
                    try? await Task.sleep(for: .milliseconds(delay))
                    check(position)
                }
            }
            try? await Task.sleep(for: .milliseconds(300))
            probe.end(name)
            check(last)
        }
        probe.results["warm"] = [Double(moves), Double(crossings), Double(wrong), Double(progressErrors)]

        // Evict the neighbor. Repeated forward input must not queue a second
        // page, and reversing the pending turn should leave the original page.
        var coldErrors = 0, reverseErrors = 0, lateErrors = 0
        await probe.begin()
        for direction in [1, -1] {
            let origin = direction == 1 ? 0 : 1
            let start = direction == 1 ? last : 0
            let finish = direction == 1 ? 0 : last
            let retained = try! await prepare(origin, metrics)
            for delay in [-1, 0, 80, 330] {
                warming?.cancel()
                display(retained, at: origin, anchor: direction == 1 ? 1 : 0, pageTurn: false)
                save()
                buffer.keep(around: origin, radius: 0)
                try? await Task.sleep(for: .milliseconds(280))
                turn(direction)
                if delay < 0 {
                    for _ in 0..<4 {
                        try? await Task.sleep(for: .milliseconds(70))
                        if pages !== retained.pages || ch != origin || page != start || !hasPage { empty += 1 }
                        turn(direction)
                    }
                } else {
                    if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
                    turn(-direction)
                    if loading || ch != origin || page != start { reverseErrors += 1 }
                }
                try? await Task.sleep(for: .milliseconds(800))
                if delay < 0 {
                    if ch != origin + direction || page != finish || loading { coldErrors += 1 }
                } else if ch != origin || page != start || loading || store.state.pos[book.i]?.ch != origin {
                    lateErrors += 1
                }
            }
        }
        probe.end("cold")
        probe.results["boundary"] = [Double(coldErrors), Double(reverseErrors), Double(lateErrors), Double(empty)]
        probe.save()
    }
}
