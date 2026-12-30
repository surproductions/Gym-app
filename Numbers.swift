import Foundation

// Numbers that come from outside: typed, pasted, in a file, or in an answer from Claude or a friend's phone.
// Compiled into the app, the widget and the Watch app.

extension Int {
    /// Used instead of Swift's own for every decimal number in the app. Swift's stops the app when the number is too big
    /// or isn't one, and a number that got saved would stop it again at every launch. Here far too big is just very big
    /// (with room left to add things up), and not a number is 0.
    init(_ value: Double) {
        let most = 1e15
        self = value.isNaN ? 0 : Int(exactly: Swift.min(most, Swift.max(-most, value)).rounded(.towardZero)) ?? 0
    }
}

extension Calendar {
    /// When the day so many days later (or earlier) starts. Not every day starts at midnight: in Egypt or Chile the clocks
    /// skip that hour once a year. Counted from such a day's start, 1:00, every other day would "start" at 1:00 too, and
    /// nothing kept by the start of its day would be found again.
    func day(_ offset: Int, from date: Date) -> Date {
        let noon = startOfDay(for: date).addingTimeInterval(12 * 3600)
        return startOfDay(for: self.date(byAdding: .day, value: offset, to: noon) ?? noon.addingTimeInterval(Double(offset) * 86_400))
    }
}

/// Reads what people type.
enum Typed {
    /// More than anything typed in the app needs, in any unit. A longer number is a slip or a paste gone wrong.
    static let most = 99_999.0

    /// "12.5", "12,5" and "١٢٫٥" are all 12.5: number pads have the digits and the decimal mark of the phone's region.
    /// nil for anything that isn't a number or is too big to be meant.
    static func number(_ text: String, decimal: String? = Locale.current.decimalSeparator) -> Double? {
        var plain = ""
        for c in text.trimmingCharacters(in: .whitespacesAndNewlines) {
            switch c {
            case "0"..."9", ".", ",", "-": plain.append(c)
            case "٫": plain.append(".")
            case "٬", "\u{A0}", "\u{202F}", "'", "’": continue   // between thousands
            default:
                guard let digit = c.wholeNumberValue, (0...9).contains(digit) else { return nil }
                plain += String(digit)
            }
        }
        let parts = plain.split(separator: ",", omittingEmptySubsequences: false)
        if parts.count > 1 {
            // "1,250" is 1250 where the decimal mark is a point, and 1.25 where it's a comma.
            let thousands = decimal != "," && (1...3).contains(parts[0].count) && !parts[0].hasPrefix("0")
                && parts.dropFirst().allSatisfy { $0.prefix { $0 != "." }.count == 3 }
            guard thousands || parts.count == 2 else { return nil }
            plain = parts.joined(separator: thousands ? "" : ".")
        }
        guard let v = Double(plain), abs(v) <= most else { return nil }
        return v
    }

    /// The first digits in a text as a whole number, for reps and seconds. nil when there aren't any.
    static func whole(_ text: String, digits: Int = 3) -> Int? {
        Int(text.lazy.compactMap(\.wholeNumberValue).filter { (0...9).contains($0) }.prefix(digits).map(String.init).joined())
    }

    /// Whether a saved amount could be real: not negative, and no more than can be typed (99,999 kg, in pounds).
    static func fits(_ value: Double) -> Bool { value >= 0 && value <= 220_500 }
}

extension Date {
    /// "2026-11-02T22:05:00Z", also with parts of a second or "+00:00": the ways the app and the friends server write a
    /// time. nil for anything else. Read by hand because a friend's history has thousands of them, and a formatter for each
    /// held the app up for a moment every time it was opened.
    init?(iso8601 text: String) {
        let c = Array(text.utf8)
        func number(_ from: Int, _ count: Int) -> Int? {
            guard from + count <= c.count else { return nil }
            var n = 0
            for digit in c[from..<from + count] {
                guard (48...57).contains(digit) else { return nil }
                n = n * 10 + Int(digit) - 48
            }
            return n
        }
        let dash = UInt8(ascii: "-"), colon = UInt8(ascii: ":")
        guard c.count >= 20, c[4] == dash, c[7] == dash, c[10] == UInt8(ascii: "T"), c[13] == colon, c[16] == colon,
              let year = number(0, 4), let month = number(5, 2), let day = number(8, 2),
              let hour = number(11, 2), let minute = number(14, 2), let second = number(17, 2),
              (1...12).contains(month), hour < 24, minute < 60, second < 60 else { return nil }
        let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
        guard day >= 1, day <= [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month - 1] else { return nil }

        var i = 19, fraction = 0.0
        if c[i] == UInt8(ascii: ".") {
            var part = 0.1
            i += 1
            let first = i
            while i < c.count, (48...57).contains(c[i]) {
                fraction += Double(c[i] - 48) * part
                part /= 10
                i += 1
            }
            guard i > first else { return nil }
        }
        var offset = 0
        guard i < c.count else { return nil }
        if c[i] == UInt8(ascii: "Z") {
            guard i + 1 == c.count else { return nil }
        } else {
            guard c[i] == UInt8(ascii: "+") || c[i] == dash, i + 6 == c.count, c[i + 3] == colon,
                  let hours = number(i + 1, 2), let minutes = number(i + 4, 2), hours < 24, minutes < 60 else { return nil }
            offset = (hours * 3600 + minutes * 60) * (c[i] == dash ? -1 : 1)
        }
        // Days since 1970, with years that start in March, so a leap day is the last one.
        let y = month > 2 ? year : year - 1, m = (month + 9) % 12
        guard y >= 0 else { return nil }
        let days = y * 365 + y / 4 - y / 100 + y / 400 + (m * 306 + 5) / 10 + day - 1 - 719_468
        self.init(timeIntervalSince1970: Double(days * 86_400 + hour * 3600 + minute * 60 + second - offset) + fraction)
    }
}
