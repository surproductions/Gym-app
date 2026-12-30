import SwiftData
import SwiftUI

// Changing a set that's already logged: any one of the workout that's going, until it's finished. From the set table, from
// the full-screen mode, or from the list of all of today's sets.

/// A set as it was when its editor opened. A copy, so nothing changes before Save, and a set that's deleted meanwhile (or
/// belongs to someone who is) can't be read any more.
struct SetToEdit: Identifiable, Equatable {
    let id: UUID
    let number: Int
    let exercise: Exercise
    /// What its weight meant when it was logged, which can be something else than what the exercise is now.
    let load: LoadKind
    /// In pounds.
    let weight: Double
    let reps: Int
    let effort: Int?

    @MainActor init(_ s: SetEntry, in ex: Exercise) {
        id = s.id
        number = s.setIndex
        exercise = ex
        load = s.load(in: ex)
        weight = s.weight
        reps = s.reps
        effort = s.effort
    }

    /// As far as it can be put up. A hold timed with the stopwatch (left running, say) can already be past the usual
    /// limit: opening and saving it mustn't cut it short.
    var mostReps: Int { max(reps, exercise.isTimed ? 900 : 100) }

    /// "135 lb × 8", "+25 lb × 6", "45 s".
    static func text(weight: Double, load: LoadKind, reps: Int, timed: Bool) -> String {
        if timed { return "\(reps) s" + (weight > 0 ? " · \(loadText(weight, load))" : "") }
        return "\(loadText(weight, load)) × \(reps)"
    }

    /// What was typed, made into something that can be saved. A weight that wasn't touched stays exactly what it was
    /// (61.2 kg on screen can be 135 lb), and a field left empty means no change.
    func change(weightText: String, reps typed: Int, effort: Int?) -> SetChange {
        let same = weightText.trimmingCharacters(in: .whitespaces) == formatWeight(weight)
        return SetChange(weight: same ? weight : max(0, Units.parse(weightText) ?? weight),
                         reps: typed < 1 ? reps : min(mostReps, typed), effort: effort)
    }
}

/// What a set should be instead.
struct SetChange: Equatable {
    var weight: Double
    var reps: Int
    var effort: Int?
}

enum SetEditing {
    /// Writes the change to the set; its place and time stay. `today` is every set of the exercise in this workout and
    /// `working` the weight it's at now. Returns that weight when it has to follow: it's the day's top weight, unless
    /// another one was already put in for the next set.
    @MainActor
    static func apply(_ change: SetChange, to set: SetEntry, today: [SetEntry], exercise ex: Exercise, working: Double?) -> Double? {
        let before = top(today, ex)
        if set.weight != change.weight { set.weight = change.weight }
        if set.reps != change.reps { set.reps = change.reps }
        if set.effort != change.effort { set.effort = change.effort }
        return follow(from: before, to: top(today, ex), working: working)
    }

    /// The same for a set that's deleted: `today` still has it. With no set left the weight stays, to log it again.
    @MainActor
    static func weightAfterDeleting(_ set: SetEntry, today: [SetEntry], exercise ex: Exercise, working: Double?) -> Double? {
        follow(from: top(today, ex), to: top(today.filter { $0.id != set.id }, ex), working: working)
    }

    @MainActor
    private static func top(_ sets: [SetEntry], _ ex: Exercise) -> Double? {
        Progression.working(sets.filter { $0.load(in: ex) == ex.load }.map(\.weight), for: ex)
    }

    private static func follow(from before: Double?, to now: Double?, working: Double?) -> Double? {
        guard let before, let now, now != before else { return nil }
        if let working, !Progression.same(working, before) { return nil }
        return now
    }
}

/// The exercises of a workout with their sets, for going over all of them.
struct SetGroup: Identifiable {
    let exercise: Exercise
    let sets: [SetEntry]
    /// What's ticked off when its sets are in; nil for one that was swapped out.
    let slot: Exercise?
    var id: String { exercise.id }

