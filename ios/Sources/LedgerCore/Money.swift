import Foundation

public enum Money {
    /// Parses "12.34", "$12.34", "CA$1,234.50", "-4.00", "(4.00)", "12,34" into integer cents.
    public static func parseCents(_ input: String) -> Int? {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        var negative = false
        if s.hasPrefix("(") && s.hasSuffix(")") { negative = true; s = String(s.dropFirst().dropLast()) }
        if s.contains("-") || s.contains("\u{2212}") { negative = true }
        if s.range(of: "\\bCR\\b", options: [.regularExpression, .caseInsensitive]) != nil { negative = true }
        s = String(s.filter { $0.isASCII && ($0.isNumber || $0 == "." || $0 == ",") })
        if s.isEmpty { return nil }

        let lastDot = s.lastIndex(of: ".")
        let lastComma = s.lastIndex(of: ",")
        var normalized: String
        func digitsAfter(_ i: String.Index) -> Int { s.distance(from: s.index(after: i), to: s.endIndex) }
        func strip(_ x: Substring) -> String { String(x.filter { $0 != "." && $0 != "," }) }
        switch (lastDot, lastComma) {
        case (nil, nil):
            normalized = s
        case (let d, let c) where c != nil && (d == nil || c! > d!):
            let dec = digitsAfter(c!)
            normalized = (dec > 0 && dec <= 2) ? strip(s[..<c!]) + "." + s[s.index(after: c!)...] : strip(s[...])
        default:
            let d = lastDot!
            let dec = digitsAfter(d)
            normalized = dec <= 2 ? strip(s[..<d]) + "." + s[s.index(after: d)...] : strip(s[...])
        }
        if normalized.hasPrefix(".") { normalized = "0" + normalized }
        if normalized.hasSuffix(".") { normalized += "0" }
        guard let value = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        var cents = value * 100
        var rounded = Decimal()
        NSDecimalRound(&rounded, &cents, 0, .plain)
        let n = NSDecimalNumber(decimal: rounded).intValue
        return negative ? -n : n
    }

    /// Cents → "1234.50" (no currency sign), for text fields and CSV.
    public static func decimalString(_ cents: Int) -> String {
        let sign = cents < 0 ? "-" : ""
        let a = abs(cents)
        return "\(sign)\(a / 100).\(String(format: "%02d", a % 100))"
    }

    /// Cents → "$1,234.50". `compact` drops cents for whole amounts and anything ≥ 1,000.
    public static func format(_ cents: Int, currency: String = "CAD", compact: Bool = false, signed: Bool = false) -> String {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.locale = Locale(identifier: "en_CA")
        f.currencyCode = currency
        f.currencySymbol = symbol(for: currency)
        let value = Double(cents) / 100
        let noCents = compact && (cents % 100 == 0 || abs(cents) >= 100_000)
        f.minimumFractionDigits = noCents ? 0 : 2
        f.maximumFractionDigits = noCents ? 0 : 2
        let text = f.string(from: NSNumber(value: abs(value))) ?? "$\(decimalString(abs(cents)))"
        if cents < 0 { return "−" + text }
        return signed && cents > 0 ? "+" + text : text
    }

    public static func symbol(for currency: String) -> String {
        switch currency {
        case "EUR": return "€"
        case "GBP": return "£"
        default: return "$"
        }
    }
}
