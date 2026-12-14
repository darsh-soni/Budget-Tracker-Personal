import Foundation

/// Postgres/PostgREST timestamps ("2026-12-13T23:48:36.123456+00:00", "2026-12-13 23:48:36+00").
public enum PGDate {
    nonisolated(unsafe) private static let withFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    nonisolated(unsafe) private static let plain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f
    }()
    private static let lock = NSLock()

    public static func parse(_ raw: String) -> Date? {
        var s = raw.trimmingCharacters(in: .whitespaces)
        if s.count > 10, s[s.index(s.startIndex, offsetBy: 10)] == " " {
            s.replaceSubrange(s.index(s.startIndex, offsetBy: 10)...s.index(s.startIndex, offsetBy: 10), with: "T")
        }
        // Timezone: "+00" → "+00:00", "+0000" → "+00:00"
        if let m = s.range(of: "[+-]\\d{2}$", options: .regularExpression) { s.replaceSubrange(m, with: s[m] + ":00") }
        else if let m = s.range(of: "[+-]\\d{4}$", options: .regularExpression) {
            let z = String(s[m]); s.replaceSubrange(m, with: z.prefix(3) + ":" + z.suffix(2))
        }
        if !s.hasSuffix("Z") && s.range(of: "[+-]\\d{2}:\\d{2}$", options: .regularExpression) == nil { s += "Z" }
        // Fraction: exactly 3 digits
        if let dot = s.firstIndex(of: "."), let end = s[dot...].firstIndex(where: { $0 == "Z" || $0 == "+" || $0 == "-" }) {
            var frac = String(s[s.index(after: dot)..<end])
            frac = String((frac + "000").prefix(3))
            s.replaceSubrange(s.index(after: dot)..<end, with: frac)
        }
        lock.lock(); defer { lock.unlock() }
        return withFraction.date(from: s) ?? plain.date(from: s)
    }

    public static func string(_ date: Date) -> String {
        lock.lock(); defer { lock.unlock() }
        return withFraction.string(from: date)
    }
}

public enum MonthMath {
    public static func start(of date: Date, calendar: Calendar = .current) -> Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? date
    }
    public static func add(_ months: Int, to monthStart: Date, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .month, value: months, to: monthStart) ?? monthStart
    }
    public static func days(in monthStart: Date, calendar: Calendar = .current) -> Int {
        calendar.range(of: .day, in: .month, for: monthStart)?.count ?? 30
    }
}
