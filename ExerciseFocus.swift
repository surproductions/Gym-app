import SwiftUI
import UIKit

/// Which exercise the full-screen mode is showing. The id stays the same while you move between exercises,
/// so the screen updates in place instead of closing and reopening.
struct FocusTarget: Identifiable, Equatable {
    let id = "focus"
    var slotID: String
}

/// Full-screen, one-exercise-at-a-time mode: change weight and reps, log sets, rest, and move to the next
/// exercise without leaving. Timed moves (planks, holds, carries) get a stopwatch that records the exact time.
struct ExerciseFocusView: View {
    let exercise: Exercise
    let tint: Color
    let current: Double?
    let todaySets: [SetEntry]
    let bestBefore: Double?
    /// Last session's sets for this exercise ("last time" under the numbers, and Same as last).
    var previous: [SetEntry] = []
    /// 1-based position in today's workout and how many exercises there are.
    let position: Int
    let total: Int
    let isDone: Bool
    let nextName: String?
    let onSetWeight: (Double?) -> Void
    let onLogSet: (Double, Int) -> Void
    let onDeleteSet: (SetEntry) -> Void
    /// Saves a set that was changed; its editor opens from the set's chip or its line under Today.
    var onSaveSet: (SetToEdit, SetChange) -> Void = { _, _ in }
    let onStartRest: () -> Void
    let onAddRest: () -> Void
    let onSkipRest: () -> Void
    let onNext: () -> Void
    /// The rest timer's button: goes to the exercise it names, which can be the one already open.
    var onStartNext: (() -> Void)? = nil
    /// The rest is leading into this exercise (it was opened before the rest ended).
    var restLeadsHere = false
    let onClose: () -> Void
    var onFinishWorkout: (() -> Void)? = nil
    /// Who's lifting (notes and warm-up ticks).
    var personID: UUID? = nil
    /// Changes what the weight means (assisted, added…), and says what the earlier weights were.
    var onSetLoad: ((LoadKind, LoadKind) -> Void)? = nil
    @State private var showPlates = false
    @State private var editing: SetToEdit?
    @State private var editingNote = false
    @State private var noteDraft = ""

    private var note: String? { personID.flatMap { ExerciseNotes.shared.note(person: $0, exercise: exercise.id) } }

    @AppStorage("restEnd") private var restEnd: Double = 0
    @AppStorage("restTotal") private var restTotal: Double = 90
    @AppStorage("restLabel") private var restLabel = ""
    @AppStorage("restKind") private var restKind = "set"

    @State private var weightText = ""
    @State private var reps = 8
    @State private var loggedPulse = 0
    /// The number being typed: weight, reps, or a hold's seconds.
    enum Field: Hashable { case weight, reps, seconds }
    @FocusState private var focus: Field?

    // Stopwatch (timed moves).
    @State private var startedAt: Date?
    @State private var banked: TimeInterval = 0
    @State private var hitTarget = false
    /// Timed moves: type in a time instead of using the stopwatch.
    @State private var timedManual = false
    @State private var manualSeconds = 30

    /// −/+ step in the display unit (5 lb, or 2.5 kg).
    private var weightStep: Double { Units.stepShown(forLbStep: exercise.step) }
    private var weightUnit: String {
        switch exercise.load {
        case .weight: Units.unit
        case .added: "\(Units.unit) added"
        case .assisted: "\(Units.unit) assist"
        }
    }
    private var setsDone: Int { todaySets.count }
    private var exerciseComplete: Bool { isDone || setsDone >= exercise.sets }
    /// The weight for this set, in pounds (typed in the display unit).
    private var weightValue: Double { Units.parse(weightText) ?? current ?? 0 }

    /// Target hold time: the top number in "30–60 s".
    private var timedTarget: Int {
        exercise.reps.split(whereSeparator: { !$0.isNumber }).compactMap { Typed.whole(String($0), digits: 4) }.max() ?? 30
    }

    var body: some View { wholeView.crowded() }

