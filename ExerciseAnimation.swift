import SwiftUI

// Which movement the figure shows for an exercise, and the chips that say what it works. The figure itself, its
// equipment and every movement are in the Figure folder.

enum ExerciseMoves {
    /// The library's own movement, then one Claude described, then a general one for the main muscle.
    static func move(for ex: Exercise) -> FigMove {
        own(ex) ?? AIMoves.shared.move(named: ex.name) ?? general(ex.muscleGroups.first)
    }

    /// From a name alone (swaps, travel, calisthenics). Nil when nothing fits.
    static func move(named name: String) -> FigMove? {
        FigLibrary.id(named: name).flatMap(FigLibrary.move) ?? AIMoves.shared.move(named: name)
    }

    /// Whether the library has this exercise (not just a general movement for its muscles).
    static func hasOwnMove(_ ex: Exercise) -> Bool { FigLibrary.id(exercise: ex.id, name: ex.name) != nil }

    /// The library's movement, the way the exercise is set up: without weights, with a machine's help, with a belt.
    private static func own(_ ex: Exercise) -> FigMove? {
        guard let id = FigLibrary.id(exercise: ex.id, name: ex.name) else { return nil }
        let extra = ex.assisted == false && !ex.weighted
        return FigLibrary.move(FigLibrary.variant(id, weightless: !ex.weighted, helped: ex.assisted == true, loaded: extra))
    }

    private static func general(_ main: Muscle?) -> FigMove {
        switch main {
        case .chest?: library("bench press")
        case .back?: library("barbell row")
        case .shoulders?: library("dumbbell shoulder press")
        case .biceps?: library("dumbbell curl")
        case .triceps?: library("triceps pushdown")
        case .quads?, .glutes?: library("bodyweight squat")
        case .hamstrings?: library("romanian deadlift")
        case .calves?: library("calf raise")
        case .core?: library("plank")
        case .forearms?, nil: holdStill
        }
    }

    static func gait(run: Bool) -> FigMove { library(run ? "run" : "walk") }
    static var holdStill: FigMove { library("standing hold") }
    static func library(_ id: String) -> FigMove { FigLibrary.move(id) ?? FigMove(id: "standing", seconds: 4) { _ in FigPose() } }
}

extension Exercise {
    var animation: FigMove { ExerciseMoves.move(for: self) }
}

// MARK: - Muscles worked

/// The colors that mark muscles, on the figure and in the words beside it.
enum MuscleHighlight {
    /// Warm red for the main one; it reads on light and dark backgrounds.
    static let color = Color(red: 0.95, green: 0.30, blue: 0.28)
    /// The same red, paler, for the ones that help.
    static let support = Color(red: 0.95, green: 0.62, blue: 0.60)
}

/// "Chest · Triceps · Shoulders", the main muscle first in the highlight color.
func muscleLine(_ muscles: [Muscle]) -> Text {
    guard let first = muscles.first else { return Text("") }
    let others = muscles.dropFirst().map(\.rawValue)
    let tail: String = others.isEmpty ? "" : " · " + others.joined(separator: " · ")
    let head: Text = Text(first.rawValue).foregroundColor(MuscleHighlight.color).bold()
    return head + Text(tail).foregroundColor(.secondary)
}

/// Chips for the muscles an exercise works, colored like the figure: the main one first and brighter.
struct MuscleChips: View {
    let muscles: [Muscle]

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(Array(muscles.enumerated()), id: \.element) { i, m in
                HStack(spacing: 5) {
                    Circle()
                        .fill(i == 0 ? MuscleHighlight.color : MuscleHighlight.support)
                        .frame(width: 8, height: 8)
                    Text(m.rawValue)
                        .font(.caption.weight(i == 0 ? .bold : .medium))
                    if i == 0 {
                        Text("MAIN")
                            .font(.system(size: 9, weight: .heavy))
                            .foregroundStyle(MuscleHighlight.color)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background((i == 0 ? MuscleHighlight.color : MuscleHighlight.support).opacity(0.13), in: Capsule())
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Works " + muscles.map(\.rawValue).joined(separator: ", "))
    }
}
