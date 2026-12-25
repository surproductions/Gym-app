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
