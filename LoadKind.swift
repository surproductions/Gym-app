import Foundation
import Observation
import SwiftData
import SwiftUI

/// What the weight you type for an exercise means, and so which way progress goes.
///
/// Gym logs usually keep these apart: a plain weight (a bar, dumbbells or a machine), a bodyweight move with
/// weight hung on it (dip belt, vest, a dumbbell between the feet), and a bodyweight move with help (an assisted
/// machine or a band), where less weight is harder.
enum LoadKind: String, Codable, CaseIterable, Identifiable {
    case weight, added, assisted

    var id: String { rawValue }

    /// Short name for the button on the exercise.
    var short: String {
        switch self {
        case .weight: "Weight"
        case .added: "Added"
        case .assisted: "Assisted"
        }
    }

    var title: String {
        switch self {
        case .weight: "Weight lifted"
        case .added: "Added weight"
        case .assisted: "Assisted"
        }
    }

    var detail: String {
        switch self {
        case .weight: "Bar, dumbbells, cable or machine. Goes up."
        case .added: "Belt, vest or a dumbbell held with your feet. Goes up."
        case .assisted: "Machine or band helps you. Goes down."
        }
    }

    var symbol: String {
        switch self {
        case .weight: "dumbbell.fill"
        case .added: "plus.circle"
        case .assisted: "minus.circle"
        }
    }

    // MARK: What each exercise starts as

    private static func has(_ n: String, _ words: [String]) -> Bool { words.contains { n.contains($0) } }

    private static let pullUps = ["pull-up", "pullup", "pull up", "chin-up", "chinup", "chin up"]
    /// Pull-up versions done without help: weight can only be added.
    private static let pullUpsWithoutHelp = ["weighted", "unassisted", "negative", "scap", "australian", "inverted", "hang",
                                             "vest", "belt", "dumbbell", "plate"]
    /// Other moves where your own body is the weight, so any weight typed is extra.
    private static let bodyMoves = ["push-up", "pushup", "push up", "press-up", "muscle-up", "muscle up", "inverted row",
                                    "table row", "bodyweight", "pistol", "nordic", "glute-ham", "glute ham", "ghd",
                                    "leg raise", "knee raise", "toes-to-bar", "toes to bar", "plank", "hollow", "l-sit",
                                    "dead bug", "sit-up", "situp", "crunch", "back extension", "hyperextension",
                                    "handstand", "sissy squat", "ab wheel", "dead hang", "dragon flag", "front lever"]
    /// Words that mean a plain weight whatever the move ("Cable crunch", "Machine dip", "Weighted dips or close-grip bench").
    private static let equipment = ["cable", "machine", "barbell", "bench press", "close-grip bench", "pulldown", "smith"]
    /// Moves people also do on an assisted machine or with a band, besides pull-ups.
    private static let oftenAssisted = ["push-up", "pushup", "push up", "press-up", "muscle-up", "muscle up", "inverted row",
                                        "table row", "pistol", "nordic", "glute-ham", "glute ham", "sissy squat",
                                        "handstand", "l-sit", "front lever"]

    private static func isDip(_ n: String) -> Bool {
        n.split(whereSeparator: { !$0.isLetter }).contains { $0 == "dip" || $0 == "dips" }
    }

    static func isMarkedAssisted(_ n: String) -> Bool {
        n.replacingOccurrences(of: "unassisted", with: "").contains("assisted") || n.contains("gravitron")
    }

    /// The kind an exercise's name gives away, or nil when it doesn't.
    static func guess(_ name: String) -> LoadKind? {
        let n = name.lowercased()
        if isMarkedAssisted(n) { return .assisted }
        if has(n, pullUps) { return has(n, pullUpsWithoutHelp) ? .added : .assisted }
        if (isDip(n) || has(n, bodyMoves)) && !has(n, equipment) { return .added }
        return nil
    }

    /// Whether the exercise is commonly done with help as well as with extra weight, so the choice belongs on its card.
    static func commonlyBoth(_ name: String) -> Bool {
        let n = name.lowercased()
        if isMarkedAssisted(n) || has(n, pullUps) { return true }
        if n.contains("machine") { return false }
        return isDip(n) || has(n, oftenAssisted)
    }

