#!/bin/bash
# Only run in an exported temporary simulator source tree.
set -eu
if [[ -e .git || "$PWD" == "$(cd "$(dirname "$0")/.." && pwd)" ]]; then
    echo "Use scripts/motion.sh or scripts/reader-turns.sh to create an isolated build." >&2
    exit 1
fi
sed -i '' 's/try await client.fetch("state", method: "PUT", body: body)/Revision(rev: base.rev + 1)/' EnjoyBook/Core/AccountStore.swift
cat >> EnjoyBook/Core/AccountStore.swift <<'SWIFT'
extension AccountStore {
    func setupMotion() {
        client = try! APIClient("https://example.org")
        let books = (1...1282).map { n in
            Book(i: String(n), t: "阅读样本第" + String(n) + "册", a: "示例作者", cat: "中国文学", sub: "散文", summary: nil,
                 edition: nil, lang: "zh", tags: nil, rank: n, pages: nil, added: n, n: 20000, revision: nil, previousPages: nil)
        }
        let rows = books.prefix(12).map { CollectionInfo.Entry(i: $0.i) }
        let lists = (1...6).map { i in
            CollectionInfo(slug: "topic-" + String(i), title: "短篇", kind: "topic", subtitle: "阅读样本", items: rows)
        }
        catalog = Catalog(books: books, collections: lists)
        state.shelf = (1...42).map { String($0) }
        account = Account(uid: 1, name: "读者", role: "reader", rev: 0, state: state)
    }
}
SWIFT