    @ViewBuilder private var wholeView: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { ctx in
            let restLeft = max(0, restEnd - ctx.date.timeIntervalSince1970)
            VStack(spacing: 0) {
                topBar
                ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 18) {
                        if restLeft > 0 {
                            restPanel(left: restLeft)
                                .transition(.asymmetric(insertion: .scale(scale: 0.95).combined(with: .opacity),
                                                        removal: .opacity))
                        } else if exerciseComplete {
                            completePanel
                                .transition(.opacity)
                        } else {
                            figure
                            noteRow
                            if exercise.isTimed {
                                stopwatch(now: ctx.date)
                            } else {
                                repsPanel
                            }
                        }
                        setList
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 30)
                    .animation(Design.spring, value: restLeft > 0)
                    .animation(Design.spring, value: exerciseComplete)
                }
                .scrollDismissesKeyboard(.interactively)
                // Keep the number being typed in full view above the keyboard.
                .onChange(of: focus) { _, field in
                    guard let field else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        withAnimation(Design.spring) { proxy.scrollTo(field, anchor: .center) }
                    }
                }
                }
            }
            // A bar above the keyboard: what you're typing, Next, and Done to put the keyboard away.
            .safeAreaInset(edge: .bottom) {
                if let focus { keyboardBar(focus) }
            }
        }
        .background {
            ZStack {
                Design.canvas
                RadialGradient(colors: [tint.opacity(0.28), .clear], center: .top, startRadius: 10, endRadius: 420)
            }
            .ignoresSafeArea()
        }
        .sheet(item: $editing) { e in
            EditSetSheet(set: e, tint: tint, onSave: { onSaveSet(e, $0) }, onDelete: {
                if let s = todaySets.first(where: { $0.id == e.id }) { onDeleteSet(s) }
            })
        }
        .sensoryFeedback(.success, trigger: loggedPulse)
        .onAppear(perform: resetInputs)
        .onChange(of: exercise.id) { _, _ in resetInputs() }
        // The weight set on the Workout tab (or by the last set) shows here unless you're typing.
        .onChange(of: current) { _, new in if focus != .weight { weightText = formatWeight(new) } }
        .onChange(of: focus) { old, _ in finishTyping(old) }
    }

    private func keyboardBar(_ field: Field) -> some View {
        let next: Field? = switch field {
        case .weight: exercise.isTimed ? (timedManual ? .seconds : nil) : .reps
        case .reps, .seconds: nil
        }
        let title: String = switch field {
        case .weight: "Weight (\(weightUnit))"
        case .reps: "Reps"
        case .seconds: "Seconds"
        }
        return HStack(spacing: 10) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            Spacer()
            if let next {
                Button("Next") { focus = next }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14).frame(height: 36)
                    .background(Design.tileFill, in: Capsule())
            }
            Button {
                focus = nil
            } label: {
                Label("Done", systemImage: "keyboard.chevron.compact.down")
                    .font(.subheadline.weight(.bold))
                    .padding(.horizontal, 14).frame(height: 36)
                    .background(tint.opacity(0.2), in: Capsule())
                    .foregroundStyle(tint)
            }
            .accessibilityLabel("Done, hide keyboard")
        }
        .buttonStyle(PressableStyle(scale: 0.95))
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
    }

    /// A typed number, kept in range when you finish typing it.
    private func finishTyping(_ field: Field?) {
        switch field {
        case .weight: if let lb = Units.parse(weightText) { onSetWeight(max(0, lb)) } else { weightText = formatWeight(current) }
        case .reps: reps = min(100, max(1, reps))
        case .seconds: manualSeconds = min(900, max(1, manualSeconds))
        case nil: break
        }
    }

    /// A whole-number field that edits `value` as you type.
    private func numberField(_ value: Binding<Int>, _ field: Field, size: CGFloat) -> some View {
        TextField("0", text: Binding(
            get: { value.wrappedValue > 0 ? "\(value.wrappedValue)" : "" },
            set: { text in value.wrappedValue = Typed.whole(text) ?? 0 }))
            .keyboardType(.numberPad)
            .multilineTextAlignment(.center)
            .font(.system(size: size, weight: .bold, design: .rounded).monospacedDigit())
            .focused($focus, equals: field)
            .accessibilityHint("Tap to type")
    }

    // MARK: Pieces

    private var topBar: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Button(action: onClose) {
                    Image(systemName: "chevron.down")
                        .font(.subheadline.weight(.bold))
                        .frame(width: 38, height: 38)
                        .background(Design.tileFill, in: Circle())
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("Close full screen")
                VStack(alignment: .leading, spacing: 1) {
                    Text("EXERCISE \(position) OF \(total)").font(.caption2.weight(.heavy)).foregroundStyle(.secondary)
                    Text(exercise.name).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 6)
                Text("\(min(setsDone, exercise.sets))/\(exercise.sets) sets")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(tint.opacity(0.16), in: Capsule())
                    .foregroundStyle(tint)
            }
            SegmentedProgress(segments: (0..<exercise.sets).map { $0 < setsDone ? 1 : 0 }, tint: tint, height: 6)
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    /// The animation, with the muscles it works in their own row underneath (never on top of the figure).
    private var figure: some View {
        VStack(spacing: 0) {
            ExerciseFigure(move: exercise.animation, muscles: exercise.muscleGroups)
                // Smaller on a small iPhone, so "Log set" shows without scrolling.
                .frame(height: Design.shortScreen ? 100 : 180)
                .frame(maxWidth: .infinity)
            if !exercise.muscleGroups.isEmpty {
                Divider().opacity(0.5)
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("WORKS").font(.caption2.weight(.heavy)).foregroundStyle(.secondary)
                    MuscleChips(muscles: exercise.muscleGroups)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
        .background(Design.tileFill.opacity(0.6), in: RoundedRectangle(cornerRadius: Design.cardCorner, style: .continuous))
    }

    // Weight and reps, then one big Log set button.
    private var repsPanel: some View {
        VStack(spacing: 14) {
            setChips
            if setsDone == 0, let pid = personID, weightValue > 0 {
                WarmupStrip(exercise: exercise, working: weightValue, person: pid, tint: tint)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card(padding: 12)
            }
            HStack(spacing: 12) {
                MetricStepperCard(label: "Weight (\(weightUnit))", minusLabel: "Less weight", plusLabel: "More weight",
                                  onMinus: { stepWeight(-weightStep) }, onPlus: { stepWeight(weightStep) }) {
                    TextField("0", text: $weightText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.center)
                        .font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())
                        .focused($focus, equals: .weight)
                }
                .id(Field.weight)
                MetricStepperCard(label: "Reps", minusLabel: "Fewer reps", plusLabel: "More reps",
                                  onMinus: { reps = max(1, reps - 1) }, onPlus: { reps = min(100, reps + 1) }) {
                    numberField($reps, .reps, size: 34)
                }
                .id(Field.reps)
            }
            HStack {
                Text(lastHint).frame(maxWidth: .infinity)
                Text("target \(exercise.reps)").frame(maxWidth: .infinity)
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
            quickRow
            toolsRow
            Button(action: logRepsSet) {
                CenteredLabel("Log set \(setsDone + 1)", systemImage: "checkmark.circle.fill")
            }
            .buttonStyle(PrimaryButtonStyle(tint: tint, height: 58))
        }
    }

    /// Today's sets as chips: done ones show what you lifted, the current one is outlined, the rest wait.
    private var setChips: some View {
        let count = max(exercise.sets, setsDone + 1)
        return HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { i in
                let done = i < todaySets.count
                let isNow = i == setsDone
                Button { if done { edit(todaySets[i]) } } label: { Text(done ? "\(number(todaySets[i]))×\(todaySets[i].reps)" : "Set \(i + 1)")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity).frame(height: 30)
                    .foregroundStyle(done ? Color.white : isNow ? tint : Color.secondary)
                    .background(done ? Color.green : isNow ? tint.opacity(0.15) : Design.tileFill,
                                in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(isNow ? tint : .clear, lineWidth: 1.5))
                }
                .buttonStyle(PressableStyle())
                .allowsHitTesting(done)
                .accessibilityLabel(done ? "Edit set \(todaySets[i].setIndex), \(setText(todaySets[i]))" : "Set \(i + 1), not done yet")
            }
        }
        .animation(Design.spring, value: setsDone)
    }

    private func setText(_ s: SetEntry) -> String {
        SetToEdit.text(weight: s.weight, load: s.load(in: exercise), reps: s.reps, timed: exercise.isTimed)
    }

    private func edit(_ s: SetEntry) {
        focus = nil
        editing = SetToEdit(s, in: exercise)
    }

    /// Last session's numbers for this set.
    private var lastHint: String {
        guard setsDone < previous.count else { return previous.isEmpty ? "no last time yet" : "last time: \(previous.count) sets" }
        let p = previous[setsDone]
        return "last \(number(p)) × \(p.reps)"
    }

    /// A set's weight, with a sign when it was a different kind (help or added) from what's showing now.
    private func number(_ s: SetEntry) -> String { loadNumber(s.weight, s.load(in: exercise), showing: exercise.load) }

    /// One-tap changes: repeat the last set (today's, or this set last time), or add a plate's worth.
    private var quickRow: some View {
        HStack(spacing: 8) {
            if let last = todaySets.last ?? (setsDone < previous.count ? previous[setsDone] : previous.last),
               last.load(in: exercise) == exercise.load {
                quickChip("Same as last") {
                    weightText = formatWeight(last.weight)
                    onSetWeight(last.weight)
                    reps = last.reps
                }
            }
            quickChip("+\(formatStep(weightStep))") { stepWeight(weightStep) }
            quickChip("+\(formatStep(weightStep * 2))") { stepWeight(weightStep * 2) }
        }
    }

    private func formatStep(_ v: Double) -> String { formatNumber(v) }

    private func quickChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity).frame(height: 36)
                .background(Design.tileFill, in: Capsule())
        }
        .buttonStyle(PressableStyle())
    }

    /// Plate calculator and the exercise note, as two small buttons.
    private var toolsRow: some View {
        HStack(spacing: 8) {
            if PlateMath.usesBarbell(exercise) {
                ActionChip(title: "Plates", systemImage: "circle.grid.2x1", tint: .secondary,
                           accessibility: "Plate calculator") { showPlates = true }
            }
            ActionChip(title: note == nil ? "Add note" : "Edit note", systemImage: "note.text", tint: .secondary) {
                noteDraft = note ?? ""
                editingNote = true
            }
            if let onSetLoad, LoadKindChip.shows(for: exercise) {
                LoadKindChip(exercise: exercise, person: personID, height: Design.actionHeight, onPick: onSetLoad)
            }
            Spacer(minLength: 0)
        }
        .sheet(isPresented: $showPlates) { PlateCalculatorSheet(totalLb: weightValue) }
        .alert("Note for \(exercise.name)", isPresented: $editingNote) {
            TextField("e.g. left shoulder tight, use the blue machine", text: $noteDraft)
            Button("Save") {
                if let pid = personID { ExerciseNotes.shared.set(noteDraft, person: pid, exercise: exercise.id) }
            }
            if note != nil {
                Button("Delete note", role: .destructive) {
                    if let pid = personID { ExerciseNotes.shared.set(nil, person: pid, exercise: exercise.id) }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Shows every time you do this exercise.")
        }
    }

    /// The exercise note, when there is one.
    @ViewBuilder
    private var noteRow: some View {
        if let note {
            Label(note, systemImage: "note.text")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(padding: 12)
        }
    }

    // A stopwatch for planks and other holds: Start, Pause, Complete records the exact time.
    /// Weight for this set ("lb added" on bodyweight holds like planks), filled in from the Workout tab.
    private var weightCard: some View {
        MetricStepperCard(label: "Weight (\(weightUnit))", minusLabel: "Less weight", plusLabel: "More weight",
                          onMinus: { stepWeight(-weightStep) }, onPlus: { stepWeight(weightStep) }) {
            TextField("0", text: $weightText)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.center)
                .font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit())
                .focused($focus, equals: .weight)
        }
        .id(Field.weight)
    }

    // Planks and other holds: a stopwatch that records the exact time, or type the time in.
    private func stopwatch(now: Date) -> some View {
        let elapsed = banked + (startedAt.map { now.timeIntervalSince($0) } ?? 0)
        let running = startedAt != nil
        let progress = min(1, elapsed / Double(max(1, timedTarget)))
        return VStack(spacing: 16) {
            Text("Set \(setsDone + 1) · target \(exercise.reps)")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            SegmentedPills(options: [PillOption(value: false, label: "Stopwatch"), PillOption(value: true, label: "Enter time")],
                           selection: $timedManual)
                .disabled(running)
            if timedManual {
                HStack(spacing: 12) {
                    weightCard
                    MetricStepperCard(label: "Seconds", minusLabel: "Shorter", plusLabel: "Longer",
                                      onMinus: { manualSeconds = max(1, manualSeconds - 5) },
                                      onPlus: { manualSeconds = min(900, manualSeconds + 5) }) {
                        numberField($manualSeconds, .seconds, size: 28)
                    }
                    .id(Field.seconds)
                }
                Button {
                    commitWeight()
                    manualSeconds = min(900, max(1, manualSeconds))
                    onLogSet(weightValue, manualSeconds)
                    loggedPulse += 1
                } label: {
                    CenteredLabel("Log set \(setsDone + 1)", systemImage: "checkmark.circle.fill")
                }
                .buttonStyle(PrimaryButtonStyle(tint: tint, height: 58))
            } else {
                ZStack {
                    TickRing(progress: progress, tint: elapsed >= Double(timedTarget) ? .green : tint)
                    VStack(spacing: 4) {
                        Text(stopwatchText(elapsed))
                            .font(.system(size: 54, weight: .bold, design: .rounded).monospacedDigit())
                            .contentTransition(.numericText())
                        Text(running ? "Holding…" : elapsed > 0 ? "Paused" : "Ready")
                            .font(.subheadline)
                            .foregroundStyle(elapsed >= Double(timedTarget) ? .green : .secondary)
                    }
                }
                .frame(maxWidth: 250)
                weightCard.frame(maxWidth: 230)
                HStack(spacing: 10) {
                    if running {
                        Button(action: pause) { CenteredLabel("Pause", systemImage: "pause.fill") }
                            .buttonStyle(SecondaryButtonStyle(height: 56))
                    } else {
                        Button(action: start) { CenteredLabel(elapsed > 0 ? "Resume" : "Start", systemImage: "play.fill") }
                            .buttonStyle(PrimaryButtonStyle(tint: tint, height: 56))
                    }
                    if elapsed > 0 {
                        Button { complete(elapsed) } label: { CenteredLabel("Complete", systemImage: "checkmark") }
                            .buttonStyle(PrimaryButtonStyle(tint: .green, height: 56))
                    }
                }
                if elapsed > 0 && !running {
                    Button("Reset", role: .destructive, action: resetStopwatch)
                        .font(.subheadline.weight(.semibold))
                }
            }
        }
        .onChange(of: elapsed >= Double(timedTarget)) { _, reached in
            if reached && running && !hitTarget {
                hitTarget = true
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
        }
    }

    private func restPanel(left: Double) -> some View {
        let secs = Int(left.rounded(.up))
        let fraction = restTotal > 0 ? left / restTotal : 0
        let nextIsNew = restKind == "next"
        return VStack(spacing: 18) {
            Text("REST").font(.caption.weight(.heavy)).foregroundStyle(.secondary)
            ZStack {
                TickRing(progress: fraction, tint: tint)
                VStack(spacing: 4) {
                    Text(formatClock(secs))
                        .font(.system(size: 58, weight: .bold, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText(countsDown: true))
                        .animation(.snappy, value: secs)
                    Text("Time remaining").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: 280)
            if let last = todaySets.last {
                EffortPicker(entry: last).card(padding: 14)
            }
            HStack(spacing: 12) {
                IconBadge(systemName: restKind == "done" ? "flag.checkered" : "arrow.right.circle.fill", tint: tint, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(nextIsNew ? "Up next" : restKind == "done" ? "Last exercise done" : "Next set")
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(nextIsNew ? restLabel : restKind == "done" ? "Finish when you're ready"
                         : "Set \(setsDone + 1) of \(exercise.sets) · \(exercise.name)")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .card()
            HStack(spacing: 10) {
                Button("+30s", action: onAddRest).buttonStyle(SecondaryButtonStyle(height: 54))
                Button(nextIsNew ? (restLeadsHere ? "Start now" : "Start next exercise") : "Skip rest") {
                    onSkipRest()
                    if nextIsNew { (onStartNext ?? onNext)() }
                }
                .buttonStyle(PrimaryButtonStyle(tint: tint, height: 54))
            }
        }
        .padding(.top, 8)
    }

    private var completePanel: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 72, weight: .bold))
                .foregroundStyle(.green)
                .symbolEffect(.bounce, value: exerciseComplete)
                .padding(.top, 20)
            Text("\(exercise.name) done").font(.title2.bold()).multilineTextAlignment(.center)
            Text("\(setsDone) sets logged").font(.subheadline).foregroundStyle(.secondary)
            if let nextName {
                // The name goes above the button so long names never get cut off.
                Text("Up next: \(nextName)")
                    .font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button(action: onNext) { CenteredLabel("Next exercise", systemImage: "arrow.right") }
                    .buttonStyle(PrimaryButtonStyle(tint: tint, height: 56))
            } else {
                Text("That's every exercise for today.").font(.subheadline).foregroundStyle(.secondary)
                Button { (onFinishWorkout ?? onClose)() } label: {
                    CenteredLabel("Complete workout", systemImage: "flag.checkered")
                }
                .buttonStyle(PrimaryButtonStyle(tint: .green, height: 58))
                Button("Back to the list", action: onClose)
                    .font(.subheadline.weight(.semibold))
            }
            Button {
                // One more set than planned.
                withAnimation { reps = todaySets.last?.reps ?? reps }
                onLogSet(weightValue, todaySets.last?.reps ?? reps)
            } label: {
                Text("Log an extra set").font(.subheadline.weight(.semibold))
            }
            .opacity(exercise.isTimed ? 0 : 1)
            .disabled(exercise.isTimed)
        }
    }

    private var setList: some View {
        Group {
            if !todaySets.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Today").font(.caption.weight(.heavy)).foregroundStyle(.secondary)
                    ForEach(todaySets) { s in
                        HStack(spacing: 12) {
                            // The set itself opens to be changed (or deleted).
                            Button { edit(s) } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(tint)
                                    Text("Set \(s.setIndex)").font(.subheadline.weight(.semibold))
                                    Spacer(minLength: 0)
                                    Text(exercise.isTimed
                                         ? "\(formatClock(s.reps))\(s.weight > 0 ? " · \(loadText(s.weight, s.load(in: exercise)))" : "")"
                                         : setText(s))
                                        .font(.subheadline.monospacedDigit())
                                    if isPR(s) { Image(systemName: "trophy.fill").foregroundStyle(.yellow).font(.caption) }
                                    Image(systemName: "pencil").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                                }
                                .frame(minHeight: 36)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(PressableStyle(scale: 0.98))
                            .accessibilityLabel("Edit set \(s.setIndex), \(setText(s))")
                            if !exercise.isTimed { EffortMenu(entry: s, tint: tint) }
                        }
                        .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                .card()
                .animation(Design.spring, value: todaySets.count)
            }
        }
    }

    // MARK: Actions

    private func resetInputs() {
        weightText = formatWeight(current ?? todaySets.last { $0.load(in: exercise) == exercise.load }?.weight)
        reps = todaySets.last?.reps ?? exercise.repTop ?? 8
        manualSeconds = todaySets.last?.reps ?? timedTarget
        resetStopwatch()
    }

    private func stepWeight(_ delta: Double) {
        let shown = max(0, ((Units.show(weightValue) + delta) * 100).rounded() / 100)
        let lb = Units.toLb(shown)
        weightText = formatWeight(lb)
        onSetWeight(lb)
    }

    private func commitWeight() {
        focus = nil
        if let lb = Units.parse(weightText) { onSetWeight(max(0, lb)) }
    }

    private func logRepsSet() {
        commitWeight()
        reps = min(100, max(1, reps))
        onLogSet(weightValue, reps)
        loggedPulse += 1
    }

    private func start() {
        startedAt = .now
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    private func pause() {
        if let s = startedAt { banked += Date.now.timeIntervalSince(s) }
        startedAt = nil
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func complete(_ elapsed: TimeInterval) {
        commitWeight()
        let secs = max(1, Int(elapsed.rounded()))
        resetStopwatch()
        // Always keep the weight: "lb added" on a plank counts too.
        onLogSet(weightValue, secs)
        loggedPulse += 1
    }

    private func resetStopwatch() {
        startedAt = nil
        banked = 0
        hitTarget = false
    }

    private func stopwatchText(_ t: TimeInterval) -> String {
        let total = Int(t)
        let tenths = Int((t - Double(total)) * 10)
        return String(format: "%d:%02d.%d", total / 60, total % 60, tenths)
    }

    private func isPR(_ s: SetEntry) -> Bool {
        guard let best = bestBefore else { return false }
        func score(_ x: SetEntry) -> Double { x.score(in: exercise) ?? -1 }
        let top = todaySets.max { score($0) < score($1) }
        return top?.id == s.id && score(s) > best
    }
}
