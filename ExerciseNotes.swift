import Foundation
import Observation
import SwiftUI

/// A note per person and exercise ("left shoulder tight", "use the blue machine"), shown every time you do it.
@Observable
final class ExerciseNotes {
    static let shared = ExerciseNotes()
    private static let key = "exerciseNotesV1"

    private(set) var all: [String: String]

    private init() {
        all = (UserDefaults.standard.dictionary(forKey: Self.key) as? [String: String]) ?? [:]
    }

    private static func id(_ person: UUID, _ exercise: String) -> String { "\(person.uuidString)|\(exercise)" }

    func note(person: UUID, exercise: String) -> String? {
        let n = all[Self.id(person, exercise)]?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (n?.isEmpty ?? true) ? nil : n
    }

    func set(_ text: String?, person: UUID, exercise: String) {
        let t = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        all[Self.id(person, exercise)] = t.isEmpty ? nil : t
        UserDefaults.standard.set(all, forKey: Self.key)
    }

    /// Someone was deleted.
    func forget(_ person: UUID) {
        all = all.filter { !$0.key.hasPrefix(person.uuidString + "|") }
        UserDefaults.standard.set(all, forKey: Self.key)
    }

    /// From a backup: notes already on this phone win.
    func merge(_ incoming: [String: String]) {
        for (k, v) in incoming where all[k] == nil && !v.isEmpty { all[k] = v }
        UserDefaults.standard.set(all, forKey: Self.key)
    }
}

/// How hard a set felt, as reps left in the tank.
enum Effort: Int, CaseIterable, Identifiable {
    case max = 0, hard = 1, good = 2, easy = 3
    var id: Int { rawValue }

    var label: String {
        switch self {
        case .easy: return "Easy"
        case .good: return "Good"
        case .hard: return "Hard"
        case .max: return "Max"
        }
    }

    var detail: String {
        switch self {
        case .easy: return "3+ reps left"
        case .good: return "2 reps left"
        case .hard: return "1 rep left"
        case .max: return "Nothing left"
        }
    }

    var symbol: String {
        switch self {
        case .easy: return "gauge.with.dots.needle.0percent"
        case .good: return "gauge.with.dots.needle.33percent"
        case .hard: return "gauge.with.dots.needle.67percent"
        case .max: return "gauge.with.dots.needle.100percent"
        }
    }
}


/// A small chip on a logged set to rate how hard it was (or change the rating).
struct EffortMenu: View {
    @Bindable var entry: SetEntry
    var tint: Color = .accentColor

    private var effort: Effort? { entry.effort.flatMap(Effort.init(rawValue:)) }

    var body: some View {
        Menu {
            ForEach(Effort.allCases.reversed()) { e in
                Button { entry.effort = e.rawValue } label: { Label("\(e.label) · \(e.detail)", systemImage: e.symbol) }
            }
            if entry.effort != nil {
                Button("Clear", role: .destructive) { entry.effort = nil }
            }
        } label: {
            Text(effort?.label ?? "Rate")
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background((effort == nil ? Color.secondary : effort!.color).opacity(0.15), in: Capsule())
                .foregroundStyle(effort == nil ? Color.secondary : effort!.color)
        }
        .accessibilityLabel(effort.map { "Effort: \($0.label). Change" } ?? "Rate how hard this set was")
    }
}

extension Effort {
    var color: Color {
        switch self {
        case .easy: return .green
        case .good: return .blue
        case .hard: return .orange
        case .max: return .red
        }
    }
}

/// Easy, Good, Hard and Max side by side; tapping the picked one again takes it back.
struct EffortButtons: View {
    @Binding var effort: Int?

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Effort.allCases.reversed()) { e in
                let on = effort == e.rawValue
                Button {
                    effort = on ? nil : e.rawValue
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                } label: {
                    VStack(spacing: 2) {
                        Text(e.label).font(.subheadline.weight(.bold))
                        Text(e.detail).font(.caption2).lineLimit(1).minimumScaleFactor(0.6)
                    }
                    .padding(.horizontal, 4)
                    .frame(maxWidth: .infinity).frame(height: 50)
                    .background(on ? e.color.opacity(0.25) : Design.tileFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .foregroundStyle(on ? e.color : .primary)
                }
                .buttonStyle(PressableStyle(scale: 0.95))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

/// "How hard was that?" right after a set: four quick buttons.
struct EffortPicker: View {
    @Bindable var entry: SetEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("How hard was set \(entry.setIndex)?").font(.subheadline.weight(.semibold))
            EffortButtons(effort: $entry.effort)
        }
    }
}