    /// The day's list first, in order, then what isn't on it any more (swapped, or skipped when short on time).
    @MainActor
    static func all(_ listed: [(slot: Exercise, exercise: Exercise)], sets: [SetEntry],
                    find: (String) -> Exercise?) -> [SetGroup] {
        let byExercise = Dictionary(grouping: sets, by: \.exerciseID).mapValues { $0.sorted { $0.setIndex < $1.setIndex } }
        var seen: Set<String> = []
        var out: [SetGroup] = []
        for item in listed where seen.insert(item.exercise.id).inserted {
            if let mine = byExercise[item.exercise.id] { out.append(SetGroup(exercise: item.exercise, sets: mine, slot: item.slot)) }
        }
        let others = byExercise.filter { !seen.contains($0.key) }
            .sorted { ($0.value.first?.date ?? .now) < ($1.value.first?.date ?? .now) }
        for (id, mine) in others {
            guard let ex = find(id) else { continue }
            out.append(SetGroup(exercise: ex, sets: mine, slot: nil))
        }
        return out
    }
}

extension [SetGroup] {
    var setCount: Int { reduce(0) { $0 + $1.sets.count } }
    /// In pounds.
    var volume: Double { reduce(0) { total, g in total + g.sets.reduce(0) { $0 + $1.volume(in: g.exercise) } } }
}

// MARK: - One set

struct EditSetSheet: View {
    let logged: SetToEdit
    let tint: Color
    let onSave: (SetChange) -> Void
    let onDelete: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var weightText: String
    @State private var reps: Int
    @State private var effort: Int?
    private enum Field: Hashable { case weight, reps }
    @FocusState private var focus: Field?

    init(set: SetToEdit, tint: Color, onSave: @escaping (SetChange) -> Void, onDelete: @escaping () -> Void) {
        logged = set
        self.tint = tint
        self.onSave = onSave
        self.onDelete = onDelete
        _weightText = State(initialValue: formatWeight(set.weight))
        _reps = State(initialValue: set.reps)
        _effort = State(initialValue: set.effort)
    }

    private var timed: Bool { logged.exercise.isTimed }
    private var repStep: Int { timed ? 5 : 1 }
    private var change: SetChange { logged.change(weightText: weightText, reps: reps, effort: effort) }
    private var changed: Bool { change != SetChange(weight: logged.weight, reps: logged.reps, effort: logged.effort) }

