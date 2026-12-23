import Foundation

// The last look at an animation Claude made for an exercise of your own. The figure goes through it with its real skin,
// the way the app's own movements were checked, and anything a real body couldn't do keeps it off the screen.

extension FigSketch {
    /// Goes up when sketches turn into different movements, so the ones already looked at are looked at again.
    static let version = 4
}

extension MoveSpec {
    /// What a real body or gym couldn't do in the finished movement, in words Claude can act on. Empty when it looks
    /// right. Takes about a tenth of a second: not for the main thread.
    func faults() -> [String] {
        guard likeEntry == nil, let body = FigureBody.current else { return [] }
        guard let move = move(id: "") else { return ["the move couldn't be read"] }
        // Without optimization the check is far slower, so the tests look at fewer moments.
        #if DEBUG
        let moments = 3
        #else
        let moments = 10
        #endif
        var out: [String] = []
        for f in FigureChecks(body).check(move, frames: moments, slack: 1.5).findings where !out.contains(f.plain) { out.append(f.plain) }
        return out
    }

    /// Stands for these numbers: the same on every launch, different when anything in them changes.
    var mark: String {
        let e = JSONEncoder()
        e.outputFormatting = .sortedKeys
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in (try? e.encode(self)) ?? Data() { h = (h ^ UInt64(b)) &* 0x100_0000_01b3 }
        return "\(FigSketch.version)-" + String(h, radix: 36)
    }
}
