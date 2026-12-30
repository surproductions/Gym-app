import Foundation

enum Muscle: String, CaseIterable, Codable, Identifiable {
    // In the order they're marked on the figure's skin (see FigureBody.muscles).
    case chest = "Chest", back = "Back", shoulders = "Shoulders", biceps = "Biceps", triceps = "Triceps"
    case quads = "Quads", hamstrings = "Hamstrings", glutes = "Glutes", core = "Core", forearms = "Forearms", calves = "Calves"
    var id: String { rawValue }

    /// Where it is among the muscles marked on the figure's skin.
    var channel: Int { Muscle.allCases.firstIndex(of: self) ?? 0 }

    /// The muscles an exercise works, main one first: what the animation library knows about it, or for a name it
    /// doesn't know, what the words give away.
    static func guess(id: String, name: String) -> [Muscle] {
        let key = (id + "|" + name) as NSString
        if let hit = cache.object(forKey: key) { return hit.muscles }
        let out = FigLibrary.id(exercise: id, name: name).flatMap { FigLibrary.entry($0)?.muscles } ?? fromWords(name)
        cache.setObject(Found(out), forKey: key)
        return out
    }

    private final class Found { let muscles: [Muscle]; init(_ m: [Muscle]) { muscles = m } }
    private static let cache = NSCache<NSString, Found>()

    private static func fromWords(_ name: String) -> [Muscle] {
        let n = name.lowercased()
        let rules: [(String, [Muscle])] = [
            ("calf", [.calves]), ("calves", [.calves]), ("hamstring", [.hamstrings]), ("quad", [.quads]), ("glute", [.glutes]),
            ("hip", [.glutes]), ("leg", [.quads, .glutes]), ("jump", [.quads, .glutes, .calves]), ("clean", [.quads, .glutes, .back, .shoulders]),
            ("snatch", [.quads, .glutes, .back, .shoulders]), ("bench", [.chest, .triceps]), ("chest", [.chest]), ("pec", [.chest]), ("fly", [.chest]),
            ("dip", [.triceps, .chest]), ("pull", [.back, .biceps]), ("row", [.back, .biceps]), ("back", [.back]), ("lats", [.back]),
            ("delt", [.shoulders]), ("shoulder", [.shoulders]), ("trap", [.back]), ("press", [.shoulders, .triceps]), ("raise", [.shoulders]),
            ("curl", [.biceps]), ("bicep", [.biceps]), ("tricep", [.triceps]), ("extension", [.triceps]),
            ("forearm", [.forearms]), ("grip", [.forearms]), ("wrist", [.forearms]), ("core", [.core]), ("abs", [.core]), ("oblique", [.core]), ("twist", [.core]),
        ]
        var out: [Muscle] = []
        for (key, ms) in rules where n.contains(key) { for m in ms where !out.contains(m) { out.append(m) } }
        return out
    }
}