    /// `guess`, remembered: charts and totals ask for every set of every exercise.
    static func remembered(_ name: String) -> LoadKind? {
        if let hit = cache.object(forKey: name as NSString) { return LoadKind(rawValue: hit as String) }
        let kind = guess(name)
        cache.setObject((kind?.rawValue ?? "") as NSString, forKey: name as NSString)
        return kind
    }
    private static let cache = NSCache<NSString, NSString>()
}

extension Exercise {
    /// What this exercise's weight means: what was picked for it, otherwise what its name says.
    var load: LoadKind {
        get {
            if let assisted { return assisted ? .assisted : weighted ? .weight : .added }
            switch LoadKind.remembered(name) {
            case .assisted?:
                // "Uses weight" turned off on plain pull-ups in an older version meant any weight was extra.
                return weighted || LoadKind.isMarkedAssisted(name.lowercased()) ? .assisted : .added
            case .added?: return .added
            default: return weighted ? .weight : .added
            }
        }
        set {
            assisted = newValue == .assisted
            weighted = newValue != .added
        }
    }

    var isAssisted: Bool { load == .assisted }

    func with(load kind: LoadKind) -> Exercise {
        var e = self
        e.load = kind
        return e
    }

    /// This exercise the way this person does it.
    func done(by person: UUID?) -> Exercise {
        guard let person, let kind = LoadKinds.shared.kind(person: person, exercise: id) else { return self }
        return with(load: kind)
    }
}

/// Each person's pick per exercise ("mine is assisted, theirs has a belt"), over the exercise's own setting.
@Observable
final class LoadKinds {
    static let shared = LoadKinds()
    private static let key = "exerciseLoadsV1"

    /// "personID|exerciseID" → kind.
    private(set) var all: [String: String]

    private init() {
        all = (UserDefaults.standard.dictionary(forKey: Self.key) as? [String: String]) ?? [:]
    }

    private static func id(_ person: UUID, _ exercise: String) -> String { "\(person.uuidString)|\(exercise)" }

    func kind(person: UUID, exercise: String) -> LoadKind? {
        all[Self.id(person, exercise)].flatMap(LoadKind.init(rawValue:))
    }

    func set(_ kind: LoadKind?, person: UUID, exercise: String) {
        all[Self.id(person, exercise)] = kind?.rawValue
        save()
    }

    /// The exercise itself was changed in the program editor: that goes for everyone.
    func clear(exercise: String) {
        all = all.filter { !$0.key.hasSuffix("|" + exercise) }
        save()
    }

    /// Someone was deleted.
    func forget(_ person: UUID) {
        all = all.filter { !$0.key.hasPrefix(person.uuidString + "|") }
        save()
    }

    /// From a backup: picks already on this phone win.
    func merge(_ incoming: [String: String]) {
        for (k, v) in incoming where all[k] == nil && LoadKind(rawValue: v) != nil { all[k] = v }
        save()
    }

    private func save() { UserDefaults.standard.set(all, forKey: Self.key) }

    /// What to write on a new set: the kind once someone has picked one, otherwise nothing, so sets logged before
    /// anyone chose still follow the first choice.
    func stamp(for ex: Exercise, person: UUID) -> String? {
        ex.assisted != nil || kind(person: person, exercise: ex.id) != nil ? ex.load.rawValue : nil
    }
}

// MARK: - Logged sets

extension SetEntry {
    /// What this set's weight meant when it was logged.
    func load(in ex: Exercise) -> LoadKind { loadKind.flatMap(LoadKind.init(rawValue:)) ?? ex.load }

    func score(in ex: Exercise) -> Double? { comparableScore(weight: weight, reps: reps, load: load(in: ex), exercise: ex) }

    /// "135x8", "+25x6" or "40 assist x8", for text sent to Claude.
    func poundsText(in ex: Exercise) -> String {
        let w = formatPounds(weight)
        guard weight > 0 else { return "\(w)x\(reps)" }
        switch load(in: ex) {
        case .weight: return "\(w)x\(reps)"
        case .added: return "+\(w)x\(reps)"
        case .assisted: return "\(w) assist x\(reps)"
        }
    }

