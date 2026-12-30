import Foundation

/// The same "random" numbers every time, so a failure can be looked at again.
struct SeededDice: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// JSON with things changed at random: values that make no sense, entries missing or there twice. The higher the chance,
/// the more of it.
func damage(_ v: Any, _ dice: inout SeededDice, _ chance: Double) -> Any {
    if Double.random(in: 0..<1, using: &dice) < chance {
        let junk: [Any] = [NSNull(), "", "abc", -1, 0, 7, 1e300, -1e300, Int.max, Int.min, true, [Any](), [String: Any](),
                           "2026-13-45T99:00:00Z", "0001-01-01T00:00:00Z", "9999-12-31T23:59:59Z", "2026-11-02T22:05:00Z",
                           UUID().uuidString, "💪🏽\u{0}\u{202E}", String(repeating: "x", count: 5000)]
        return junk.randomElement(using: &dice) ?? 0
    }
    if let d = v as? [String: Any] {
        var out: [String: Any] = [:]
        // In order, so a seed always does the same.
        for k in d.keys.sorted() where Double.random(in: 0..<1, using: &dice) >= chance / 4 { out[k] = damage(d[k] ?? 0, &dice, chance) }
        return out
    }
    if let a = v as? [Any] {
        var out = a.map { damage($0, &dice, chance) }
        if Double.random(in: 0..<1, using: &dice) < chance * 4, let twice = out.randomElement(using: &dice) { out.append(twice) }
        return out
    }
    return v
}
