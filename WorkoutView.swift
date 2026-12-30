import SwiftUI
import SwiftData
import UIKit

struct WorkoutView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Person.createdAt) private var people: [Person]
    @Query private var sessions: [Session]
    @Query(sort: \WeightEntry.date) private var entries: [WeightEntry]
    @Query(sort: \SetEntry.date) private var allSets: [SetEntry]
    @Query(sort: \BodyWeight.date) private var bodyWeights: [BodyWeight]
    @AppStorage("activePersonID") private var activePersonID = ""
    @AppStorage("selectedDayID") private var selectedDayID = "d1"
    @AppStorage("dayPickedOn") private var dayPickedOn = ""
    /// Set by Home's Start workout: the day to start as soon as this tab shows.
    @AppStorage(WorkoutStart.requestKey) private var startRequest = ""
    // rest timer (stored so it survives leaving the app)
    @AppStorage("restEnd") private var restEnd: Double = 0
    @AppStorage("restTotal") private var restTotal: Double = 90
    @AppStorage("restLabel") private var restLabel = ""
    /// "set" (another set of the same exercise), "next" (the last exercise was just finished) or "done" (nothing left).
    @AppStorage("restKind") private var restKind = "set"
    /// The exercise (slot) the rest leads into, when it leads into a new one.
    @AppStorage("restNextID") private var restNextID = ""
    /// What the next set should be ("Set 3 · 160 lb × 8"), for the rest timer's Up next.
    @AppStorage("restDetail") private var restDetail = ""
    /// What the "Rest's up" alert says, kept so +30s can reschedule it.
    @AppStorage("restAlert") private var restAlert = ""
    @AppStorage("autoRest") private var autoRest = true
    @AppStorage(TrainingSettings.autoProgressKey) private var autoProgress = true
    @AppStorage(TrainingSettings.autoProgressSessionsKey) private var autoProgressSessions = 1
    @AppStorage(TrainingSettings.travelKey) private var travelMode = false
    @AppStorage(TrainingSettings.travelGearKey) private var travelGearRaw = TravelGear.dumbbells.rawValue
    @AppStorage(TrainingSettings.shortOnTimeKey) private var shortOnTimeRaw = ""
    @AppStorage(TrainingSettings.splitModeKey) private var splitModeRaw = SplitMode.shift.rawValue
    @AppStorage("trainingDays") private var trainingDaysRaw = "2,3,4,5,6"
    @AppStorage(GymMusic.autoKey) private var musicAutoPlay = false
    @FocusState private var focusedField: String?
    @State private var confirmDiscard = false
    @State private var swapSlot: Exercise?
    @State private var prBanner: String?
    @State private var tipsFor: Exercise?
    @State private var showOptions = false
    @State private var showCoach = false
    @State private var showCalisthenics = false
    @State private var showRestSheet = false
    @State private var summary: WorkoutSummary?
    @AppStorage("restFullScreen") private var restFullScreen = true
    @AppStorage("exerciseFullScreen") private var exerciseFullScreen = true
    @State private var focus: FocusTarget?
    @State private var showAllDone = false
    /// A logged set that's being changed, and the list of all of them.
    @State private var editing: SetToEdit?
    @State private var showSets = false
    @AppStorage(WorkoutNudges.requestKey) private var nudgeRequest = ""
    /// Exercises opened or folded by hand. The rest follow one rule: only the exercise you're on is open, so the
    /// list stays short and the next one opens by itself when you tick one off.
    @State private var openedByHand: Set<String> = []
    /// Which way the day card slides in when the day changes.
    @State private var slideForward = true
    @State private var foldedByHand: Set<String> = []
    /// Whether the workout card's clock is in sight. When it isn't, the small floating timer takes over.
    @State private var clock = CardClock()

    /// Every exercise of today's workout is ticked off.
    private var allDoneNow: Bool {
        guard let s = activeSession, !slots.isEmpty else { return false }
        return slots.allSatisfy { s.completedIDs.contains($0.id) }
    }

    private var person: Person? {
        people.first { $0.id.uuidString == activePersonID } ?? people.first
    }

    private var activeSession: Session? {
        guard let p = person else { return nil }
        let personID = p.id
        return sessions.first { $0.endedAt == nil && $0.personID == personID }
    }

    private var day: WorkoutDay { activeSession.map(Program.day(of:)) ?? Program.day(selectedDayID) }

    var body: some View {
        NavigationStack {
            List {
                if people.count > 1 {
                    Section { PersonPicker() }
                }

                if let s = staleSession {
                    Section { staleCard(s) }
                }

                if staleSession == nil {
                    // One row that changes what it shows. As rows of their own, the cards coming and going above the
                    // exercises could throw the list back to the top when a workout starts from further down.
                    Section {
                        VStack(spacing: 24) {
                            if let s = activeSession {
                                progressCard(s)
                                    .padding(16)
                                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                            } else {
                                // The plan's days in order on a rail, then the chosen day as a card (swipe it for the next day).
                                dayRail.padding(.top, 6)
                                dayCard
                            }
                        }
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                if let note = missedNote {
                    Section {
                        Label(note, systemImage: "calendar.badge.exclamationmark")
                            .font(.subheadline)
                    }
                }

                if travelMode || shortMinutes != nil {
                    Section {
                        if travelMode {
                            Label("Travel mode: \((TravelGear(rawValue: travelGearRaw) ?? .dumbbells).label.lowercased()) versions of today's lifts",
                                  systemImage: "airplane")
                                .font(.subheadline)
                        }
                        if let m = shortMinutes {
                            HStack {
                                Label("Short on time: about \(m) min", systemImage: "hourglass")
                                    .font(.subheadline)
                                Spacer()
                                Button("Full workout") { setShortOnTime(nil) }
                                    .buttonStyle(ChipButtonStyle())
                            }
                        }
                    }
                }

                Section {
                    if slots.isEmpty { emptyDay }
                    ForEach(slots) { slot in
                        let ex = effective(slot)
                        let auto = autoTarget(for: ex)
                        ExerciseRow(
                            exercise: ex,
                            replacing: ex.id == slot.id ? nil : slot,
                            isDone: activeSession?.completedIDs.contains(slot.id) ?? false,
                            current: auto?.weight ?? latestEntry(for: ex)?.weight,
                            lastTime: lastTimeText(for: ex),
                            previous: previousSets(for: ex),
                            todaySets: todaySets(for: ex),
                            bestBefore: bestBeforeToday(for: ex),
                            suggestion: auto == nil ? suggestion(for: ex) : nil,
                            autoNote: auto?.note,
                            firstAdded: firstAddedWeight(for: ex),
                            onFirstAdded: { w in
                                changeLoad(ex, to: .added, past: .assisted)
                                setWeight(w, for: ex.with(load: .added))
                            },
                            onSetLoad: { changeLoad(ex, to: $0, past: $1) },
                            tint: day.color,
                            focus: $focusedField,
                            onToggle: { toggle(slot) },
                            onSetWeight: { setWeight($0, for: ex) },
                            onRest: { rest(after: slot, session: activeSession, finished: false, manual: true) },
                            onLogSet: { w, r in logSet(slot: slot, ex: ex, weight: w, reps: r) },
                            onDeleteSet: { deleteSet($0, slot: slot, ex: ex) },
                            onEditSet: { s in
                                focusedField = nil
                                editing = SetToEdit(s, in: ex)
                            },
                            onSwap: { swapSlot = slot },
                            onTips: { tipsFor = ex },
                            onStart: exerciseFullScreen ? { focus = FocusTarget(slotID: slot.id) } : nil,
                            personID: person?.id,
                            expanded: isOpen(slot),
                            onExpand: { setOpen(slot, $0) }
                        )
                    }
                } header: {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Exercises · \(day.title)")
                        Spacer(minLength: 8)
                        Button {
                            withAnimation(Design.spring) {
                                if allOpen {
                                    foldedByHand = Set(slots.map(\.id)); openedByHand = []
                                } else {
                                    openedByHand = Set(slots.map(\.id)); foldedByHand = []
                                }
                            }
                        } label: {
                            Text(allOpen ? "Fold all" : "Open all").easyToHit()
                        }
                        .font(.subheadline.weight(.semibold))
                        .textCase(nil)
                        .buttonStyle(.borderless)
                        .padding(-TextButton.reach)
                    }
                }

                if shortMinutes != nil && slots.count < day.exercises.count {
                    Section("Skipped today (short on time)") {
                        ForEach(day.exercises.dropFirst(slots.count)) { slot in
                            Text(effective(slot).name).foregroundStyle(.secondary)
                        }
                    }
                }

                if let s = activeSession {
                    Section {
                        Button {
                            finish(s)
                        } label: {
                            CenteredLabel("Finish workout", systemImage: "flag.checkered")
                        }
                        .buttonStyle(PrimaryButtonStyle(tint: day.color))
                        .disabled(!hasStarted(s))
                        .opacity(hasStarted(s) ? 1 : 0.45)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                    } footer: {
                        Text("Finishing saves today to your calendar: all done counts as a full day, anything less as partial.")
                    }
                    Section {
                        Button { showSets = true } label: {
                            Label("Edit today's sets", systemImage: "pencil").labelStyle(BadgeLabelStyle())
                        }
                        Button {
                            withAnimation(Design.spring) { markAllDone(s) }
                        } label: {
                            Label("Mark all exercises done", systemImage: "checkmark.circle").labelStyle(BadgeLabelStyle())
                        }
                        // The pop-up is attached to this button, so it opens right next to it.
                        Button("Discard this workout", role: .destructive) {
                            confirmDiscard = true
                        }
                        .confirmationDialog("Discard this workout?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                            Button("Discard", role: .destructive) {
                                if let s = activeSession { context.delete(s) }
                                stopRest()
                                LiveWorkout.end()
                            }
                            Button("Keep going", role: .cancel) {}
                        } message: {
                            Text("The timer and checkmarks are removed. Weights and sets you logged stay saved.")
                        }
                    }
                }
            }
            .cleanSections()
            .navigationTitle(person?.whose("workout") ?? "Workout")
            .themedBackground()
            .scrollDismissesKeyboard(.immediately)
            // The clock and Finish are in the workout card. Once that has scrolled away, a small box with the same
            // corners and margins floats in with them, so there's only ever one of each on screen.
            .overlay(alignment: .top) {
                // Set right here, not once the change has gone through: the card coming in has the say from its first
                // moment, the one going out no longer does. Nothing is drawn from it, so this redraws nothing.
                let _ = (clock.isLive = activeSession != nil)
                VStack(spacing: 0) {
                    Color.clear.frame(height: 0)
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { clock.listTop = $0 }
                        .onAppear { clock.isShowing = true }
                        .onDisappear { clock.isShowing = false }
                    // Not for a workout left open from an earlier day: its clock would read a day or more, and Finish
                    // there would save it that long. The Unfinished workout card (Finish & save / Resume) handles it.
                    if let s = activeSession, staleSession == nil {
                        FloatingTimer(clock: clock) {
                            LiveTimerBar(session: s, tint: day.color, done: doneCount(s), total: slots.count,
                                         now: currentSlot(in: s).map { effective($0).name },
                                         canFinish: hasStarted(s)) { finish(s) }
                        }
                        .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                .animation(Design.spring, value: activeSession == nil)
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 6) {
                    if focusedField != nil {
                        HStack {
                            Spacer()
                            Button {
                                focusedField = nil
                                hideKeyboard()
                            } label: {
                                Label("Done", systemImage: "keyboard.chevron.compact.down").font(.subheadline.bold())
                            }
                            .buttonStyle(ChipButtonStyle(filled: true))
                            .padding(.horizontal)
                        }
                    }
                    if let pr = prBanner { prBar(pr) }
                    if restEnd > 0 { restBar }
                }
            }
            .sheet(item: $swapSlot) { slot in
                SwapSheet(slot: slot, current: effective(slot),
                          taken: slots.filter { $0.id != slot.id }.map { effective($0).name }) { choice, permanent in
                    applySwap(slot: slot, to: choice, permanent: permanent)
                }
                .presentationDetents([.medium, .large])
            }
            .sheet(item: $tipsFor) { ex in
                FormTipsSheet(exercise: ex)
                    .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showOptions) {
                WorkoutOptionsSheet(session: activeSession)
            }
            .modifier(WorkoutMoments(showRest: $showRestSheet, summary: $summary, tint: day.color, dayID: selectedDayID,
                                     onAddRest: { addRest(30) }, onSkipRest: { stopRest() }, onNewDay: pickNextDay,
                                     editing: $editing, showSets: $showSets, review: { todaysSets },
                                     onSaveSet: saveSet, onDeleteSet: deleteEdited))
            .fullScreenCover(item: $focus) { t in focusScreen(t) }
            .sheet(isPresented: $showAllDone) { allDoneSheet }
            #if DEBUG
            // Lets the UI tests press Finish / Complete exactly the way the buttons do.
            .onReceive(NotificationCenter.default.publisher(for: .testFinishWorkout)) { note in
                guard let s = activeSession else { return }
                if (note.object as? String) == "complete" { completeAfterSheet() } else { finish(s) }
            }
            #endif
            .onChange(of: allDoneNow) { _, done in
                // The full-screen mode shows its own "Complete workout" button.
                if done && focus == nil && summary == nil { showAllDone = true }
            }
            .sheet(isPresented: $showCoach) {
                CoachView()
            }
            // One tidy menu for the extras (coach, calisthenics, options), beside the profile picture.
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Menu {
                        Button { showCoach = true } label: {
                            Label("Ask the coach", systemImage: "bubble.left.and.text.bubble.right")
                        }
                        Button { showCalisthenics = true } label: {
                            Label("Calisthenics", systemImage: "figure.gymnastics")
                        }
                        Button { showOptions = true } label: {
                            Label("Workout options", systemImage: "slider.horizontal.3")
                        }
                    } label: {
                        toolbarIcon("ellipsis")
                    }
                    .accessibilityLabel("More")
                    ProfileButton()
                }
            }
            .navigationDestination(isPresented: $showCalisthenics) { CalisthenicsView() }
            .task(id: restEnd) { await watchRest() }
            .task(id: liveSignature) { syncLive() }
            .onChange(of: shortOnTimeRaw) { _, _ in activeSession?.matchExercises() }
            .task(id: prBanner) {
                guard prBanner != nil else { return }
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                if !Task.isCancelled { withAnimation { prBanner = nil } }
            }
            .onAppear {
                pickNextDay()
                handleStartRequest()
            }
            .onChange(of: activePersonID) { _, _ in
                pickNextDay()
                // Someone else's workout starts folded the usual way, not how the last person left it.
                openedByHand = []; foldedByHand = []
            }
            // A different day starts with only its first exercise open.
            .onChange(of: day.id) { _, _ in openedByHand = []; foldedByHand = [] }
            .onChange(of: startRequest) { _, _ in handleStartRequest() }
            .onChange(of: nudgeRequest) { _, _ in handleNudgeRequest() }
            .onAppear { handleNudgeRequest() }
        }
    }

    // MARK: Pieces

    /// A day just added in Edit program has nothing on it yet.
    private var emptyDay: some View {
        Label("No exercises on this day yet. Add some in Profile → Training → Edit program.", systemImage: "plus.circle")
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }

    /// Toolbar symbols fitted to the same box so they match in size.
    private func toolbarIcon(_ name: String) -> some View {
        SymbolBox(name: name, size: 21, weight: .medium)
    }

    /// The plan's days in order, joined by a line: done this week in green with a tick, the next one in the
    /// rotation ringed in its colour, the one you're looking at filled in. Tap one to look at it.
    private var dayRail: some View {
        let days = Program.days
        let done = doneThisWeek
        let next = nextDayID
        return HStack(alignment: .top, spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.element.id) { index, d in
                if index > 0 {
                    Capsule()
                        .fill(done.contains(days[index - 1].id) && done.contains(d.id)
                              ? Color.green.opacity(0.75) : Color.secondary.opacity(0.22))
                        .frame(height: 3)
                        .frame(minWidth: 4, maxWidth: .infinity)
                        .padding(.top, 18.5)
                }
                railNode(index, d, done: done.contains(d.id), isNext: d.id == next,
                         width: days.count >= 7 ? 44 : 50)
            }
        }
        .padding(.horizontal, 2)
        .sensoryFeedback(.selection, trigger: selectedDayID)
        .animation(Design.spring, value: selectedDayID)
    }

    /// `width` is narrower for a 7-day plan, so all seven fit across the narrowest iPhone.
    private func railNode(_ index: Int, _ d: WorkoutDay, done: Bool, isNext: Bool, width: CGFloat = 50) -> some View {
        let selected = d.id == day.id
        return Button {
            pickDay(d)
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    Circle().fill(selected ? d.color : done ? Color.green : Design.tileFill)
                    if isNext && !selected { Circle().strokeBorder(d.color, lineWidth: 2) }
                    if done && !selected {
                        Image(systemName: "checkmark").font(.system(size: 14, weight: .heavy)).foregroundStyle(.white)
                    } else {
                        Text("\(index + 1)")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundStyle(selected ? Color.white : isNext ? d.color : Color.secondary)
                    }
                }
                .frame(width: 40, height: 40)
                .overlay(alignment: .topTrailing) {
                    if done && selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 14, weight: .bold))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, .green)
                            .offset(x: 3, y: -3)
                    }
                }
                .shadow(color: selected ? d.color.opacity(0.45) : .clear, radius: 8, y: 3)
                .scaleEffect(selected ? 1.06 : 1)
                Text(d.short)
                    .font(.caption.weight(selected ? .bold : .medium))
                    .foregroundStyle(selected ? Color.primary : Color.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(width: width)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("Day \(index + 1), \(d.title)\(done ? ", done this week" : "")\(isNext ? ", up next" : "")")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func pickDay(_ d: WorkoutDay) {
        guard d.id != day.id else { return }
        withAnimation(Design.spring) {
            slideForward = Program.index(of: d.id) > Program.index(of: day.id)
            selectedDayID = d.id
            dayPickedOn = TrainingSettings.todayKey
        }
    }

    /// The next day in the rotation (the one Home calls Up next).
    private var nextDayID: String? {
        guard let p = person else { return nil }
        return Planner.nextDay(finished: Planner.finishedSorted(sessions, personID: p.id)).id
    }

    /// Days finished this week, for the ticks on the rail.
    private var doneThisWeek: Set<String> {
        guard let p = person, let week = Calendar.current.dateInterval(of: .weekOfYear, for: .now) else { return [] }
        return Set(sessions.filter { $0.personID == p.id && $0.endedAt != nil && week.contains($0.startedAt) }.map(\.dayID))
    }

    /// The chosen day as a card in its colour: what it works, how long it takes, when you last did it, and Start,
    /// with music, short on time and travel beside it. Swipe it sideways for the day before or after.
    private var dayCard: some View {
        let list = slots.map(effective)
        let totalSets = list.reduce(0) { $0 + $1.sets }
        let done = finishedToday
        let tint = day.color
        let isNext = day.id == nextDayID
        let muscles = topMuscles(list)
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("Day \(Program.index(of: day.id) + 1) of \(Program.days.count)")
                    .font(.footnote.weight(.bold))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(.white.opacity(0.2), in: Capsule())
                if isNext && done == nil {
                    Text("Up next").font(.footnote.weight(.bold)).opacity(0.9)
                }
                Spacer()
                Text("~\(ShortOnTime.estimateMinutes(list)) min").font(.footnote.weight(.semibold)).opacity(0.9)
            }
            Text(day.title)
                .font(.system(size: 30, weight: .heavy, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                // The workout card takes this one's place. Started from further down, it's out of sight from the start.
                .tells(clock, live: false)
                .padding(.top, 12)
            if !muscles.isEmpty {
                Text(muscles).font(.subheadline.weight(.medium)).opacity(0.92).padding(.top, 2)
            }
            Text(([plural(list.count, "exercise"), plural(totalSets, "set")] + [lastDoneText(day.id)].compactMap { $0 })
                .joined(separator: " · "))
                .font(.footnote)
                .opacity(0.95)
                .padding(.top, 6)
            if let done {
                Label("Done today · \(formatDuration(done.duration))", systemImage: "checkmark.seal.fill")
                    .font(.subheadline.weight(.semibold))
                    .padding(.top, 8)
            }
            HStack(spacing: 8) {
                Button {
                    guard let p = person else { return }
                    withAnimation(Design.spring) { _ = startSession(for: p) }
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "play.fill")
                        Text(done == nil ? "Start workout" : "Start again").lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .padding(.horizontal, 8)
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .foregroundStyle(tint)
                    .background(.white, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                }
                .buttonStyle(PressableStyle())
                cardTools(tint: tint, onColor: true)
            }
            .padding(.top, 16)
        }
        .foregroundStyle(.white)
        .padding(18)
        .background {
            ZStack {
                shape.fill(tint)
                shape.fill(LinearGradient(colors: [.white.opacity(0.1), .black.opacity(0.3)],
                                          startPoint: .topLeading, endPoint: .bottomTrailing))
            }
        }
        // No shadow: the list cuts it off at the sides of the row.
        .contentShape(shape)
        .simultaneousGesture(daySwipe)
        .id(day.id)
        .transition(.asymmetric(insertion: .move(edge: slideForward ? .trailing : .leading).combined(with: .opacity),
                                removal: .opacity))
        .accessibilityAction(named: "Next day") { stepDay(1) }
        .accessibilityAction(named: "Previous day") { stepDay(-1) }
    }

    /// Sideways swipes on the day card move to the day after (left) or before (right).
    private var daySwipe: some Gesture {
        DragGesture(minimumDistance: 24)
            .onEnded { g in
                let dx = g.translation.width, dy = g.translation.height
                guard abs(dx) > 60, abs(dx) > abs(dy) * 1.6 else { return }
                stepDay(dx < 0 ? 1 : -1)
            }
    }

    private func stepDay(_ by: Int) {
        let days = Program.days
        let i = Program.index(of: day.id)
        let j = min(days.count - 1, max(0, i + by))
        guard j != i else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        pickDay(days[j])
    }

    /// Music, short on time and travel as three small square buttons: white on the day card, tinted in the
    /// workout card.
    @ViewBuilder
    private func cardTools(tint: Color, onColor: Bool) -> some View {
        toolButton("music.note", active: false, tint: tint, onColor: onColor, label: "Open gym music") {
            GymMusic.play()
        }
        Menu {
            ForEach(ShortOnTime.choices, id: \.self) { m in
                Button("\(m) minutes") { setShortOnTime(m) }
            }
            if shortMinutes != nil { Button("Full workout") { setShortOnTime(nil) } }
        } label: {
            toolFace("hourglass", active: shortMinutes != nil, tint: tint, onColor: onColor)
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(shortMinutes.map { "Short on time: \($0) minutes" } ?? "Short on time")
        toolButton("airplane", active: travelMode, tint: tint, onColor: onColor,
                   label: travelMode ? "Turn travel mode off" : "Turn travel mode on") {
            withAnimation(Design.spring) { travelMode.toggle() }
        }
        .sensoryFeedback(.selection, trigger: travelMode)
    }

    private func toolButton(_ symbol: String, active: Bool, tint: Color, onColor: Bool, label: String,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) { toolFace(symbol, active: active, tint: tint, onColor: onColor) }
            .buttonStyle(PressableStyle())
            .accessibilityLabel(label)
    }

    private func toolFace(_ symbol: String, active: Bool, tint: Color, onColor: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        return Image(systemName: symbol)
            .font(.system(size: 17, weight: .semibold))
            .frame(width: 46, height: onColor ? 50 : 40)
            .foregroundStyle(onColor ? (active ? tint : .white) : (active ? .white : tint))
            .background(onColor ? (active ? Color.white : Color.white.opacity(0.2)) : (active ? tint : tint.opacity(0.13)),
                        in: shape)
    }

    /// The day's main muscles, most-worked first ("Back · Biceps · Core").
    private func topMuscles(_ list: [Exercise]) -> String {
        var counts: [Muscle: Int] = [:]
        var order: [Muscle] = []
        for ex in list {
            for m in ex.muscleGroups.prefix(2) {
                if counts[m] == nil { order.append(m) }
                counts[m, default: 0] += 1
            }
        }
        return order.sorted { (counts[$0] ?? 0) > (counts[$1] ?? 0) }.prefix(3).map(\.rawValue).joined(separator: " · ")
    }

    /// "last done Monday" (or a date past a week).
    private func lastDoneText(_ dayID: String) -> String? {
        guard let p = person,
              let last = sessions.filter({ $0.personID == p.id && $0.dayID == dayID && $0.endedAt != nil })
                .max(by: { $0.startedAt < $1.startedAt }) else { return nil }
        let cal = Calendar.current
        if cal.isDateInToday(last.startedAt) { return "done today" }
        if cal.isDateInYesterday(last.startedAt) { return "last done yesterday" }
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: last.startedAt), to: cal.startOfDay(for: .now)).day ?? 0
        return "last done " + (days < 7 ? last.startedAt.formatted(.dateTime.weekday(.wide))
                                        : last.startedAt.formatted(.dateTime.month(.abbreviated).day()))
    }

    /// During the workout: the running clock with Finish beside it, progress per exercise and today's numbers, all in
    /// one card (it takes the place of the day card and its Start button).
    private func progressCard(_ s: Session) -> some View {
        let done = doneCount(s)
        let segments = slots.map { slot -> Double in
            if s.completedIDs.contains(slot.id) { return 1 }
            let ex = effective(slot)
            return min(1, Double(todaySets(for: ex).count) / Double(max(1, ex.sets)))
        }
        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 10) {
                    Text(day.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(day.color)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    if let bpm = LiveHeart.shared.current {
                        Label("\(bpm)", systemImage: "heart.fill")
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .foregroundStyle(.red)
                            .symbolEffect(.pulse)
                    }
                    PulseBadge(tint: day.color)
                }
                HStack(alignment: .center, spacing: 12) {
                    Text(s.startedAt, style: .timer)
                        .font(.system(size: 48, weight: .bold, design: .rounded).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityLabel("Workout time")
                    FinishPill(done: done, total: slots.count, height: 44, canFinish: hasStarted(s)) { finish(s) }
                }
                .tells(clock, live: true)
            }
            VStack(alignment: .leading, spacing: 8) {
                SegmentedProgress(segments: segments, tint: day.color)
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("\(done) of \(slots.count) exercises")
                        .font(.footnote.weight(.semibold).monospacedDigit())
                        .contentTransition(.numericText(value: Double(done)))
                        .animation(.snappy, value: done)
                    Spacer(minLength: 0)
                    if let next = currentSlot(in: s) {
                        Text("Now: \(effective(next).name)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            TimelineView(.periodic(from: .now, by: 30)) { ctx in
                statsRow(s, now: ctx.date)
            }
            HStack(spacing: 8) {
                Text("Tools").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                cardTools(tint: day.color, onColor: false)
            }
        }
        .padding(.vertical, 6)
    }

    private func doneCount(_ s: Session) -> Int { slots.filter { s.completedIDs.contains($0.id) }.count }

    /// Something was ticked off or logged, so there's a workout to finish. (Three of four sets of the first exercise is one
    /// too: with nothing ticked off yet it could only be thrown away.)
    private func hasStarted(_ s: Session) -> Bool {
        !s.completedIDs.isEmpty || slots.contains { !todaySets(for: effective($0)).isEmpty }
    }

    private func markAllDone(_ s: Session) {
        // What was done before it was taken off today's list stays done.
        let listed = slots.map(\.id)
        s.completedIDs = s.completedIDs.filter { !listed.contains($0) } + listed
    }

    /// Today's numbers, three across. The minutes are the clock above them.
    private func statsRow(_ s: Session, now: Date) -> some View {
        let minutes = max(0, Int(now.timeIntervalSince(s.startedAt) / 60))
        let exercises = slots.map(effective)
        let setCount = exercises.reduce(0) { $0 + todaySets(for: $1).count }
        let volume = exercises.reduce(0.0) { total, ex in
            total + todaySets(for: ex).reduce(0.0) { $0 + $1.volume(in: ex) }
        }
        let kcal = s.activeCalories ?? estimatedCalories(minutes: minutes, personID: s.personID)
        return HStack(spacing: 10) {
            MiniStat(title: "Sets", value: "\(setCount)", systemImage: "checklist", tint: day.color, numeric: Double(setCount))
            MiniStat(title: "Volume", value: "\(compactNumber(Units.show(volume))) \(Units.unit)", systemImage: "scalemass.fill",
                     tint: day.color, numeric: volume)
            MiniStat(title: "Calories", value: "≈ \(Int(kcal))", systemImage: "flame.fill", tint: .orange, numeric: kcal)
        }
    }

    /// Rough strength-training burn (about 5 METs), same as what's saved to Apple Health.
    private func estimatedCalories(minutes: Int, personID: UUID) -> Double {
        let kg = (bodyWeights.last { $0.personID == personID }?.weight ?? 150) * 0.4536
        return (5.0 * kg * Double(minutes) / 60).rounded()
    }

    /// A workout left open from an earlier day: finish it with sensible times, or pick it back up now.
    private func staleCard(_ s: Session) -> some View {
        let d = Program.day(of: s)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                SymbolBox(name: "clock.arrow.circlepath", size: 18)
                    .foregroundStyle(.orange)
                    .frame(width: 38, height: 38)
                    .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Unfinished workout").font(.headline)
                    Text("\(d.title) from \(s.startedAt.formatted(.dateTime.weekday(.wide))) · \(min(s.completedIDs.count, s.totalCount)) of \(s.totalCount) done")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 10) {
                Button {
                    finishStale(s)
                } label: {
                    CenteredLabel("Finish & save", systemImage: "flag.checkered")
                }
                .buttonStyle(PrimaryButtonStyle(tint: .orange, height: 44))
                Button {
                    withAnimation(Design.spring) { s.startedAt = .now }
                    s.matchExercises()
                } label: {
                    CenteredLabel("Resume now", systemImage: "play.fill")
                }
                .buttonStyle(PrimaryButtonStyle(tint: d.color, height: 44))
            }
        }
        .padding(.vertical, 4)
    }

    private func prBar(_ text: String) -> some View {
        HStack(spacing: 10) {
            Text("🏆").font(.title2)
            VStack(alignment: .leading, spacing: 2) {
                Text("New personal record!").font(.headline)
                Text(text).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(12)
        .background(Color.yellow.opacity(0.25), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private var restBar: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let remaining = Int((restEnd - ctx.date.timeIntervalSince1970).rounded(.up))
            let left: CGFloat = remaining > 0 ? CGFloat(min(1, Double(remaining) / max(1, restTotal))) : 1
            HStack(spacing: 12) {
                ZStack {
                    Circle().stroke((remaining > 0 ? day.color : Color.green).opacity(0.2), lineWidth: 4)
                    Circle()
                        .trim(from: 0, to: left)
                        .stroke(remaining > 0 ? day.color : Color.green, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 1), value: remaining)
                    Image(systemName: remaining > 0 ? "timer" : "checkmark")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(remaining > 0 ? day.color : Color.green)
                }
                .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    if remaining > 0 {
                        Text(formatClock(remaining))
                            .font(.title2.bold().monospacedDigit())
                            .contentTransition(.numericText(countsDown: true))
                            .animation(.snappy, value: remaining)
                    } else {
                        Text(restUpTitle).font(.headline)
                    }
                    Text(restSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if remaining > 0 {
                    Button("+30s") { addRest(30) }
                        .buttonStyle(ChipButtonStyle())
                    Button("Skip") { stopRest() }
                        .buttonStyle(ChipButtonStyle())
                } else {
                    Button("OK") { stopRest() }
                        .buttonStyle(ChipButtonStyle(filled: true, tint: .green))
                }
            }
            .padding(12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .onTapGesture { showRestSheet = true }   // opens the full-screen timer
            .padding(.horizontal)
            .padding(.bottom, 6)
        }
    }

    private var restUpTitle: String {
        switch restKind {
        case "next": return "Rest's up. Next exercise!"
        case "done": return "Rest's up. Time to finish!"
        default: return "Rest's up. Next set!"
        }
    }

    private var restSubtitle: String {
        restKind == "next" ? "Up next: \(restLabel)" : restLabel
    }

    // MARK: Rest timer

    /// After a set: rest before another set of the same exercise or, once that exercise is finished, before
    /// the next one, so the timer and its "Rest's up" alert name what actually comes next.
    private func rest(after slot: Exercise, session: Session?, finished: Bool, manual: Bool, justLogged: SetEntry? = nil) {
        let ex = effective(slot)
        let complete = finished || (session?.completedIDs.contains(slot.id) ?? false)
        guard complete else {
            // The set just logged isn't in the query yet (it catches up after this runs), so count it in here, or
            // the rest would announce the set you just did.
            let done = todaySets(for: ex)
            let pending = justLogged.map { j in !done.contains { $0 === j } } ?? false
            let detail = nextSetText(ex, after: done.count + (pending ? 1 : 0), weight: justLogged?.weight,
                                     reps: justLogged?.reps ?? done.last?.reps)
            beginRest(seconds: ex.rest, label: ex.name, kind: "set", alert: "Next set: \(ex.name) · \(detail)", detail: detail)
            return
        }
        if let s = session, let next = nextOpenSlot(after: slot.id, in: s) {
            let nx = effective(next)
            restNextID = next.id
            beginRest(seconds: ex.rest, label: nx.name, kind: "next",
                      alert: "Next exercise: \(nx.name) · \(nx.scheme)\(weightNote(nx))",
                      detail: "\(nx.scheme)\(weightNote(nx))")
        } else if manual {
            beginRest(seconds: ex.rest, label: "All exercises done", kind: "done",
                      alert: "That was your last exercise. Finish your workout in Gym Log.")
        }
    }

    /// "Set 3 · 160 lb × 8": the set after this many, at the last one's numbers (or today's plan).
    private func nextSetText(_ ex: Exercise, after done: Int, weight: Double?, reps: Int?) -> String {
        let reps = reps ?? ex.repTop
        let text = "Set \(done + 1)"
        if let w = weight ?? autoTarget(for: ex)?.weight ?? latestEntry(for: ex)?.weight, w > 0 {
            return text + " · \(loadText(w, ex.load))" + (reps.map { " × \($0)\(ex.isTimed ? " s" : "")" } ?? "")
        }
        return reps.map { text + " · \($0)\(ex.isTimed ? " s" : " reps")" } ?? text
    }

    private func beginRest(seconds: Int, label: String, kind: String, alert: String, detail: String = "") {
        let end = Date.now.addingTimeInterval(Double(seconds))
        restTotal = Double(seconds)
        restLabel = label
        restDetail = detail
        restKind = kind
        restAlert = alert
        restEnd = end.timeIntervalSince1970
        syncLive()
        Task {
            // Skipped, extended or over by the time iOS has answered: the alert is for the rest as it is now.
            if await Reminders.requestPermission(), restEnd > Date.now.timeIntervalSince1970 {
                RestNotifier.schedule(at: Date(timeIntervalSince1970: restEnd), body: restAlert)
            }
        }
    }

    private func addRest(_ seconds: Double) {
        restEnd += seconds
        restTotal += seconds
        syncLive()
        RestNotifier.schedule(at: Date(timeIntervalSince1970: restEnd),
                              body: restAlert.isEmpty ? "Next set: \(restLabel)" : restAlert)
    }

    private func stopRest() {
        restEnd = 0
        RestNotifier.cancel()
        syncLive()
    }

    /// " at 95 lb" for the next exercise's working weight, when it has one.
    private func weightNote(_ ex: Exercise) -> String {
        guard let w = autoTarget(for: ex)?.weight ?? latestEntry(for: ex)?.weight, w > 0 else { return "" }
        return " at \(loadText(w, ex.load))"
    }

    /// The next unfinished exercise after this one in the workout's order (wrapping around), if any.
    private func nextOpenSlot(after id: String, in s: Session) -> Exercise? {
        let list = slots
        let open: (Exercise) -> Bool = { !s.completedIDs.contains($0.id) && $0.id != id }
        guard let i = list.firstIndex(where: { $0.id == id }) else { return list.first(where: open) }
        return (list[(i + 1)...] + list[..<i]).first(where: open)
    }

    /// The exercise being worked on: where the latest set went if it's still open, otherwise the next open one.
    private func currentSlot(in s: Session) -> Exercise? {
        var latest: (slot: Exercise, date: Date)?
        for slot in slots {
            if let d = todaySets(for: effective(slot)).map(\.date).max(), d > (latest?.date ?? .distantPast) {
                latest = (slot, d)
            }
        }
        if let latest {
            if !s.completedIDs.contains(latest.slot.id) { return latest.slot }
            return nextOpenSlot(after: latest.slot.id, in: s)
        }
        if let last = s.completedIDs.last, slots.contains(where: { $0.id == last }) {
            return nextOpenSlot(after: last, in: s)
        }
        return slots.first { !s.completedIDs.contains($0.id) }
    }

    /// Buzzes when the rest ends while the app is open, then tidies the bar away.
    @MainActor
    private func watchRest() async {
        guard restEnd > 0 else { return }
        let end = restEnd
        let wait = end - Date.now.timeIntervalSince1970
        if wait > 0 {
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            guard !Task.isCancelled else { return }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
        try? await Task.sleep(nanoseconds: 15_000_000_000)
        if !Task.isCancelled && restEnd == end { restEnd = 0 }
    }

    // MARK: Swaps

    /// The exercise actually being done in this slot: a swap for this workout, the travel version, or the original,
    /// with sets trimmed when short on time.
    private func effective(_ slot: Exercise) -> Exercise { plan.exercise(for: slot) }

    private var shortMinutes: Int? {
        _ = shortOnTimeRaw
        return ShortOnTime.minutes(during: activeSession)
    }

    private func setShortOnTime(_ minutes: Int?) {
        ShortOnTime.setToday(minutes)
        withAnimation(Design.spring) {
            shortOnTimeRaw = UserDefaults.standard.string(forKey: TrainingSettings.shortOnTimeKey) ?? ""
        }
    }

    /// Today's exercises as they're done today. It reads the options itself; naming them here redraws on a change.
    private var plan: TodayPlan {
        _ = (travelMode, travelGearRaw, shortOnTimeRaw, DayClock.shared.day)
        return TodayPlan(day: day, session: activeSession, person: person?.id)
    }

    private var slots: [Exercise] { plan.slots }

    /// A heads-up when gym days were missed since the last workout.
    private var missedNote: String? {
        guard let p = person, activeSession == nil else { return nil }
        let finished = Planner.finishedSorted(sessions, personID: p.id)
        if finished.contains(where: { Calendar.current.isDateInToday($0.startedAt) }) { return nil }
        let days = Set(trainingDaysRaw.split(separator: ",").compactMap { Int($0) })
        let missed = MissedDays.since(finished: finished, trainingDays: days)
        guard !missed.isEmpty else { return nil }
        let names = missed.suffix(3).map { $0.formatted(.dateTime.weekday(.abbreviated)) }.joined(separator: ", ")
        let count = missed.count == 1 ? "a gym day" : "\(missed.count) gym days"
        if SplitMode(rawValue: splitModeRaw) == .weekdays {
            return "You missed \(count) (\(names)). Sticking to weekdays, so today is \(day.short)."
        }
        return "You missed \(count) (\(names)). Nothing's skipped: your split moved forward, so today is \(day.short)."
    }

    /// The finished workout for the shown day today, if any.
    private var finishedToday: Session? {
        guard let p = person else { return nil }
        // Looked up once: finding the day goes through the workouts itself, and this through years of them.
        let personID = p.id, dayID = day.id
        return sessions.filter { $0.personID == personID && $0.isFinished && $0.dayID == dayID
            && Calendar.current.isDateInToday($0.startedAt) }
            .max { $0.startedAt < $1.startedAt }
    }

    /// A workout left open from an earlier day (more than a few hours ago).
    private var staleSession: Session? {
        guard let s = activeSession, s.isStale else { return nil }
        return s
    }

    private func applySwap(slot: Exercise, to choice: Exercise, permanent: Bool) {
        guard let p = person else { return }
        // From now on, with no workout going: the program is all there is to change.
        if permanent, activeSession == nil { return ProgramStore.shared.replace(slot, with: choice) }
        (activeSession ?? startSession(for: p)).swap(slot, for: choice, fromNowOn: permanent)
    }

    // MARK: Sets and PRs

    /// Sets and working weights grouped by exercise once, then reused until the data changes. Scanning the whole
    /// history several times per row on every update made marking the last exercise done stall with lots of data.
    @State private var lookups = WorkoutLookups()

    private func setsFor(_ ex: Exercise) -> [SetEntry] {
        guard let p = person else { return [] }
        return lookups.sets(allSets, person: p.id)[ex.id] ?? []
    }

    /// Today's sets, only this workout's while one is going: a second workout the same day starts from zero, and one
    /// that runs past midnight keeps the sets from before it.
    private func todaySets(for ex: Exercise, in session: Session? = nil) -> [SetEntry] {
        let from = Session.currentSets(from: session ?? activeSession)
        return setsFor(ex).filter { $0.date >= from }.sorted { $0.setIndex < $1.setIndex }
    }

    /// Everything logged before this counts as last time or earlier.
    private var earlier: Date { Session.earlierSets(before: activeSession) }

    /// -1 when the set can't be compared (a different kind of weight), so it never wins.
    private func score(_ s: SetEntry, _ ex: Exercise) -> Double { s.score(in: ex) ?? -1 }

    private func bestBeforeToday(for ex: Exercise) -> Double? {
        let before = earlier
        return setsFor(ex).filter { $0.date < before }.compactMap { $0.score(in: ex) }.max()
    }

    /// The sets from the last day this exercise was done (before today), in order: the Previous column.
    private func previousSets(for ex: Exercise) -> [SetEntry] {
        let cal = Calendar.current, before = earlier
        let older = setsFor(ex).filter { $0.date < before }
        guard let lastDay = older.last.map({ cal.startOfDay(for: $0.date) }) else { return [] }
        return older.filter { cal.isDate($0.date, inSameDayAs: lastDay) }.sorted { $0.setIndex < $1.setIndex }
    }

    private func lastTimeText(for ex: Exercise) -> String? {
        let cal = Calendar.current, before = earlier
        let older = setsFor(ex).filter { $0.date < before }
        guard let lastDay = older.last.map({ cal.startOfDay(for: $0.date) }) else {
            guard let prev = previousEntry(for: ex) else { return nil }
            return "Last time: \(loadText(prev.weight, ex.load)) · \(prev.date.formatted(.dateTime.month(.abbreviated).day()))"
        }
        let sets = older.filter { cal.isDate($0.date, inSameDayAs: lastDay) }.sorted { $0.setIndex < $1.setIndex }
        let unit = ex.isTimed ? "s" : ""
        let list = sets.map { "\(loadNumber($0.weight, $0.load(in: ex), showing: ex.load))×\($0.reps)\(unit)" }.joined(separator: ", ")
        return "Last time (\(lastDay.formatted(.dateTime.month(.abbreviated).day()))): \(list)"
    }

    private func logSet(slot: Exercise, ex: Exercise, weight: Double, reps: Int) {
        guard let p = person, reps > 0 else { return }
        let s = activeSession ?? startSession(for: p)
        let today = todaySets(for: ex, in: s)   // a workout just started isn't in the query yet
        let entry = SetEntry(personID: p.id, exerciseID: ex.id, setIndex: (today.map(\.setIndex).max() ?? 0) + 1,
                             weight: weight, reps: reps, loadKind: LoadKinds.shared.stamp(for: ex, person: p.id))
        let best = bestBeforeToday(for: ex)
        let bestToday = today.map { score($0, ex) }.max() ?? 0
        context.insert(entry)

        // Keep the working weight (used by charts, the widget and suggestions) at today's top weight, or least help.
        let alike = today.filter { $0.load(in: ex) == ex.load }.map(\.weight)
        setWeight(Progression.working(alike + [weight], for: ex), for: ex)

        let newScore = score(entry, ex)
        if let best, newScore > best, newScore > bestToday {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            withAnimation {
                prBanner = ex.isTimed
                    ? "\(ex.name): \(reps) s\(weight > 0 ? " with \(loadText(weight, ex.load))" : "")"
                    : "\(ex.name): \(loadText(weight, ex.load)) × \(reps)"
            }
        }

        // Auto-check the exercise once all its sets are in; then the rest leads into the next exercise.
        let finished = today.count + 1 >= ex.sets
        if finished, !s.completedIDs.contains(slot.id) {
            withAnimation(Design.spring) { s.completedIDs = s.completedIDs + [slot.id] }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
        if autoRest {
            rest(after: slot, session: s, finished: finished, manual: false, justLogged: entry)
            // The full-screen exercise mode shows its own rest, so the rest sheet only opens from the list.
            if restFullScreen && focus == nil && restEnd > Date.now.timeIntervalSince1970 { showRestSheet = true }
        }
    }

    private var allDoneSheet: some View {
        let s = activeSession
        let setCount = slots.map(effective).reduce(0) { $0 + todaySets(for: $1).count }
        return AllDoneSheet(title: day.title, started: s?.startedAt ?? .now, sets: setCount, exercises: slots.count,
                            tint: day.color, onComplete: { completeAfterSheet() }, review: { todaysSets })
    }

    // MARK: Changing logged sets

    /// Every set of this workout, also of exercises that aren't on today's list any more.
    private var setGroups: [SetGroup] {
        guard let p = person else { return [] }
        let from = Session.currentSets(from: activeSession)
        let today = allSets.reversed().prefix { $0.date >= from }.filter { $0.personID == p.id }
        return SetGroup.all(slots.map { ($0, effective($0)) }, sets: today) { Program.exercise($0)?.done(by: p.id) }
    }

    private var todaysSets: TodaysSetsSheet {
        TodaysSetsSheet(groups: setGroups, tint: day.color, onSave: saveSet, onDelete: deleteEdited)
    }

    private func saveSet(_ old: SetToEdit, _ change: SetChange) {
        // Gone meanwhile: there's nothing left to change.
        guard let set = allSets.last(where: { $0.id == old.id }) else { return }
        let ex = old.exercise
        let today = todaySets(for: ex)
        let before = score(set, ex)
        withAnimation(Design.spring) {
            let working = SetEditing.apply(change, to: set, today: today, exercise: ex, working: latestEntry(for: ex)?.weight)
            if let working { setWeight(working, for: ex) }
        }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()

        // A record banner from before may no longer be true; a new one can be.
        let now = score(set, ex), others = today.filter { $0.id != set.id }.map { score($0, ex) }.max() ?? 0
        withAnimation { prBanner = nil }
        if let best = bestBeforeToday(for: ex), now > best, now > others, now > before {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            withAnimation { prBanner = "\(ex.name): \(SetToEdit.text(weight: set.weight, load: set.load(in: ex), reps: set.reps, timed: ex.isTimed))" }
        }
        refreshRest(ex, sets: today)
        syncLive()
    }

    private func deleteEdited(_ old: SetToEdit) {
        guard let set = allSets.last(where: { $0.id == old.id }) else { return }
        deleteSet(set, slot: slots.first { effective($0).id == old.exercise.id }, ex: old.exercise)
    }

    /// The rest that's running names the next set, from the last one: that may just have been changed or deleted.
    private func refreshRest(_ ex: Exercise, sets: [SetEntry]) {
        guard restEnd > Date.now.timeIntervalSince1970, restKind == "set", restLabel == ex.name else { return }
        let last = sets.last
        let words = nextSetText(ex, after: sets.count, weight: last?.load(in: ex) == ex.load ? last?.weight : nil, reps: last?.reps)
        guard words != restDetail else { return }
        restDetail = words
        restAlert = "Next set: \(ex.name) · \(words)"
        RestNotifier.schedule(at: Date(timeIntervalSince1970: restEnd), body: restAlert)
    }

    /// Finishes once the sheet in front has slid away, so the Workout Complete screen can come up.
    private func completeAfterSheet() {
        showAllDone = false
        focus = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            if let s = activeSession { finish(s) }
        }
    }

    /// The full-screen mode for one exercise, wired to the same logging, rest and swap logic as the list.
    private func focusScreen(_ t: FocusTarget) -> AnyView {
        guard let slot = slots.first(where: { $0.id == t.slotID }) else {
            return AnyView(Color.clear.onAppear { focus = nil })
        }
        let ex = effective(slot)
        let index = slots.firstIndex { $0.id == slot.id } ?? 0
        let nextSlot: Exercise? = activeSession.flatMap { nextOpenSlot(after: slot.id, in: $0) }
            ?? (index + 1 < slots.count ? slots[index + 1] : nil)
        let current = autoTarget(for: ex)?.weight ?? latestEntry(for: ex)?.weight
        let view = ExerciseFocusView(
            exercise: ex, tint: day.color, current: current, todaySets: todaySets(for: ex),
            bestBefore: bestBeforeToday(for: ex), previous: previousSets(for: ex), position: index + 1, total: slots.count,
            isDone: activeSession?.completedIDs.contains(slot.id) ?? false,
            nextName: nextSlot.map { effective($0).name },
            onSetWeight: { setWeight($0, for: ex) },
            onLogSet: { w, r in logSet(slot: slot, ex: ex, weight: w, reps: r) },
            onDeleteSet: { deleteSet($0, slot: slot, ex: ex) },
            onSaveSet: saveSet,
            onStartRest: { rest(after: slot, session: activeSession, finished: false, manual: true) },
            onAddRest: { addRest(30) },
            onSkipRest: { stopRest() },
            onNext: {
                if let n = nextSlot { withAnimation(Design.spring) { focus = FocusTarget(slotID: n.id) } } else { focus = nil }
            },
            onStartNext: { startAfterRest(from: slot, next: nextSlot) },
            restLeadsHere: restKind == "next" && restNextID == slot.id,
            onClose: { focus = nil },
            onFinishWorkout: { completeAfterSheet() },
            personID: person?.id,
            onSetLoad: { changeLoad(ex, to: $0, past: $1) })
        return AnyView(view)
    }

    /// The rest timer's Start button in full screen: the exercise the rest named. If that's the one already open, stay.
    private func startAfterRest(from slot: Exercise, next: Exercise?) {
        let done = activeSession?.completedIDs ?? []
        let named = slots.contains { $0.id == restNextID } ? restNextID : nil
        guard let id = NextExercise.afterRest(open: slot.id, named: named, done: done, next: next?.id) else {
            focus = nil
            return
        }
        if id != slot.id { withAnimation(Design.spring) { focus = FocusTarget(slotID: id) } }
    }

    private func deleteSet(_ set: SetEntry, slot: Exercise?, ex: Exercise) {
        let remaining = todaySets(for: ex).filter { $0.id != set.id }
        let wasLatest = allSets.last { $0.personID == set.personID }?.id == set.id
        context.delete(set)
        // The rest close up, so the next one isn't "set 4" after two.
        for (i, s) in remaining.enumerated() where s.setIndex != i + 1 { s.setIndex = i + 1 }
        let alike = remaining.filter { $0.load(in: ex) == ex.load }
        if let top = Progression.working(alike.map(\.weight), for: ex) { setWeight(top, for: ex) }
        // It was ticked off because its last set went in: without that set there's one to do again.
        if let slot, let s = activeSession, remaining.count == ex.sets - 1, s.completedIDs.contains(slot.id) {
            withAnimation(Design.spring) { s.completedIDs = s.completedIDs.filter { $0 != slot.id } }
            // The rest after its last set was leading on to another exercise. It leads back to this one.
            if restKind == "next", wasLatest {
                restKind = "set"
                restLabel = ex.name
            }
        }
        refreshRest(ex, sets: remaining)
    }

    /// Assisted, added weight or a plain weight, from the exercise's card or the full-screen mode.
    private func changeLoad(_ ex: Exercise, to kind: LoadKind, past: LoadKind) {
        guard let p = person else { return }
        withAnimation(Design.spring) { LoadHistory.change(ex, to: kind, person: p.id, past: past, context: context) }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        syncLive()
    }

    /// The first added weight, once every rep was done with no help at all.
    private func firstAddedWeight(for ex: Exercise) -> Double? {
        guard ex.isAssisted, LoadKind.commonlyBoth(ex.name), todaySets(for: ex).isEmpty else { return nil }
        let before = earlier
        let older = setsFor(ex).filter { $0.date < before && $0.load(in: ex) == ex.load }
        guard Progression.mastered(older, for: ex, sessions: max(1, autoProgressSessions)) == 0,
              (latestEntry(for: ex)?.weight ?? 0) == 0 else { return nil }
        return Units.progressionStepLb(ex.step)
    }

    // MARK: Actions

    /// With no workout going and nothing logged today, preselect the next day in the rotation.
    private func pickNextDay() {
        guard let p = person, activeSession == nil else { return }
        let next = Planner.dayToStart(finished: Planner.finishedSorted(sessions, personID: p.id),
                                      picked: selectedDayID, pickedOn: dayPickedOn).id
        if next != selectedDayID { selectedDayID = next }
    }

    /// Home's Start workout: pick that day and start it (unless a workout is already going).
    private func handleStartRequest() {
        let dayID = startRequest
        guard !dayID.isEmpty else { return }
        startRequest = ""
        guard let p = person, activeSession == nil else { return }
        if Program.days.contains(where: { $0.id == dayID }) {
            selectedDayID = dayID
            dayPickedOn = TrainingSettings.todayKey
        }
        // Start on the next pass, once the list shows the chosen day.
        DispatchQueue.main.async {
            guard activeSession == nil else { return }
            withAnimation(Design.spring) { _ = startSession(for: p) }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
    }

    /// A workout reminder was tapped: "finish" finishes the open workout; "open" shows the finish prompt when
    /// every exercise is done.
    private func handleNudgeRequest() {
        let r = nudgeRequest
        guard !r.isEmpty else { return }
        nudgeRequest = ""
        guard activeSession != nil else { return }
        if r == "finish" {
            showAllDone = false
            focus = nil
            // After the tab has switched and anything in front has closed, so the summary can come up.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                if let s = activeSession { finish(s) }
            }
        } else if allDoneNow {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { showAllDone = true }
        }
    }

    private func startSession(for p: Person) -> Session {
        let s = Session(personID: p.id, dayID: day.id, totalCount: slots.count)
        context.insert(s)
        if musicAutoPlay { GymMusic.play() }
        return s
    }

    private func finish(_ s: Session) {
        focusedField = nil
        let done = workoutSummary(s)
        s.matchExercises()
        s.endedAt = .now
        stopRest()
        WaterReminders.postWorkout()
        LiveWorkout.end()
        let start = s.startedAt
        let bw = bodyWeights.last { $0.personID == s.personID }?.weight
        Task { await HealthStore.shared.saveGymWorkout(start: start, end: .now, bodyWeightLb: bw) }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        // Present on the next pass, after the list has dropped the Finish button and the session's rows.
        if DebugSwitch.on("dbgNoSummary") { return }
        DispatchQueue.main.async { summary = done }
    }

    /// Duration, volume, sets and new records for the Workout Complete screen (worked out before it ends).
    private func workoutSummary(_ s: Session) -> WorkoutSummary {
        let exercises = slots.map(effective)
        let setCount = exercises.reduce(0) { $0 + todaySets(for: $1).count }
        let volume = exercises.reduce(0.0) { total, ex in
            total + todaySets(for: ex).reduce(0.0) { $0 + $1.volume(in: ex) }
        }
        var records: [WorkoutRecord] = []
        for ex in exercises {
            guard let before = bestBeforeToday(for: ex),
                  let top = todaySets(for: ex).max(by: { score($0, ex) < score($1, ex) }),
                  score(top, ex) > before else { continue }
            records.append(WorkoutRecord(name: ex.name,
                                         detail: ex.isTimed ? "\(top.reps) s" : "\(loadText(top.weight, top.load(in: ex))) × \(top.reps)"))
        }
        let worked = exercises.filter { !todaySets(for: $0).isEmpty }.count
        return WorkoutSummary(title: day.title, date: s.startedAt, duration: Date.now.timeIntervalSince(s.startedAt),
                              volume: volume, exercises: max(min(s.completedIDs.count, slots.count), worked),
                              sets: setCount, records: records, personID: s.personID,
                              previousVolume: previousVolume(before: s))
    }

    /// Volume from the last time this same workout day was done.
    private func previousVolume(before s: Session) -> Double? {
        let cal = Calendar.current
        guard let prev = sessions
            .filter({ $0.personID == s.personID && $0.dayID == s.dayID && $0.isFinished && $0.startedAt < s.startedAt
                      && !cal.isDate($0.startedAt, inSameDayAs: s.startedAt) })
            .max(by: { $0.startedAt < $1.startedAt }) else { return nil }
        let daySets = allSets.filter { $0.personID == s.personID && cal.isDate($0.date, inSameDayAs: prev.startedAt) }
        let total = daySets.reduce(0.0) { sum, set in
            guard let ex = Program.exercise(set.exerciseID)?.done(by: s.personID) else { return sum }
            return sum + set.volume(in: ex)
        }
        return total > 0 ? total : nil
    }

    /// Ends a workout left open on an earlier day at its last logged set (or an hour after it started).
    private func finishStale(_ s: Session) {
        let end = s.staleEnd(sets: allSets)
        withAnimation(Design.spring) { s.endedAt = end }
        stopRest()
        LiveWorkout.end()
        let start = s.startedAt
        let bw = bodyWeights.last { $0.personID == s.personID }?.weight
        Task { await HealthStore.shared.saveGymWorkout(start: start, end: end, bodyWeightLb: bw) }
    }

    private func toggle(_ slot: Exercise) {
        guard let p = person else { return }
        let s = activeSession ?? startSession(for: p)
        var ids = s.completedIDs
        if let i = ids.firstIndex(of: slot.id) { ids.remove(at: i) } else { ids.append(slot.id) }
        withAnimation(Design.spring) {
            s.completedIDs = ids
            // Back to the rule: a finished exercise folds and the next one opens.
            openedByHand.remove(slot.id)
            foldedByHand.remove(slot.id)
        }
    }

    // MARK: Folding exercises

    /// The exercise you're on: the first one not ticked off.
    private var currentSlotID: String? {
        slots.first { !(activeSession?.completedIDs.contains($0.id) ?? false) }?.id
    }

    private func isOpen(_ slot: Exercise) -> Bool {
        if foldedByHand.contains(slot.id) { return false }
        if openedByHand.contains(slot.id) { return true }
        return slot.id == currentSlotID
    }

    private var allOpen: Bool { !slots.isEmpty && slots.allSatisfy(isOpen) }

    private func setOpen(_ slot: Exercise, _ open: Bool) {
        withAnimation(Design.spring) {
            if open {
                openedByHand.insert(slot.id); foldedByHand.remove(slot.id)
            } else {
                foldedByHand.insert(slot.id); openedByHand.remove(slot.id)
            }
        }
    }

    private func history(for ex: Exercise) -> [WeightEntry] {
        guard let p = person else { return [] }
        return lookups.weights(entries, person: p.id)[ex.id] ?? []
    }

    private func latestEntry(for ex: Exercise) -> WeightEntry? {
        history(for: ex).last { $0.load(in: ex) == ex.load }
    }

    private func previousEntry(for ex: Exercise) -> WeightEntry? {
        let before = earlier
        return history(for: ex).last { $0.date < before && $0.load(in: ex) == ex.load }
    }

    /// Suggest going up (or, on assisted moves, less help): see `Progression.suggestion`.
    private func suggestion(for ex: Exercise) -> Double? {
        guard let p = person else { return nil }
        return Progression.suggestion(for: ex, sets: setsFor(ex), weights: history(for: ex),
                                      sessions: sessions.of(p), since: earlier)
    }

    /// Auto-progression: the new weight to use today, if it's time to go up and nothing's logged yet today.
    private func autoTarget(for ex: Exercise) -> (weight: Double, note: String)? {
        guard autoProgress, let p = person,
              let (old, new) = Progression.auto(for: ex, sets: setsFor(ex), weights: history(for: ex),
                                                sessions: sessions.of(p), since: earlier) else { return nil }
        let times = autoProgressSessions <= 1 ? "last time" : "\(autoProgressSessions) times in a row"
        let note = ex.isAssisted
            ? "Auto: less help, \(formatWeight(old)) → \(formatWeight(new)) \(Units.unit) (you hit every rep \(times))"
            : "Auto: up from \(formatWeight(old)) to \(formatWeight(new)) \(Units.unit) (you hit every rep \(times))"
        return (new, note)
    }

    // MARK: Lock Screen and widget

    /// Changes whenever something the Lock Screen timer or workout widget shows changes.
    private var liveSignature: String {
        guard let s = activeSession else { return "none" }
        let setCount = allSets.count
        // A swap changes the name shown, and a typed weight the weight.
        let swaps = s.swaps.sorted { $0.key < $1.key }.map { $0.key + $0.value }.joined()
        let from = earlier
        let weights = entries.reversed().prefix(while: { $0.date >= from }).reduce(0.0) { $0 + $1.weight }
        // startedAt too: Resume now on an unfinished workout restarts its clock and brings the lock-screen activity back.
        return "\(s.id)-\(s.startedAt.timeIntervalSince1970)-\(s.completedIDs.count)-\(setCount)-\(restEnd)-\(restKind)-\(slots.count)-\(travelMode)-\(swaps)-\(weights)"
    }

    private func syncLive() {
        // A workout left open from an earlier day gets no lock-screen activity: its clock would read a day or more.
        guard let s = activeSession, !s.isStale else { LiveWorkout.end(); return }
        var exerciseName = "All exercises done"
        var setText = "Tap Finish workout in the app"
        if let slot = currentSlot(in: s) {
            let ex = effective(slot)
            let done = todaySets(for: ex).count
            let w = autoTarget(for: ex)?.weight ?? latestEntry(for: ex)?.weight
            let setNo = "Set \(min(done + 1, max(ex.sets, done + 1))) of \(ex.sets)"
            let weightPart: String? = (w ?? 0) > 0 ? loadText(w ?? 0, ex.load) : nil
            exerciseName = ex.name
            if ex.isTimed {
                setText = ([setNo, ex.reps] + [weightPart].compactMap { $0 }).joined(separator: " · ")
            } else {
                let reps = ex.repTop.map { "\($0)" } ?? ex.reps
                setText = setNo + " · " + (weightPart.map { "\($0) × \(reps)" } ?? "\(reps) reps")
            }
        }
        let resting = restEnd > Date.now.timeIntervalSince1970
        let info = LiveWorkoutInfo(dayTitle: day.title, colorIndex: Program.index(of: day.id), startedAt: s.startedAt,
                                   exercise: exerciseName, setText: setText,
                                   restEnd: resting ? Date(timeIntervalSince1970: restEnd) : nil,
                                   done: min(s.completedIDs.count, slots.count), total: slots.count,
                                   nextUp: resting && restKind == "next")
        LiveWorkout.update(info)
    }

    private func setWeight(_ value: Double?, for ex: Exercise) {
        guard let p = person else { return }
        // Straight from the store: the list's own copy only catches up after this runs, so typing a weight and logging
        // it in one go would write today's weight twice, and later changes would go to the one that isn't shown.
        let pid = p.id, id = ex.id, from = earlier
        let todays = (try? context.fetch(FetchDescriptor<WeightEntry>(
            predicate: #Predicate { $0.personID == pid && $0.exerciseID == id && $0.date >= from },
            sortBy: [SortDescriptor(\.date)]))) ?? []
        if let v = value {
            if let e = todays.last {
                todays.dropLast().forEach { context.delete($0) }
                e.weight = v
                e.loadKind = LoadKinds.shared.stamp(for: ex, person: p.id)
            } else {
                context.insert(WeightEntry(personID: p.id, exerciseID: ex.id, weight: v,
                                           loadKind: LoadKinds.shared.stamp(for: ex, person: p.id)))
            }
        } else {
            todays.filter { $0.load(in: ex) == ex.load }.forEach { context.delete($0) }
        }
    }
}

/// Where the rest timer's Start button goes.
enum NextExercise {
    /// `open` is the exercise on screen, `named` the one the rest said was next, `next` the one after `open`.
    static func afterRest(open: String, named: String?, done: [String], next: String?) -> String? {
        if let named, !done.contains(named) { return named }
        return done.contains(open) || named == nil ? next : open
    }
}

/// Per-exercise lists built once per change of the underlying data (kept in a reference so building them
/// doesn't trigger another update).
final class WorkoutLookups {
    private var setKey = ""
    private var setsByExercise: [String: [SetEntry]] = [:]
    private var weightKey = ""
    private var weightsByExercise: [String: [WeightEntry]] = [:]

    func sets(_ all: [SetEntry], person: UUID) -> [String: [SetEntry]] {
        let key = "\(person)-\(all.count)-\(all.last?.date.timeIntervalSince1970 ?? 0)-\(all.first?.date.timeIntervalSince1970 ?? 0)"
        if key != setKey {
            setsByExercise = Dictionary(grouping: all.filter { $0.personID == person }, by: \.exerciseID)
            setKey = key
        }
        return setsByExercise
    }

    func weights(_ all: [WeightEntry], person: UUID) -> [String: [WeightEntry]] {
        let key = "\(person)-\(all.count)-\(all.last?.date.timeIntervalSince1970 ?? 0)-\(all.first?.date.timeIntervalSince1970 ?? 0)"
        if key != weightKey {
            weightsByExercise = Dictionary(grouping: all.filter { $0.personID == person }, by: \.exerciseID)
            weightKey = key
        }
        return weightsByExercise
    }
}

#if DEBUG
extension Notification.Name {
    static let testFinishWorkout = Notification.Name("testFinishWorkout")
}
#endif

// MARK: - One exercise card

struct ExerciseRow: View {
    let exercise: Exercise
    let replacing: Exercise?
    let isDone: Bool
    let current: Double?
    let lastTime: String?
    /// Last session's sets for this exercise, for the Previous column.
    var previous: [SetEntry] = []
    let todaySets: [SetEntry]
    let bestBefore: Double?
    let suggestion: Double?
    var autoNote: String? = nil
    /// Help is down to nothing and every rep was done: the first weight to add.
    var firstAdded: Double? = nil
    var onFirstAdded: (Double) -> Void = { _ in }
    /// Changes what the weight means (assisted, added…), and says what the earlier weights were.
    var onSetLoad: (LoadKind, LoadKind) -> Void = { _, _ in }
    let tint: Color
    var focus: FocusState<String?>.Binding
    let onToggle: () -> Void
    let onSetWeight: (Double?) -> Void
    let onRest: () -> Void
    let onLogSet: (Double, Int) -> Void
    let onDeleteSet: (SetEntry) -> Void
    /// Opens a logged set to be changed.
    var onEditSet: (SetEntry) -> Void = { _ in }
    let onSwap: () -> Void
    var onTips: () -> Void = {}
    /// Opens the full-screen mode; nil when that option is off.
    var onStart: (() -> Void)? = nil
    /// Who's lifting (for notes and warm-up ticks).
    var personID: UUID? = nil
    /// Folded to one line (name and sets so far) when false; tapping the name opens it again.
    var expanded: Bool = true
    /// Called with the new state when the name is tapped; nil = this row doesn't fold.
    var onExpand: ((Bool) -> Void)? = nil

    @State private var text = ""
    @State private var reps = 8
    @State private var showPlates = false
    @State private var askingLoad: LoadKind?
    @Environment(\.modelContext) private var modelContext
    @State private var editingNote = false
    @State private var noteDraft = ""
    @AppStorage(Units.key) private var useKg = false
    /// Someone who has changed a set once knows how.
    @AppStorage("hasEditedASet") private var hasEdited = false

    private var note: String? { personID.flatMap { ExerciseNotes.shared.note(person: $0, exercise: exercise.id) } }

    /// Content under the header lines up with the thumbnail.
    private var indent: CGFloat { 44 }

    /// Weight buttons move in plate-sized jumps (2.5 lb for small lifts).
    /// −/+ step in the display unit (5 lb, or 2.5 kg).
    private var weightStep: Double { Units.stepShown(forLbStep: exercise.step) }
    private var repStep: Int { exercise.isTimed ? 5 : 1 }
    private var repRange: ClosedRange<Int> { 1...(exercise.isTimed ? 900 : 100) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if expanded {
                details
                    .transition(.asymmetric(insertion: .opacity.combined(with: .move(edge: .top)), removal: .opacity))
            }
        }
        .padding(.vertical, expanded ? 6 : 1)
        .onAppear {
            text = formatWeight(current)
            reps = todaySets.last?.reps ?? exercise.repTop ?? (exercise.isTimed ? 30 : 8)
        }
        .onChange(of: current) { _, new in
            if focus.wrappedValue != exercise.id { text = formatWeight(new) }
        }
        .onChange(of: exercise.id) { _, _ in
            text = formatWeight(current)
            reps = exercise.repTop ?? (exercise.isTimed ? 30 : 8)
        }
        .onChange(of: focus.wrappedValue) { old, new in
            if old == exercise.id && new != exercise.id { commit() }
            if old == exercise.id + "#reps" && new != old && reps < 1 { reps = defaultReps }
        }
    }

    /// Everything under the name: tools, the set table and tips. Hidden while the exercise is folded.
    private var details: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Rest timer, form tips and swap: same height and icon size, never wrapping.
            HStack(spacing: 8) {
                ActionChip(title: formatClock(exercise.rest), systemImage: "timer", tint: tint,
                           accessibility: "Start \(formatClock(exercise.rest)) rest timer", action: onRest)
                ActionChip(title: "Form", systemImage: "info.circle", tint: .secondary,
                           accessibility: "Form tips for \(exercise.name)", action: onTips)
                ActionChip(title: "Swap", systemImage: "arrow.triangle.swap", tint: .secondary,
                           accessibility: "Swap \(exercise.name)", action: onSwap)
                moreMenu
                Spacer(minLength: 0)
            }
            .padding(.leading, indent)

            if let note {
                Button { startNote() } label: {
                    Label(note, systemImage: "note.text")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .buttonStyle(.plain)
                .padding(.leading, indent)
            }

            if todaySets.isEmpty && !isDone, let pid = personID, let w = current, w > 0 {
                WarmupStrip(exercise: exercise, working: Units.parse(text) ?? w, person: pid, tint: tint)
                    .padding(.leading, indent)
            }

            setTable

            quickRow

            if onStart != nil {
                logButtons
            }

            if previous.isEmpty, let lastTime {
                Text(lastTime)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.leading, indent)
            } else if current == nil && todaySets.isEmpty {
                Text("No weight logged yet").font(.caption).foregroundStyle(.secondary).padding(.leading, indent)
            }

            if let autoNote {
                Label(autoNote, systemImage: exercise.isAssisted ? "arrow.down.circle.fill" : "arrow.up.circle.fill")
                    .font(.caption.bold())
                    .foregroundStyle(.green)
                    .padding(.leading, indent)
            }

            if let w = firstAdded {
                Button { onFirstAdded(w) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Label("No help needed: try \(loadText(w, .added))", systemImage: "arrow.up.circle.fill")
                            .font(.subheadline.bold())
                        Text("Use a dip belt, or hold a dumbbell between your feet. Tap to switch to added weight.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.borderless)
                .tint(.green)
                .padding(.leading, indent)
            }

            if let s = suggestion {
                Button {
                    text = formatWeight(s)
                    onSetWeight(s)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Label(exercise.isAssisted ? "Ready for less help: try \(formatWeight(s)) \(Units.unit)"
                              : "Ready to go up: try \(formatWeight(s)) \(Units.unit)",
                              systemImage: exercise.isAssisted ? "arrow.down.circle.fill" : "arrow.up.circle.fill")
                            .font(.subheadline.bold())
                        Text("You hit your target reps last time. Tap to use it.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.borderless)
                .tint(.green)
                .padding(.leading, indent)
            }
        }
    }

    /// Plate calculator and the exercise note, tucked in one small button so the chip row never wraps.
    private var moreMenu: some View {
        Menu {
            if PlateMath.usesBarbell(exercise) {
                Button { showPlates = true } label: { Label("Plate calculator", systemImage: "circle.grid.2x1") }
            }
            Button { startNote() } label: {
                Label(note == nil ? "Add a note" : "Edit note", systemImage: "note.text")
            }
            if !LoadKindChip.shows(for: exercise) {
                Menu {
                    LoadKindButtons(exercise: exercise, person: personID, asking: $askingLoad, onPick: onSetLoad,
                                    context: modelContext)
                } label: {
                    Label("Weight is: \(exercise.load.title.lowercased())", systemImage: exercise.load.symbol)
                }
            }
        } label: {
            SymbolBox(name: "ellipsis", size: Design.actionIcon)
                .frame(width: Design.actionHeight, height: Design.actionHeight)
                .foregroundStyle(.secondary)
                .background(Design.tileFill, in: Circle())
        }
        .accessibilityLabel("More for \(exercise.name)")
        .loadKindQuestion($askingLoad, exercise: exercise, onPick: onSetLoad)
        .sheet(isPresented: $showPlates) {
            PlateCalculatorSheet(totalLb: Units.parse(text) ?? current ?? 0)
        }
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

    private func startNote() {
        noteDraft = note ?? ""
        editingNote = true
    }

    /// Opens the full-screen mode for this exercise (sets are logged with the check in the table).
    @ViewBuilder
    private var logButtons: some View {
        if let onStart {
            Button {
                commit()
                onStart()
            } label: {
                CenteredLabel(isDone ? "Open" : todaySets.isEmpty ? "Start exercise" : "Continue",
                              systemImage: exercise.isTimed ? "stopwatch.fill" : "play.fill")
            }
            .buttonStyle(PrimaryButtonStyle(tint: tint, height: 44))
        }
    }

    // MARK: Set table

    private var weightHeader: String {
        switch exercise.load {
        case .weight: Units.unit.uppercased()
        case .added: "+\(Units.unit.uppercased())"
        case .assisted: "ASSIST"
        }
    }

    private func previousText(_ i: Int) -> String {
        guard i < previous.count else { return "—" }
        let p = previous[i]
        if exercise.isTimed { return p.weight > 0 ? "\(p.reps) s · \(number(p))" : "\(p.reps) s" }
        return "\(number(p)) × \(p.reps)"
    }

    /// A set's weight, with a sign when it was a different kind (help or added) from what the column shows.
    private func number(_ s: SetEntry) -> String { loadNumber(s.weight, s.load(in: exercise), showing: exercise.load) }

    /// One row per set: done sets in green, the next one to do outlined and editable, the rest as planned.
    private var setTable: some View {
        let rows = max(exercise.sets, todaySets.count + (isDone ? 0 : 1), 1)
        return VStack(spacing: 5) {
            HStack(spacing: 8) {
                Text("SET").frame(width: 28, alignment: .leading)
                Text("PREVIOUS").frame(maxWidth: .infinity, alignment: .leading)
                Text(weightHeader).frame(width: 70)
                Text(exercise.isTimed ? "SEC" : "REPS").frame(width: 58)
                Color.clear.frame(width: 36, height: 1)
            }
            .font(.caption2.weight(.bold))
            .foregroundStyle(.secondary)
            .lineLimit(1).minimumScaleFactor(0.6)
            .padding(.horizontal, 6)
            ForEach(0..<rows, id: \.self) { i in
                if i < todaySets.count {
                    loggedRow(todaySets[i], index: i)
                        .transition(.asymmetric(insertion: .scale(scale: 0.96).combined(with: .opacity), removal: .opacity))
                } else if i == todaySets.count && !isDone {
                    currentRow(index: i)
                } else {
                    plannedRow(index: i)
                }
            }
            if !hasEdited && !todaySets.isEmpty {
                Label("Tap a finished set to change it", systemImage: "pencil")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 6)
                    .padding(.top, 2)
            }
        }
        .animation(Design.spring, value: todaySets.count)
    }

    private func cell<V: View>(_ content: V, width: CGFloat, dim: Bool = false) -> some View {
        content
            .font(.body.weight(.bold).monospacedDigit())
            .foregroundStyle(dim ? Color.secondary : Color.primary)
            .frame(width: width, height: 36)
            .background(Design.tileFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func checkBox(done: Bool, active: Bool) -> some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(done ? Color.green : active ? tint : Design.tileFill)
            .frame(width: 36, height: 36)
            .overlay {
                Image(systemName: "checkmark")
                    .font(.subheadline.weight(.heavy))
                    .foregroundStyle(done || active ? Color.white : Color.secondary.opacity(0.6))
            }
    }

    private func loggedRow(_ s: SetEntry, index: Int) -> some View {
        let effort = s.effort.flatMap(Effort.init(rawValue:))
        return HStack(spacing: 8) {
            // The numbers open to be changed.
            Button { startEditing(s) } label: {
                HStack(spacing: 8) {
                    Text("\(s.setIndex)").font(.subheadline.weight(.bold)).foregroundStyle(.secondary)
                        .frame(width: 28, alignment: .leading)
                    HStack(spacing: 4) {
                        Text(previousText(index)).font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                        if isTodaysPR(s) { Text("🏆").font(.caption) }
                        if let effort { Text(effort.label).font(.caption2.weight(.bold)).foregroundStyle(effort.color) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    cell(Text(number(s)), width: 70)
                    cell(Text("\(s.reps)"), width: 58)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle(scale: 0.98))
            .accessibilityLabel("Edit set \(s.setIndex), " + (exercise.isTimed ? "\(s.reps) seconds"
                                : "\(loadText(s.weight, s.load(in: exercise))) × \(s.reps)"))
            // How hard it was, or delete it, from the set's own check.
            Menu {
                Button("Edit set \(s.setIndex)", systemImage: "pencil") { startEditing(s) }
                Section("How hard was it?") {
                    ForEach(Effort.allCases.reversed()) { e in
                        Button { s.effort = e.rawValue } label: { Label("\(e.label) · \(e.detail)", systemImage: e.symbol) }
                    }
                }
                Button("Delete set \(s.setIndex)", systemImage: "trash", role: .destructive) { onDeleteSet(s) }
            } label: {
                checkBox(done: true, active: false)
            }
            // Says what was logged, for VoiceOver (and the UI test that checks typed reps are what's saved).
            .accessibilityLabel("Set \(s.setIndex), " + (exercise.isTimed ? "\(s.reps) seconds"
                                : "\(loadText(s.weight, s.load(in: exercise))) × \(s.reps)") + ", done. Edit, rate or delete it")
        }
        .padding(.vertical, 4).padding(.horizontal, 6)
        .background(Color.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func startEditing(_ s: SetEntry) {
        hasEdited = true
        onEditSet(s)
    }

    private func currentRow(index: Int) -> some View {
        HStack(spacing: 8) {
            Text("\(todaySets.count + 1)").font(.subheadline.weight(.heavy)).frame(width: 28, alignment: .leading)
            Text(previousText(index)).font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            TextField(exercise.load == .added ? "+0" : "0", text: $text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.center)
                .focused(focus, equals: exercise.id)
                .font(.body.weight(.bold).monospacedDigit())
                .frame(width: 70, height: 36)
                .background(Design.tileFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityLabel("Weight for set \(todaySets.count + 1)")
            // Typed reps count right away, so tapping the check straight after typing logs the new number.
            TextField("0", text: Binding(
                get: { reps > 0 ? "\(reps)" : "" },
                set: { reps = min(repRange.upperBound, Typed.whole($0) ?? 0) }))
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .focused(focus, equals: exercise.id + "#reps")
                .font(.body.weight(.bold).monospacedDigit())
                .frame(width: 58, height: 36)
                .background(Design.tileFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityLabel(exercise.isTimed ? "Seconds" : "Reps")
            Button { logCurrent() } label: { checkBox(done: false, active: true) }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("Log set \(todaySets.count + 1)")
        }
        .padding(.vertical, 4).padding(.horizontal, 6)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(tint.opacity(0.7), lineWidth: 1.5))
    }

    private func plannedRow(index: Int) -> some View {
        HStack(spacing: 8) {
            Text("\(index + 1)").font(.subheadline.weight(.bold)).foregroundStyle(.tertiary)
                .frame(width: 28, alignment: .leading)
            Text(previousText(index)).font(.caption.monospacedDigit()).foregroundStyle(.tertiary).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            cell(Text(Units.parse(text).map { formatWeight($0) } ?? formatWeight(current)), width: 70, dim: true)
            cell(Text("\(exercise.repTop ?? reps)"), width: 58, dim: true)
            checkBox(done: false, active: false)
        }
        .padding(.vertical, 4).padding(.horizontal, 6)
    }

    /// − / + for the weight in plate-sized steps, and the plate calculator for barbell lifts.
    private var quickRow: some View {
        HStack(spacing: 8) {
            quickChip("− \(formatShown(weightStep))") { stepWeight(-weightStep) }
            quickChip("+ \(formatShown(weightStep))") { stepWeight(weightStep) }
            if PlateMath.usesBarbell(exercise) {
                quickChip("Plates") { showPlates = true }
            }
            if LoadKindChip.shows(for: exercise) {
                LoadKindChip(exercise: exercise, person: personID, onPick: onSetLoad)
            }
            Spacer(minLength: 0)
        }
    }

    private func formatShown(_ v: Double) -> String {
        "\(formatNumber(v)) \(Units.unit)"
    }

    private func quickChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.caption.weight(.bold))
                .padding(.horizontal, 12).frame(height: 30)
                .background(Design.tileFill, in: Capsule())
        }
        .buttonStyle(PressableStyle())
    }

    /// What the reps go back to when the field is left empty.
    private var defaultReps: Int { todaySets.last?.reps ?? exercise.repTop ?? (exercise.isTimed ? 30 : 8) }

    private func logCurrent() {
        commit()
        focus.wrappedValue = nil
        if reps < 1 { reps = defaultReps }
        onLogSet(Units.parse(text) ?? current ?? 0, reps)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    private var header: some View {
        HStack(alignment: expanded ? .top : .center, spacing: 12) {
            Button(action: onToggle) {
                Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title)
                    .foregroundStyle(isDone ? tint : Color.secondary)
                    .contentTransition(.symbolEffect(.replace))
                    .animation(.snappy, value: isDone)
            }
            .buttonStyle(.borderless)
            .frame(width: 32)
            .accessibilityLabel(isDone ? "Mark \(exercise.name) not done" : "Mark \(exercise.name) done")

            Button(action: onTips) {
                ExerciseThumb(move: exercise.animation, size: expanded ? 52 : 42, muscles: exercise.muscleGroups,
                              working: AIMoves.shared.isWorking(exercise.name))
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("How to do \(exercise.name)")

            // The name (and the space beside it) opens or folds the exercise.
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(exercise.name)
                        .font(.headline)
                        .strikethrough(isDone)
                        .foregroundStyle(isDone && !expanded ? Color.secondary : Color.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    if expanded {
                        Text(exercise.scheme).font(.subheadline).foregroundStyle(.secondary)
                        if !exercise.muscleGroups.isEmpty {
                            muscleLine(exercise.muscleGroups)
                                .font(.caption)
                                .lineLimit(1)
                                .accessibilityLabel("Works " + exercise.muscleGroups.map(\.rawValue).joined(separator: ", "))
                        }
                        if let r = replacing {
                            Label("Instead of \(r.name)", systemImage: "arrow.triangle.swap")
                                .font(.caption)
                                .foregroundStyle(.orange)
                                .lineLimit(1)
                        }
                    } else {
                        foldedSummary
                    }
                }
                Spacer(minLength: 0)
                if onExpand != nil {
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                        .frame(width: 28, height: 28)
                        .background(Design.tileFill, in: Circle())
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                guard let onExpand else { return }
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onExpand(!expanded)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(onExpand != nil ? .isButton : [])
            .accessibilityHint(onExpand == nil ? "" : expanded ? "Folds the exercise" : "Opens the exercise")
        }
    }

    /// One line under a folded exercise: the plan, or how far along it is, with a dash for each set.
    private var foldedSummary: some View {
        let logged = todaySets.count
        let planned = max(exercise.sets, logged)
        return HStack(spacing: 8) {
            Text(foldedText(logged: logged, planned: planned))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.75)
            if logged > 0 {
                HStack(spacing: 3) {
                    ForEach(0..<planned, id: \.self) { k in
                        Capsule()
                            .fill(k < logged ? Color.green : Color.secondary.opacity(0.25))
                            .frame(width: 9, height: 4)
                    }
                }
                .accessibilityHidden(true)
            }
        }
    }

    private func foldedText(logged: Int, planned: Int) -> String {
        guard logged > 0 else { return exercise.scheme }
        if isDone, let top = todaySets.max(by: { ($0.score(in: exercise) ?? -1) < ($1.score(in: exercise) ?? -1) }) {
            let best = exercise.isTimed ? "\(top.reps) s" : top.weight > 0 ? "\(number(top)) × \(top.reps)" : "\(top.reps) reps"
            return "\(plural(logged, "set")) · best \(best)"
        }
        return "\(logged) of \(planned) sets"
    }

    private func isTodaysPR(_ s: SetEntry) -> Bool {
        guard let best = bestBefore else { return false }
        func score(_ x: SetEntry) -> Double { x.score(in: exercise) ?? -1 }
        let top = todaySets.max { score($0) < score($1) }
        return top?.id == s.id && score(s) > best
    }

    /// Steps in the display unit; stored in pounds.
    private func stepWeight(_ delta: Double) {
        let shown = Typed.number(text) ?? Units.show(current ?? 0)
        let v = max(0, ((shown + delta) * 100).rounded() / 100)
        let lb = Units.toLb(v)
        text = formatWeight(lb)
        onSetWeight(lb)
    }

    private func commit() {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { onSetWeight(nil); return }
        if let lb = Units.parse(trimmed) { onSetWeight(max(0, lb)) } else { text = formatWeight(current) }
    }
}

// MARK: - Live timer (Workout tab)

/// Finish, the same in the workout card and the floating timer. With exercises left it asks first.
struct FinishPill: View {
    let done: Int
    let total: Int
    var height: CGFloat = 36
    /// Something is ticked off or logged.
    let canFinish: Bool
    let onFinish: () -> Void
    @State private var confirmEarly = false

    var body: some View {
        Button {
            if done < total { confirmEarly = true } else { onFinish() }
        } label: {
            Text("Finish")
                .font(height > 40 ? Font.headline : Font.subheadline.weight(.bold))
                .padding(.horizontal, height * 0.45)
                .frame(height: height)
                .background(canFinish ? Color.green : Color.secondary.opacity(0.2), in: Capsule())
                .foregroundStyle(canFinish ? Color.white : Color.secondary)
        }
        .buttonStyle(PressableStyle())
        .disabled(!canFinish)
        .accessibilityLabel("Finish workout")
        .confirmationDialog("Finish this workout?", isPresented: $confirmEarly, titleVisibility: .visible) {
            Button("Finish workout", action: onFinish)
            Button("Keep going", role: .cancel) {}
        } message: {
            Text("\(done) of \(total) exercises done. It saves to your calendar as a partial day.")
        }
    }
}

/// Whether the workout card's clock is in sight. Its own object, so scrolling past the card only brings in the floating
/// timer and doesn't lay out the whole list again.
@Observable final class CardClock {
    private(set) var isHidden = false
    /// Which card has the say: the day card, or the workout card once it has taken its place. The other one may still
    /// be on its way out.
    @ObservationIgnored var isLive = false
    /// Whether the Workout tab itself is showing. Its cards also go when another tab opens, without any scrolling.
    @ObservationIgnored var isShowing = true
    /// Where the visible part of the list starts (just under the navigation bar), in screen coordinates.
    @ObservationIgnored var listTop: CGFloat = 0
    /// How many of each card the list holds (two day cards while one slides in for the other), and where each was last.
    @ObservationIgnored private var cards = [false: 0, true: 0]
    @ObservationIgnored private var bottoms: [Bool: CGFloat] = [:]

    func moved(bottom: CGFloat, live: Bool) {
        bottoms[live] = bottom
        tell(bottom < listTop + 10, live)
    }

    func came(live: Bool) {
        cards[live, default: 0] += 1
        if let bottom = bottoms[live] { tell(bottom < listTop + 10, live) }
    }

    /// The list lets go of a card that has scrolled away. After a quick flick that's the only sign: from one frame to
    /// the next the card is gone, and it never gets to say that its clock went first.
    func left(live: Bool) {
        cards[live] = max(0, cards[live, default: 0] - 1)
        DispatchQueue.main.async { [self] in
            if isShowing, cards[live] == 0 { tell(true, live) }
        }
    }

    private func tell(_ hidden: Bool, _ live: Bool) {
        if live == isLive, hidden != isHidden { isHidden = hidden }
    }
}

private extension View {
    /// The clock counts as out of sight once this has scrolled away at the top of the list.
    func tells(_ clock: CardClock, live: Bool) -> some View {
        onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { clock.moved(bottom: $0, live: live) }
            .onAppear { clock.came(live: live) }
            .onDisappear { clock.left(live: live) }
    }
}

/// Holds the small floating timer, which slides in while the workout card's clock is out of sight.
struct FloatingTimer<Bar: View>: View {
    let clock: CardClock
    @ViewBuilder let bar: Bar

    var body: some View {
        VStack(spacing: 0) {
            if clock.isHidden {
                bar
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("Floating timer")
                    .scenePadding(.horizontal)
                    .padding(.top, 4)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(Design.spring, value: clock.isHidden)
    }
}

/// The workout card's clock and Finish in a small floating box, for when the card itself has scrolled away: a ring
/// with the exercises done, the running clock and the exercise you're on. Same shape as the rest timer at the bottom.
struct LiveTimerBar: View {
    let session: Session
    let tint: Color
    let done: Int
    let total: Int
    /// The exercise you're on, or nil when they're all done.
    let now: String?
    let canFinish: Bool
    let onFinish: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().stroke(tint.opacity(0.22), lineWidth: 4)
                Circle()
                    .trim(from: 0, to: CGFloat(done) / CGFloat(max(1, total)))
                    .stroke(tint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(done)/\(total)")
                    .font(.system(size: 12, weight: .heavy, design: .rounded).monospacedDigit())
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 5)
            }
            .frame(width: 40, height: 40)
            .animation(Design.spring, value: done)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(done) of \(total) exercises done")
            VStack(alignment: .leading, spacing: 0) {
                Text(session.startedAt, style: .timer)
                    .font(.system(size: 21, weight: .bold, design: .rounded).monospacedDigit())
                    .lineLimit(1)
                Text(now ?? "All exercises done")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            FinishPill(done: done, total: total, canFinish: canFinish, onFinish: onFinish)
        }
        .padding(.leading, 12).padding(.trailing, 14).padding(.vertical, 10)
        .modifier(FloatingBox())
    }
}

/// A box floating over a list with the cards' corners: Liquid Glass on iOS 26, frosted before that.
struct FloatingBox: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: .rect(cornerRadius: Design.cardCorner))
        } else {
            frosted(content)
        }
        #else
        frosted(content)
        #endif
    }

    private func frosted(_ content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Design.cardCorner, style: .continuous)
        return content
            .background(.regularMaterial, in: shape)
            .overlay(shape.strokeBorder(Color.primary.opacity(0.06)))
            .shadow(color: .black.opacity(0.16), radius: 12, y: 5)
    }
}

/// One small number tile, three to a row.
struct MiniStat: View {
    let title: String
    let value: String
    let systemImage: String
    var tint: Color
    var numeric: Double = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(tint)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            Text(value)
                .font(.title3.weight(.bold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText(value: numeric))
                .animation(.snappy, value: numeric)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12).padding(.vertical, 11)
        .background(Design.tileFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Resume bar (other tabs)

/// Floats above the tab bar on the other tabs while a workout is going: progress, the live timer and Resume.
struct ResumeWorkoutBar: View {
    let session: Session
    let onResume: () -> Void

    var body: some View {
        let day = Program.day(of: session)
        let total = max(1, session.totalCount)
        let done = min(session.completedIDs.count, total)
        Button(action: onResume) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().stroke(day.color.opacity(0.22), lineWidth: 4)
                    Circle()
                        .trim(from: 0, to: Double(done) / Double(total))
                        .stroke(day.color, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: "dumbbell.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(day.color)
                }
                .frame(width: 38, height: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(day.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        if session.isStale {
                            Text("Unfinished, from \(session.startedAt.formatted(.dateTime.weekday(.wide)))")
                        } else {
                            Text("\(done) of \(total) done ·")
                            Text(session.startedAt, style: .timer).monospacedDigit()
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
                Spacer(minLength: 8)
                Text("Resume")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(day.color, in: Capsule())
            }
            .padding(10)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.primary.opacity(0.06)))
            .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
        }
        .buttonStyle(PressableStyle(scale: 0.98))
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .accessibilityLabel("Resume \(day.title), \(done) of \(total) exercises done")
    }
}

extension View {
    /// Shows the Resume bar above the tab bar while a workout is in progress.
    func resumeBar(_ session: Session?, onResume: @escaping () -> Void) -> some View {
        modifier(LegacyResumeBar(session: session, onResume: onResume))
    }
}

/// Before iOS 26.1 the Resume bar floats above the tab bar on each tab; newer iOS uses the tab bar accessory.
struct LegacyResumeBar: ViewModifier {
    let session: Session?
    let onResume: () -> Void

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content
        } else {
            content.legacyResumeInset(session, onResume: onResume)
        }
    }
}

extension View {
    fileprivate func legacyResumeInset(_ session: Session?, onResume: @escaping () -> Void) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            if let session, !DebugSwitch.on("dbgNoResumeBar") {
                ResumeWorkoutBar(session: session, onResume: onResume)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Design.spring, value: session?.id)
    }
}

// MARK: - Swap picker

struct SwapSheet: View {
    let slot: Exercise
    let current: Exercise
    /// The other exercises in this workout: doing one of them twice would mix up their sets.
    var taken: [String] = []
    let onPick: (Exercise, Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var custom = ""
    @State private var permanent = false

    private var options: [String] {
        var names = ProgramStore.suggestedSwaps[slot.id] ?? []
        // Swaps used before for this slot (or any custom exercise) come first.
        let used = ProgramStore.shared.extras.map(\.name)
        names = used.filter { !names.contains($0) && $0 != slot.name } + names
        return names.filter { !isTaken($0) }
    }

    private func isTaken(_ name: String) -> Bool {
        taken.contains { $0.caseInsensitiveCompare(name.trimmingCharacters(in: .whitespaces)) == .orderedSame }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(isOn: $permanent) { MenuLabel("Use this from now on", icon: "pin.fill", tint: .orange) }
                } footer: {
                    Text(permanent
                         ? "Replaces \(slot.name) in your program. Its history stays in Progress."
                         : "Just for today. Weights for the swap are tracked separately.")
                }
                Section("Original") {
                    pickRow(slot.name, selected: current.id == slot.id) { onPick(slot, false) }
                }
                Section("Swap for") {
                    ForEach(options, id: \.self) { name in
                        pickRow(name, selected: current.name == name) {
                            onPick(ProgramStore.shared.exerciseNamed(name, like: slot), permanent)
                        }
                    }
                    HStack {
                        TextField("Other exercise", text: $custom)
                            .submitLabel(.done)
                            .onSubmit(useCustom)
                        Button("Use", action: useCustom)
                            .disabled(custom.trimmingCharacters(in: .whitespaces).isEmpty || isTaken(custom))
                    }
                    if isTaken(custom) {
                        Text("That one is already in this workout.").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .menuPage("Swap \(slot.name)")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }

    private func useCustom() {
        let name = custom.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !isTaken(name) else { return }
        onPick(ProgramStore.shared.exerciseNamed(name, like: slot), permanent)
        dismiss()
    }

    private func pickRow(_ name: String, selected: Bool, action: @escaping () -> Void) -> some View {
        let muscles = swapMuscles(name)
        return Button {
            action()
            dismiss()
        } label: {
            HStack(spacing: 12) {
                ExerciseThumb(move: ExerciseMoves.move(named: name) ?? slot.animation, size: 40, muscles: muscles)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).foregroundStyle(Color.primary)
                    if !muscles.isEmpty {
                        muscleLine(muscles).font(.caption).lineLimit(1)
                    }
                }
                Spacer()
                if selected { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
        }
    }

    /// Muscles for a swap option: its own if it's a known exercise, otherwise a guess from the name.
    private func swapMuscles(_ name: String) -> [Muscle] {
        if let known = Program.allExercises.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            return known.muscleGroups
        }
        let guess = Muscle.guess(id: "", name: name)
        return guess.isEmpty ? slot.muscleGroups : guess
    }
}

/// The rest timer and Workout Complete sheets, kept in one modifier so the Workout tab's body stays quick to compile.
struct WorkoutMoments: ViewModifier {
    @Binding var showRest: Bool
    @Binding var summary: WorkoutSummary?
    let tint: Color
    let dayID: String
    let onAddRest: () -> Void
    let onSkipRest: () -> Void
    let onNewDay: () -> Void
    @Binding var editing: SetToEdit?
    @Binding var showSets: Bool
    let review: () -> TodaysSetsSheet
    let onSaveSet: (SetToEdit, SetChange) -> Void
    let onDeleteSet: (SetToEdit) -> Void

    func body(content: Content) -> some View {
        content
            // Left open overnight: move on to the day that's up next.
            .onChange(of: DayClock.shared.day) { _, _ in onNewDay() }
            .onChange(of: dayID) { _, _ in PhoneBridge.shared.pushSoon() }
            .sheet(isPresented: $showRest) {
                RestTimerSheet(tint: tint, onAdd: onAddRest, onSkip: onSkipRest)
            }
            .sheet(item: $summary) { s in
                WorkoutCompleteSheet(summary: s)
            }
            .sheet(item: $editing) { e in
                EditSetSheet(set: e, tint: tint, onSave: { onSaveSet(e, $0) }, onDelete: { onDeleteSet(e) })
            }
            .sheet(isPresented: $showSets) { review() }
            .crowded()
    }
}


/// Equal-width day buttons in rows, the last row centred (7 days: 4 on top, 3 underneath).
struct DayGridLayout: Layout {
    var perRow: Int
    var spacing: CGFloat = 8

    /// Up to 5 days in one row; 6 as 3 + 3; 7 or 8 as 4 + the rest.
    static func perRow(_ count: Int) -> Int {
        switch count {
        case ...5: max(1, count)
        case 6: 3
        default: 4
        }
    }

    private func cell(_ width: CGFloat, _ subviews: Subviews) -> CGSize {
        let n = CGFloat(max(1, perRow))
        let w = max(0, (width - (n - 1) * spacing) / n)
        let h = subviews.map { $0.sizeThatFits(ProposedViewSize(width: w, height: nil)).height }.max() ?? 0
        return CGSize(width: w, height: h)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 360
        let c = cell(width, subviews)
        let rows = (subviews.count + perRow - 1) / max(1, perRow)
        return CGSize(width: width, height: CGFloat(rows) * c.height + CGFloat(max(0, rows - 1)) * spacing)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let c = cell(bounds.width, subviews)
        for (i, view) in subviews.enumerated() {
            let row = i / perRow, col = i % perRow
            let inRow = min(perRow, subviews.count - row * perRow)
            let rowWidth = CGFloat(inRow) * c.width + CGFloat(max(0, inRow - 1)) * spacing
            let x = bounds.minX + (bounds.width - rowWidth) / 2 + CGFloat(col) * (c.width + spacing)
            let y = bounds.minY + CGFloat(row) * (c.height + spacing)
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: c.width, height: c.height))
        }
    }
}

/// Starting a workout from another tab (Home's Start workout).
enum WorkoutStart {
    static let requestKey = "startWorkoutRequestDayID"

    static func request(dayID: String) {
        UserDefaults.standard.set(dayID, forKey: requestKey)
    }
}