    /// Weight × reps, or 0 where the number isn't weight moved (help, or a timed hold).
    func volume(in ex: Exercise) -> Double {
        ex.isTimed || load(in: ex) == .assisted ? 0 : weight * Double(reps)
    }
}

extension WeightEntry {
    func load(in ex: Exercise) -> LoadKind { loadKind.flatMap(LoadKind.init(rawValue:)) ?? ex.load }
}

/// A set's score, or nil when it can't be compared with how the exercise is done now: a lat pulldown's stack and
/// your own body on the bar aren't on one scale. Assisted, bodyweight and added-weight sets are.
func comparableScore(weight: Double, reps: Int, load: LoadKind, exercise ex: Exercise) -> Double? {
    guard (load == .weight) == (ex.load == .weight) else { return nil }
    return setScore(weight: weight, reps: reps, exercise: ex.load == load ? ex : ex.with(load: load))
}

/// "135 lb", "+25 lb", "40 lb assist", or "bodyweight" for a bodyweight move with neither.
func loadText(_ weight: Double, _ kind: LoadKind) -> String {
    switch kind {
    case .weight: return "\(formatWeight(weight)) \(Units.unit)"
    case .added: return weight > 0 ? "+\(formatWeight(weight)) \(Units.unit)" : "bodyweight"
    case .assisted: return weight > 0 ? "\(formatWeight(weight)) \(Units.unit) assist" : "bodyweight"
    }
}

/// The same in pounds, for text sent to Claude.
func poundsText(_ weight: Double, _ kind: LoadKind) -> String {
    switch kind {
    case .weight: return formatPounds(weight) + " lb"
    case .added: return weight > 0 ? "+" + formatPounds(weight) + " lb" : "bodyweight"
    case .assisted: return weight > 0 ? formatPounds(weight) + " lb assist" : "bodyweight"
    }
}

/// Just the number for a table column, with a sign when it isn't the kind the column is showing.
func loadNumber(_ weight: Double, _ kind: LoadKind, showing: LoadKind) -> String {
    guard kind != showing, weight > 0 else { return formatWeight(weight) }
    switch kind {
    case .weight: return formatWeight(weight)
    case .added: return "+" + formatWeight(weight)
    case .assisted: return "−" + formatWeight(weight)
    }
}

// MARK: - Progression

/// Which weight comes next. Help goes down to none; anything else goes up.
enum Progression {
    static func next(after weight: Double, for ex: Exercise) -> Double? {
        let step = Units.progressionStepLb(ex.step)
        if ex.isAssisted { return weight > 0 ? max(0, weight - step) : nil }
        return weight > 0 ? weight + step : nil
    }

    /// The weight every set was done at, when the last `sessions` workouts all hit the top of the rep range at it.
    /// `sets` are from before today, all of the kind the exercise is now.
    static func mastered(_ sets: [SetEntry], for ex: Exercise, sessions: Int = 1) -> Double? {
        let cal = Calendar.current
        let days = Set(sets.map { cal.startOfDay(for: $0.date) }).sorted(by: >)
        guard let top = ex.repTop, sessions > 0, days.count >= sessions else { return nil }
        var weight: Double?
        for d in days.prefix(sessions) {
            let day = sets.filter { cal.isDate($0.date, inSameDayAs: d) }
            // A set rated "Max" (nothing left) means the weight isn't ready to change yet.
            guard day.count >= ex.sets, let w = day.first?.weight,
                  day.allSatisfy({ same($0.weight, w) && $0.reps >= top }),
                  !day.contains(where: { $0.effort == Effort.max.rawValue }) else { return nil }
            if let weight, !same(weight, w) { return nil }
            weight = weight ?? w
        }
        return weight
    }

    /// The same weight, give or take what's lost showing it to a tenth: 135 lb logged on the Watch and 61.2 kg typed
    /// on the iPhone. The smallest real step (0.5 lb) is well above this.
    static func same(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.2 }

