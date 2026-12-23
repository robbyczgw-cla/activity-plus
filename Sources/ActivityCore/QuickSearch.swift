import Foundation

/// Ranking for the ⌘K search: how well a query fits a title. Case and accents do not matter.
public enum QuickSearch {
    /// Higher is better, nil = no match. Exact > start of the title > start of a word > inside > letters in order.
    public static func score(_ query: String, in text: String) -> Int? {
        let q = fold(query), t = fold(text)
        guard !q.isEmpty else { return 0 }
        if t == q { return 1000 }
        if t.hasPrefix(q) { return 800 - min(t.count, 100) }
        let words = t.split { !$0.isLetter && !$0.isNumber }
        if words.contains(where: { $0.hasPrefix(q) }) { return 600 - min(t.count, 100) }
        if t.contains(q) { return 400 - min(t.count, 100) }
        // Scattered letters only count for short names, or long titles match everything.
        guard q.count >= 2, t.count <= 30 else { return nil }
        var rest = Substring(t)
        for character in q {
            guard let i = rest.firstIndex(of: character) else { return nil }
            rest = rest[rest.index(after: i)...]
        }
        return 200 - min(t.count, 100)
    }

    /// The best score over a title and its extra search words; words count a little less than the title.
    public static func score(_ query: String, title: String, keywords: [String]) -> Int? {
        let own = score(query, in: title)
        let extra = keywords.compactMap { score(query, in: $0) }.max().flatMap { $0 >= 300 ? $0 - 50 : nil }
        return [own, extra].compactMap { $0 }.max()
    }

    private static func fold(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespaces).folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }
}