    private var unit: String {
        switch logged.load {
        case .weight: Units.unit
        case .added: "\(Units.unit) added"
        case .assisted: "\(Units.unit) assist"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetTitle("Edit set \(logged.number)", subtitle: logged.exercise.name) { dismiss() }
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 14)
            ScrollView {
                VStack(spacing: 14) {
                    HStack(spacing: 12) {
                        MetricStepperCard(label: "Weight (\(unit))", minusLabel: "Less weight", plusLabel: "More weight",
                                          onMinus: { stepWeight(-1) }, onPlus: { stepWeight(1) }) {
                            TextField("0", text: $weightText)
                                .keyboardType(.decimalPad)
                                .modifier(BigNumber())
                                .focused($focus, equals: .weight)
                                .accessibilityLabel("Weight")
                        }
                        MetricStepperCard(label: timed ? "Seconds" : "Reps", minusLabel: timed ? "Shorter" : "Fewer reps",
                                          plusLabel: timed ? "Longer" : "More reps",
                                          onMinus: { reps = max(1, reps - repStep) },
                                          onPlus: { reps = min(logged.mostReps, reps + repStep) }) {
                            TextField("0", text: Binding(get: { reps > 0 ? "\(reps)" : "" },
                                                         set: { reps = min(logged.mostReps, Typed.whole($0) ?? 0) }))
                                .keyboardType(.numberPad)
                                .modifier(BigNumber())
                                .focused($focus, equals: .reps)
                                .accessibilityLabel(timed ? "Seconds" : "Reps")
                        }
                    }
                    // It counts reps left, so a hold has none (unless it was rated before it became one).
                    if !timed || logged.effort != nil {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("How hard was it?").font(.subheadline.weight(.semibold))
                            EffortButtons(effort: $effort)
                        }
                        .card(padding: 14)
                    }
                    Text(changed ? "Was \(SetToEdit.text(weight: logged.weight, load: logged.load, reps: logged.reps, timed: timed))"
                         : "Change what you like, then save.")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            HStack(spacing: 10) {
                Button(role: .destructive) {
                    dismiss()
                    onDelete()
                } label: {
                    CenteredLabel("Delete", systemImage: "trash").foregroundStyle(.red)
                }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityLabel("Delete set \(logged.number)")
                Button {
                    let new = change
                    focus = nil
                    dismiss()
                    onSave(new)
                } label: {
                    CenteredLabel("Save", systemImage: "checkmark")
                }
                .buttonStyle(PrimaryButtonStyle(tint: tint))
                .accessibilityLabel("Save set \(logged.number)")
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        // A field that was emptied shows its number again.
        .onChange(of: focus) { old, _ in
            if old == .reps && reps < 1 { reps = logged.reps }
            if old == .weight && Units.parse(weightText) == nil { weightText = formatWeight(logged.weight) }
        }
        .sheetBackdrop(tint)
        .presentationDetents([.height(480), .large])
        .presentationCornerRadius(32)
        .crowded()
    }

    /// In the unit that's showing, like the −/+ everywhere else.
    private func stepWeight(_ by: Double) {
        let shown = Typed.number(weightText) ?? Units.show(logged.weight)
        let next = max(0, ((shown + by * Units.stepShown(forLbStep: logged.exercise.step)) * 100).rounded() / 100)
        weightText = formatWeight(Units.toLb(next))
    }

    private struct BigNumber: ViewModifier {
        func body(content: Content) -> some View {
            content
                .multilineTextAlignment(.center)
                .font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())
        }
    }
}

// MARK: - All of today's sets

/// Every set of the workout by exercise; each opens to be changed. For a last look before finishing.
struct TodaysSetsSheet: View {
    let groups: [SetGroup]
    let tint: Color
    let onSave: (SetToEdit, SetChange) -> Void
    let onDelete: (SetToEdit) -> Void

    @State private var editing: SetToEdit?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if groups.isEmpty {
                    Text("No sets logged yet.").foregroundStyle(.secondary)
                }
                ForEach(groups) { group in
                    Section(group.exercise.name) {
                        ForEach(group.sets) { s in row(s, group.exercise) }
                    }
                }
            }
            .menuPage("Today's sets")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .sheet(item: $editing) { e in
            EditSetSheet(set: e, tint: tint, onSave: { onSave(e, $0) }, onDelete: { onDelete(e) })
        }
    }

    private func row(_ s: SetEntry, _ ex: Exercise) -> some View {
        let text = SetToEdit.text(weight: s.weight, load: s.load(in: ex), reps: s.reps, timed: ex.isTimed)
        return Button { editing = SetToEdit(s, in: ex) } label: {
            HStack(spacing: 12) {
                Text("\(s.setIndex)")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(tint)
                    .frame(width: 30, height: 30)
                    .background(tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                Text(text).font(.body.weight(.semibold).monospacedDigit()).foregroundStyle(Color.primary)
                Spacer(minLength: 8)
                if let e = s.effort.flatMap(Effort.init(rawValue:)) {
                    Text(e.label).font(.caption.weight(.bold)).foregroundStyle(e.color)
                }
                Image(systemName: "pencil").font(.subheadline.weight(.semibold)).foregroundStyle(Color.secondary)
            }
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Edit set \(s.setIndex), \(text)")
    }
}