    /// The next weight, when the last `sessionsNeeded` workouts before `since` hit the top of the rep range on every
    /// set at one weight or, without set logs, when the exercise was finished at the same weight two workouts in a
    /// row. nil when it isn't time, or when you've already moved on yourself.
    /// `sets` and `weights` are this person's for this exercise, oldest first.
    static func suggestion(for ex: Exercise, sets: [SetEntry], weights: [WeightEntry], sessions: [Session],
                           since: Date, sessionsNeeded: Int = 1) -> Double? {
        let alike = weights.filter { $0.load(in: ex) == ex.load }
        guard let current = alike.last?.weight, current > 0 else { return nil }
        let older = sets.filter { $0.date < since && $0.load(in: ex) == ex.load }
        if !older.isEmpty {
            guard let w = mastered(older, for: ex, sessions: sessionsNeeded) else { return nil }
            // Less help than that already (or more weight): that's the step up, so nothing more to suggest.
            guard same(w, current) || (ex.isAssisted ? w < current : w > current) else { return nil }
            return next(after: w, for: ex)
        }

        let cal = Calendar.current
        let doneDays = Set(sessions
            .filter { $0.isFinished && $0.completedIDs.contains(ex.id) && $0.startedAt < since }
            .map { cal.startOfDay(for: $0.startedAt) })
            .sorted(by: >)
        guard doneDays.count >= 2 else { return nil }
        func weight(onDay day: Date) -> Double? {
            guard let endOfDay = cal.date(byAdding: .day, value: 1, to: day) else { return nil }
            return alike.last { $0.date < endOfDay }?.weight
        }
        guard let last = weight(onDay: doneDays[0]), let before = weight(onDay: doneDays[1]),
              same(last, current), same(before, current) else { return nil }
        return next(after: current, for: ex)
    }

    /// Auto-progression: the weight to start today on instead of the last one. nil when it's off, it isn't time, or
    /// a weight was already set today.
    static func auto(for ex: Exercise, sets: [SetEntry], weights: [WeightEntry], sessions: [Session],
                     since: Date) -> (old: Double, new: Double)? {
        guard TrainingSettings.autoProgress, ex.load != .added || !ex.isTimed,
              !weights.contains(where: { $0.date >= since && $0.load(in: ex) == ex.load }),
              let old = weights.last(where: { $0.load(in: ex) == ex.load })?.weight,
              let new = suggestion(for: ex, sets: sets, weights: weights, sessions: sessions, since: since,
                                   sessionsNeeded: TrainingSettings.autoProgressSessions) else { return nil }
        return (old, new)
    }

    /// The day's working weight: the least help, or the most weight.
    static func working(_ weights: [Double], for ex: Exercise) -> Double? {
        ex.isAssisted ? weights.min() : weights.max()
    }
}

// MARK: - Changing the kind

