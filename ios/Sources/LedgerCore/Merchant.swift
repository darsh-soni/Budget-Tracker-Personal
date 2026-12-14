import Foundation

public enum Merchant {
    /// Lowercase, accents removed, punctuation noise turned into spaces, whitespace collapsed.
    public static func normalize(_ merchant: String) -> String {
        let folded = merchant.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX")).lowercased()
        var out = ""
        var lastSpace = true
        for ch in folded {
            let keep = (ch.isASCII && (ch.isLetter || ch.isNumber)) || "&'./+-".contains(ch)
            if keep { out.append(ch); lastSpace = false }
            else if !lastSpace { out.append(" "); lastSpace = true }
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    /// Stable key without store numbers: "STARBUCKS #4521 TORONTO" → "starbucks toronto".
    public static func key(_ merchant: String) -> String {
        var s = normalize(merchant)
        for pattern in ["#\\s*\\d+", "\\b(?:store|str|no)\\.?\\s*\\d+\\b", "\\b\\d{3,}\\b", "\\*+"] {
            s = s.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }
        s = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        return s.isEmpty ? normalize(merchant) : s
    }

    private static func isWordChar(_ c: Character) -> Bool { c.isASCII && (c.isLetter || c.isNumber) }

    private static func boundaryMatch(_ text: String, _ keyword: String) -> Bool {
        guard !keyword.isEmpty else { return false }
        var searchStart = text.startIndex
        while let r = text.range(of: keyword, range: searchStart..<text.endIndex) {
            let beforeOK = r.lowerBound == text.startIndex || !isWordChar(text[text.index(before: r.lowerBound)])
            let afterOK = r.upperBound == text.endIndex || !isWordChar(text[r.upperBound])
            if beforeOK && afterOK { return true }
            searchStart = text.index(after: r.lowerBound)
        }
        return false
    }

    private static func squash(_ s: String) -> String { String(s.filter { $0 != "-" && $0 != "'" && $0 != "." }) }

    /// Keyword on word boundaries; also tried with dashes/dots/apostrophes removed ("Wal-Mart" ↔ "walmart").
    public static func keywordMatches(_ text: String, _ keyword: String) -> Bool {
        let k = keyword.trimmingCharacters(in: .whitespaces)
        return boundaryMatch(text, k) || boundaryMatch(squash(text), squash(k))
    }

    /// User rules beat built-in ones; the longest keyword wins. Returns nil when nothing matches.
    public static func categorize(_ merchant: String, rules: [MerchantRule]) -> String? {
        let text = normalize(merchant), k = key(merchant)
        var best: MerchantRule?
        var bestRank = -1
        for r in rules where keywordMatches(text, r.keyword) || keywordMatches(k, r.keyword) {
            let rank = (r.source == "user" ? 1000 : 0) + r.keyword.count
            if rank > bestRank { best = r; bestRank = rank }
        }
        return best?.categoryId
    }
}

public enum CardMatcher {
    private static func norm(_ s: String) -> String {
        let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX")).lowercased()
        return folded.map { ($0.isASCII && ($0.isLetter || $0.isNumber)) ? $0 : " " }
            .reduce(into: "") { acc, c in if !(c == " " && acc.hasSuffix(" ")) { acc.append(c) } }
            .trimmingCharacters(in: .whitespaces)
    }

    /// Saved alias → exact name → last four digits → unambiguous partial name.
    public static func match(_ raw: String?, cards: [Card], aliases: [CardAlias]) -> String? {
        guard let raw, !raw.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let r = norm(raw)
        let active = cards.filter { !$0.archived }
        if let a = aliases.first(where: { norm($0.alias) == r }), cards.contains(where: { $0.id == a.cardId }) { return a.cardId }
        let exact = active.filter { norm($0.name) == r }
        if exact.count == 1 { return exact[0].id }
        if let m = raw.range(of: "\\d{4}(?!.*\\d{4})", options: .regularExpression) {
            let digits = String(raw[m])
            let byLast4 = active.filter { $0.last4 == digits }
            if byLast4.count == 1 { return byLast4[0].id }
        }
        let fuzzy = active.filter { let n = norm($0.name); return n.count >= 3 && (r.contains(n) || n.contains(r)) }
        return fuzzy.count == 1 ? fuzzy[0].id : nil
    }
}
