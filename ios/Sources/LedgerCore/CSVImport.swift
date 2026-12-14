import Foundation

public enum CSV {
    /// RFC 4180 parser: quotes, escaped quotes, CRLF, BOM; blank lines dropped.
    public static func parse(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var chars = Array(text.unicodeScalars)
        if chars.first == "\u{FEFF}" { chars.removeFirst() }
        var i = 0
        func endRow() { row.append(field); field = ""; if row.contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) { rows.append(row) }; row = [] }
        while i < chars.count {
            let c = chars[i]
            if inQuotes {
                if c == "\"" { if i + 1 < chars.count && chars[i + 1] == "\"" { field.unicodeScalars.append("\""); i += 1 } else { inQuotes = false } }
                else { field.unicodeScalars.append(c) }
            } else if c == "\"" { inQuotes = true }
            else if c == "," { row.append(field); field = "" }
            else if c == "\n" || c == "\r" { if c == "\r" && i + 1 < chars.count && chars[i + 1] == "\n" { i += 1 }; endRow() }
            else { field.unicodeScalars.append(c) }
            i += 1
        }
        endRow()
        return rows
    }

    public enum DateOrder: String, Sendable, CaseIterable { case mdy, dmy }

    /// ISO, YYYY/MM/DD, MM/DD/YYYY or DD/MM/YYYY (by `order`), "Nov 3, 2026". Returns local noon.
    public static func parseDate(_ value: String, order: DateOrder = .mdy, calendar: Calendar = .current) -> Date? {
        let s = value.trimmingCharacters(in: .whitespaces)
        func make(_ y: Int, _ m: Int, _ d: Int) -> Date? {
            guard (1...12).contains(m), (1...31).contains(d) else { return nil }
            return calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12))
        }
        let nums = s.split(whereSeparator: { "-/.".contains($0) || $0 == " " }).prefix(3).map(String.init)
        if nums.count == 3, let a = Int(nums[0]), let b = Int(nums[1]), let c = Int(nums[2].prefix(4)) {
            if nums[0].count == 4 { return make(a, b, c) }
            let y = nums[2].prefix(4).count == 2 ? 2000 + c : c
            return order == .dmy ? make(y, b, a) : make(y, a, b)
        }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX")
        for fmt in ["MMM d, yyyy", "MMMM d, yyyy", "d MMM yyyy"] {
            f.dateFormat = fmt
            if let d = f.date(from: s) { let c = calendar.dateComponents([.year, .month, .day], from: d); return make(c.year!, c.month!, c.day!) }
        }
        return nil
    }

    public struct Mapping: Hashable, Sendable {
        public var hasHeader: Bool
        public var date: Int
        public var merchant: Int
        public var amount: Int
        public var debit: Int
        public var credit: Int
        public var split: Bool
        public var expensesNegative: Bool
        public var order: DateOrder
        public init(hasHeader: Bool, date: Int, merchant: Int, amount: Int, debit: Int, credit: Int, split: Bool, expensesNegative: Bool, order: DateOrder) {
            self.hasHeader = hasHeader; self.date = date; self.merchant = merchant; self.amount = amount
            self.debit = debit; self.credit = credit; self.split = split; self.expensesNegative = expensesNegative; self.order = order
        }
    }

    public struct Row: Hashable, Sendable {
        public var date: Date?
        public var merchant: String
        public var cents: Int?
        public var isValid: Bool { date != nil && !merchant.isEmpty && (cents ?? 0) != 0 }
    }

    public static func guess(_ rows: [[String]]) -> Mapping {
        let first = rows.first ?? []
        let looksNumeric = first.contains { $0.range(of: "^\\s*-?\\$?\\d[\\d,.]*\\s*$", options: .regularExpression) != nil }
        let looksDate = first.contains { $0.range(of: "\\d{1,4}[-/.]\\d{1,2}[-/.]\\d{1,4}", options: .regularExpression) != nil }
        let header = !looksNumeric && !looksDate
        let h = header ? first.map { $0.lowercased() } : []
        func find(_ patterns: [String]) -> Int {
            for p in patterns { if let i = h.firstIndex(where: { $0.range(of: p, options: .regularExpression) != nil }) { return i } }
            return -1
        }
        var m = Mapping(hasHeader: header, date: 0, merchant: 1, amount: 2, debit: -1, credit: -1, split: false, expensesNegative: false, order: .mdy)
        if header {
            m.date = find(["date", "posted"])
            m.merchant = find(["description", "merchant", "payee", "name", "details", "memo"])
            m.amount = find(["amount", "value"])
            m.debit = find(["debit", "withdraw", "money out"])
            m.credit = find(["credit", "deposit", "money in"])
            m.split = m.amount < 0 && m.debit >= 0
        } else if first.count >= 4 {
            m.debit = 2; m.credit = 3; m.split = true
        }
        let body = header ? Array(rows.dropFirst()) : rows
        let dmy = body.prefix(60).contains { r in
            guard m.date >= 0, m.date < r.count, let lead = r[m.date].split(whereSeparator: { "-/.".contains($0) }).first, lead.count <= 2 else { return false }
            return (Int(lead) ?? 0) > 12
        }
        m.order = dmy ? .dmy : .mdy
        return m
    }

    public static func map(_ rows: [[String]], _ m: Mapping) -> [Row] {
        let body = m.hasHeader ? Array(rows.dropFirst()) : rows
        return body.map { r in
            func col(_ i: Int) -> String { i >= 0 && i < r.count ? r[i] : "" }
            var cents: Int?
            if m.split {
                let d = Money.parseCents(col(m.debit)), c = Money.parseCents(col(m.credit))
                if let d, d != 0 { cents = abs(d) } else if let c, c != 0 { cents = -abs(c) }
            } else if let v = Money.parseCents(col(m.amount)) {
                cents = m.expensesNegative ? -v : v
            }
            return Row(date: parseDate(col(m.date), order: m.order), merchant: col(m.merchant).trimmingCharacters(in: .whitespaces), cents: cents)
        }
    }

    /// CSV text with formula-injection protection.
    public static func write(header: [String], rows: [[String]]) -> String {
        func cell(_ v: String) -> String {
            var s = v
            if let f = s.first, "=+-@\t\r".contains(f), Double(s) == nil { s = "'" + s }
            return s.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
        }
        return ([header] + rows).map { $0.map(cell).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }
}