/// Sets logged before a kind was ever picked have none written on them. The first change settles what they were.
@MainActor
enum LoadHistory {
    private static func open(_ context: ModelContext, exercise: String, person: UUID?) -> ([SetEntry], [WeightEntry]) {
        let sets = (try? context.fetch(FetchDescriptor<SetEntry>(
            predicate: #Predicate { $0.exerciseID == exercise && $0.loadKind == nil }))) ?? []
        let weights = (try? context.fetch(FetchDescriptor<WeightEntry>(
            predicate: #Predicate { $0.exerciseID == exercise && $0.loadKind == nil }))) ?? []
        guard let person else { return (sets, weights) }
        return (sets.filter { $0.personID == person }, weights.filter { $0.personID == person })
    }

    /// Whether there are earlier weights whose kind is still open.
    static func needsAnswer(_ context: ModelContext, exercise: String, person: UUID?) -> Bool {
        let (sets, weights) = open(context, exercise: exercise, person: person)
        return sets.contains { $0.weight > 0 } || weights.contains { $0.weight > 0 }
    }

    static func settle(_ context: ModelContext, exercise: String, person: UUID?, as kind: LoadKind) {
        let (sets, weights) = open(context, exercise: exercise, person: person)
        sets.forEach { $0.loadKind = kind.rawValue }
        weights.forEach { $0.loadKind = kind.rawValue }
    }

    /// Changes how one person does an exercise from now on. `past` is what their earlier weights were.
    static func change(_ ex: Exercise, to kind: LoadKind, person: UUID, past: LoadKind, context: ModelContext) {
        settle(context, exercise: ex.id, person: person, as: past)
        LoadKinds.shared.set(kind, person: person, exercise: ex.id)
    }
}

/// The three kinds as menu buttons. When there's history that could have been either, sets `asking` instead, for
/// `loadKindQuestion` to ask what it was (a dialog can't come up from inside a menu).
struct LoadKindButtons: View {
    let exercise: Exercise
    /// nil = everyone (the program editor).
    let person: UUID?
    @Binding var asking: LoadKind?
    /// The new kind, and what the weights logged so far were.
    let onPick: (LoadKind, LoadKind) -> Void
    let context: ModelContext

    var body: some View {
        ForEach(LoadKind.allCases) { kind in
            Button { pick(kind) } label: {
                Text(kind.title)
                Text(kind.detail)
                Image(systemName: kind == exercise.load ? "checkmark" : kind.symbol)
            }
        }
    }

    private func pick(_ kind: LoadKind) {
        guard kind != exercise.load else { return }
        if LoadHistory.needsAnswer(context, exercise: exercise.id, person: person) {
            // Once the menu has closed.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { asking = kind }
        } else {
            onPick(kind, exercise.load)
        }
    }
}

extension View {
    /// Asks once what an exercise's earlier weights were, when its kind changes for the first time.
    func loadKindQuestion(_ asking: Binding<LoadKind?>, exercise: Exercise,
                          onPick: @escaping (LoadKind, LoadKind) -> Void) -> some View {
        confirmationDialog("Weights you've already logged", isPresented: Binding(
            get: { asking.wrappedValue != nil }, set: { if !$0 { asking.wrappedValue = nil } }),
            titleVisibility: .visible, presenting: asking.wrappedValue) { kind in
            Button("They were \(kind.title.lowercased()) too") { onPick(kind, kind) }
            Button("They were \(exercise.load.title.lowercased())") { onPick(kind, exercise.load) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("What were your earlier weights for \(exercise.name)? This keeps your records and charts right.")
        }
    }
}

/// Picks what the weight means, from any label.
struct LoadKindMenu<Content: View>: View {
    let exercise: Exercise
    let person: UUID?
    let onPick: (LoadKind, LoadKind) -> Void
    @ViewBuilder var label: () -> Content

    @Environment(\.modelContext) private var context
    @State private var asking: LoadKind?

    var body: some View {
        Menu {
            Section("What the weight means") {
                LoadKindButtons(exercise: exercise, person: person, asking: $asking, onPick: onPick, context: context)
            }
        } label: { label() }
        .loadKindQuestion($asking, exercise: exercise, onPick: onPick)
    }
}

/// The button on an exercise that shows, and changes, what its weight means.
struct LoadKindChip: View {
    let exercise: Exercise
    let person: UUID?
    var height: CGFloat = 30
    let onPick: (LoadKind, LoadKind) -> Void

    /// Only where both ways are common, or help was picked. Every other exercise has it under ··· and in the editor.
    static func shows(for ex: Exercise) -> Bool { ex.isAssisted || LoadKind.commonlyBoth(ex.name) }

    var body: some View {
        LoadKindMenu(exercise: exercise, person: person, onPick: onPick) {
            HStack(spacing: 5) {
                Image(systemName: exercise.isAssisted ? "arrow.down" : "arrow.up").font(.caption2.weight(.heavy))
                Text(exercise.load.short).font(.caption.weight(.bold)).lineLimit(1).fixedSize()
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12).frame(height: height)
            .foregroundStyle(Color.primary)
            .background(Design.tileFill, in: Capsule())
            .contentShape(Capsule())
        }
        .accessibilityLabel("Weight means: \(exercise.load.title). Change")
    }
}
