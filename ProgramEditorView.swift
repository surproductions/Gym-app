import SwiftData
import SwiftUI

/// Profile → Training → Edit program. Changes save on the phone right away.
struct ProgramEditorView: View {
    @State private var store = ProgramStore.shared
    @State private var confirmReset = false

    var body: some View {
        List {
            Section {
                ForEach($store.days) { $day in
                    NavigationLink {
                        DayEditorView(day: $day)
                    } label: {
                        HStack(spacing: 12) {
                            Circle().fill(day.color).frame(width: 12, height: 12)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(day.title).font(.headline)
                                Text(plural(day.exercises.count, "exercise")).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .onMove { store.days.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { offsets in
                    if store.days.count - offsets.count >= 1 { store.days.remove(atOffsets: offsets) }
                }

                Button {
                    let n = store.days.count + 1
                    store.days.append(WorkoutDay(id: "d-" + UUID().uuidString.prefix(6).lowercased(),
                                                 short: "Day \(n)", title: "Day \(n)", exercises: []))
                } label: {
                    Label("Add a day", systemImage: "plus")
                }
                .disabled(store.days.count >= 7)
            } header: {
                Text("Workout days")
            } footer: {
                Text("Days run in this order. Swipe to delete, or tap Edit to reorder. Your logged history is never deleted.")
            }

            Section {
                Button("Reset to the original 5-day program", role: .destructive) { confirmReset = true }
            }
        }
        .menuPage("Edit program")
        .toolbar { EditButton() }
        .confirmationDialog("Reset your program?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset program", role: .destructive) { store.resetToDefault() }
        } message: {
            Text("Your days and exercises go back to the original plan. Logged weights and workouts stay.")
        }
    }
}

struct DayEditorView: View {
    @Binding var day: WorkoutDay
    @State private var newName = ""
    /// The names when the screen opened: a name left blank goes back to these.
    @State private var savedTitle = ""
    @State private var savedShort = ""

    var body: some View {
        Form {
            Section("Name") {
                TextField("Full name, e.g. Push + Core", text: $day.title)
                TextField("Short name for the tab, e.g. Push", text: $day.short)
            }

            Section {
                ForEach($day.exercises) { $ex in
                    NavigationLink {
                        ExerciseEditorView(exercise: $ex)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ex.name)
                            Text("\(ex.scheme) · rest \(formatClock(ex.rest))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .onMove { day.exercises.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { day.exercises.remove(atOffsets: $0) }

                HStack {
                    TextField("Add an exercise", text: $newName)
                        .submitLabel(.done)
                        .onSubmit(add)
                    Button("Add", action: add)
                        .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: {
                Text("Exercises")
            } footer: {
                Text("Tap an exercise to change its sets, reps, rest time, weight jumps, and whether its weight is lifted, added to your body or help from a machine or band.")
            }
        }
        .menuPage(day.title.isEmpty ? "Day" : day.title)
        .onAppear {
            savedTitle = day.title
            savedShort = day.short
        }
        .onDisappear {
            // Never leave a day without a name.
            if day.title.trimmingCharacters(in: .whitespaces).isEmpty { day.title = savedTitle }
            if day.short.trimmingCharacters(in: .whitespaces).isEmpty {
                day.short = savedShort.isEmpty ? String(day.title.prefix(8)) : savedShort
            }
        }
        .toolbar { EditButton() }
    }

    private func add() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        // Reuse an existing exercise with that name so its history carries over.
        if let existing = Program.allExercises.first(where: { $0.name.lowercased() == name.lowercased() }) {
            // Already on this day: twice would share one tick and one set count.
            guard !day.exercises.contains(where: { $0.id == existing.id }) else { newName = ""; return }
            day.exercises.append(existing)
            ProgramStore.shared.extras.removeAll { $0.id == existing.id }
        } else {
            day.exercises.append(.custom(name: name))
        }
        newName = ""
    }
}

struct ExerciseEditorView: View {
    @Binding var exercise: Exercise
    /// The name and reps when the screen opened: blanks go back to these.
    @State private var savedName = ""
    @State private var savedReps = ""
    @Environment(\.modelContext) private var context
    @Query(sort: \Person.createdAt) private var people: [Person]
    @AppStorage("activePersonID") private var activePersonID = ""

    /// The exercise the way the person using the app does it (their pick on the Workout tab counts).
    private var mine: Exercise {
        exercise.done(by: (people.first { $0.id.uuidString == activePersonID } ?? people.first)?.id)
    }

    private var loadFooter: String {
        switch mine.load {
        case .weight: "The bar, dumbbells, cable or machine you lift. Hit every rep and the next workout goes up."
        case .added: "Your body is the weight, and this is extra: a dip belt, a vest, or a dumbbell held between your feet. Hit every rep and the next workout goes up. Leave it at 0 for just your body."
        case .assisted: "The help from a machine or band. Less help is harder, so hit every rep and the next workout goes down, to 0 and then on to added weight."
        }
    }

    private func pickLoad(_ kind: LoadKind, past: LoadKind) {
        LoadHistory.settle(context, exercise: exercise.id, person: nil, as: past)
        LoadKinds.shared.clear(exercise: exercise.id)
        exercise.load = kind
        ProgramStore.shared.setLoad(kind, exercise: exercise.id)
    }

    var body: some View {
        Form {
            Section("Exercise") {
                TextField("Name", text: $exercise.name)
            }
            Section {
                LoadKindMenu(exercise: mine, person: nil, onPick: pickLoad) {
                    HStack {
                        MenuLabel("The weight is", icon: "scalemass.fill", tint: .purple)
                        Spacer()
                        Group {
                            Text(mine.load.title)
                            Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(Color.secondary)
                    }
                    .contentShape(Rectangle())
                }
            } header: {
                Text("Weight")
            } footer: {
                Text(loadFooter)
            }
            Section {
                Stepper(value: $exercise.sets, in: 1...10) {
                    MenuLabel("Sets: \(exercise.sets)", icon: "square.stack.3d.up.fill", tint: .blue)
                }
                HStack {
                    MenuLabel("Reps", icon: "repeat", tint: .green)
                    Spacer()
                    TextField("e.g. 6–8, 10, 30 s, max", text: $exercise.reps)
                        .multilineTextAlignment(.trailing)
                }
            } header: {
                Text("Target")
            } footer: {
                Text("Write a range like 6–8 for \"go up\" suggestions. Add \" s\" for timed holds, like 30–60 s.")
            }
            Section {
                ForEach(Muscle.allCases) { m in
                    Toggle(m.rawValue, isOn: Binding(
                        get: { exercise.muscleGroups.contains(m) },
                        set: { on in
                            var list = exercise.muscleGroups
                            if on { if !list.contains(m) { list.append(m) } } else { list.removeAll { $0 == m } }
                            exercise.muscles = list.map(\.rawValue)
                        }))
                }
            } header: {
                Text("Muscles worked")
            } footer: {
                Text("Used for weekly sets per muscle on the Progress tab.")
            }
            Section("Rest and progression") {
                Stepper(value: $exercise.rest, in: 15...600, step: 15) {
                    MenuLabel("Rest: \(formatClock(exercise.rest))", icon: "timer", tint: .teal)
                }
                Picker(selection: $exercise.step) {
                    Text(Units.isKg ? "Small (1.25 kg)" : "2.5 lb").tag(2.5)
                    Text(Units.isKg ? "Normal (2.5 kg)" : "5 lb").tag(5.0)
                    Text(Units.isKg ? "Big (5 kg)" : "10 lb").tag(10.0)
                } label: {
                    MenuLabel(mine.isAssisted ? "Drop help by" : "Go up by", icon: "chart.line.uptrend.xyaxis", tint: .orange)
                }
            }
        }
        .menuPage(exercise.name.isEmpty ? "Exercise" : exercise.name)
        .onAppear {
            savedName = exercise.name
            savedReps = exercise.reps
        }
        .onDisappear {
            if exercise.name.trimmingCharacters(in: .whitespaces).isEmpty { exercise.name = savedName }
            if exercise.reps.trimmingCharacters(in: .whitespaces).isEmpty { exercise.reps = savedReps }
            ProgramStore.shared.matchOtherDays(exercise)
        }
    }
}
