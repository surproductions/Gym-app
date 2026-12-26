import SwiftUI

/// A ready-made program you can switch to. Exercise ids are shared between plans, so your history,
/// charts and PRs carry over when you switch.
struct TrainingPlan: Identifiable, Hashable {
    let id: String
    let name: String
    let blurb: String
    /// Calendar weekdays (1 = Sun … 7 = Sat) the plan expects.
    let weekdays: [Int]
    let days: [WorkoutDay]
    let symbol: String
    let colors: [Color]

    var perWeek: Int { weekdays.count }

    var weekdayText: String {
        let symbols = Calendar.current.shortWeekdaySymbols
        return weekdays.map { symbols[($0 - 1) % 7] }.joined(separator: " · ")
    }
}

enum PlanLibrary {
    static let currentKey = "trainingPlanID"
    static let backupKey = "programBackupV1"
    static let backupDaysKey = "programBackupTrainingDays"
    static let backupPlanKey = "programBackupPlanID"

    private static func ex(_ id: String, _ name: String, _ sets: Int, _ reps: String, weighted: Bool = true,
                           rest: Int = 90, step: Double = 5) -> Exercise {
        Exercise(id: id, name: name, sets: sets, reps: reps, weighted: weighted, rest: rest, step: step)
    }

    // Shared lifts (same ids as the original program, so history follows them).
    private static let bench = ex("bench", "Bench press (or DB press)", 4, "6–8", rest: 150)
    private static let ohp = ex("ohp", "Overhead press", 3, "8", rest: 120)
    private static let incline = ex("incdb", "Incline dumbbell press", 3, "10")
    private static let pushdown = ex("pushdown", "Triceps pushdown", 3, "10–12", rest: 75)
    private static let pullup = ex("pullup", "Pull-ups (or lat pulldown)", 4, "6–8", rest: 150)
    private static let row = ex("row", "Barbell or cable row", 4, "8", rest: 120)
    private static let facepull = ex("facepull", "Face pull", 3, "12–15", rest: 75)
    private static let curl = ex("curl", "Biceps curl", 3, "10–12", rest: 75)
    private static let squat = ex("squat", "Squat (or leg press)", 4, "6–8", rest: 150, step: 10)
    private static let rdl = ex("rdl", "Romanian deadlift", 3, "8", rest: 120, step: 10)
    private static let lunge = ex("lunge", "Walking lunge", 3, "10 / leg")
    private static let lateral = ex("lateral", "Lateral raise", 3, "12–15", rest: 60)
    private static let dbrow = ex("dbrow", "Dumbbell row", 3, "10 / arm")
    private static let dbohp = ex("dbohp", "Dumbbell shoulder press", 3, "10")
    private static let plank = ex("plank", "Plank", 3, "30–60 s", weighted: false, rest: 60)
    private static let hang = ex("hang", "Hanging knee / leg raise", 3, "10–15", weighted: false, rest: 60)
    private static let abwheel = ex("abwheel", "Ab wheel or cable crunch", 3, "10–12", rest: 60)
    private static let legcurl = ex("legcurl", "Lying or seated leg curl", 3, "10–12", rest: 75)
    private static let calf = ex("calf", "Standing calf raise", 3, "12–15", rest: 60)
    private static let hipthrust = ex("hipthrust", "Hip thrust", 3, "8–10", rest: 120, step: 10)
    private static let hammer = ex("hammer", "Hammer curl", 3, "10–12", rest: 60)
    private static let ohext = ex("ohext", "Overhead triceps extension", 3, "10–12", rest: 60)
    private static let pulldown = ex("pulldown", "Lat pulldown", 3, "10–12")
    private static let goblet = ex("goblet", "Goblet squat", 3, "10–12", step: 5)
    private static let pushup = ex("pushup", "Push-ups", 3, "max", weighted: false, rest: 75)

    static let split5 = TrainingPlan(
        id: "split5", name: "5-Day Split", blurb: "Push, pull, legs, upper and arms. The most volume, for steady gains.",
        weekdays: [2, 3, 4, 5, 6], days: ProgramStore.defaultDays,
        symbol: "flame.fill", colors: [Color(hex: 0xFF7A45), Color(hex: 0xE0457B)])

    static let fullBody3 = TrainingPlan(
        id: "fullbody3", name: "3-Day Full Body", blurb: "Every muscle three times a week. Great for beginners and busy weeks.",
        weekdays: [2, 4, 6],
        days: [
            WorkoutDay(id: "fb-a", short: "Full A", title: "Full Body A", exercises: [squat, bench, row, lateral, plank]),
            WorkoutDay(id: "fb-b", short: "Full B", title: "Full Body B", exercises: [rdl, ohp, pullup, lunge, hang]),
            WorkoutDay(id: "fb-c", short: "Full C", title: "Full Body C", exercises: [goblet, incline, dbrow, curl, pushdown, abwheel]),
        ],
        symbol: "figure.strengthtraining.traditional", colors: [Color(hex: 0x34C759), Color(hex: 0x0FB5A6)])

    static let upperLower4 = TrainingPlan(
        id: "upperlower4", name: "4-Day Upper / Lower", blurb: "Strength-focused, with a rest day between pairs. Balanced and recoverable.",
        weekdays: [2, 3, 5, 6],
        days: [
            WorkoutDay(id: "ul-u1", short: "Upper", title: "Upper Strength", exercises: [bench, row, ohp, pullup, curl, pushdown]),
            WorkoutDay(id: "ul-l1", short: "Lower", title: "Lower Strength", exercises: [squat, rdl, lunge, calf, abwheel]),
            WorkoutDay(id: "ul-u2", short: "Upper", title: "Upper Volume", exercises: [incline, dbrow, dbohp, pulldown, lateral, hammer, ohext]),
            WorkoutDay(id: "ul-l2", short: "Lower", title: "Lower Volume", exercises: [goblet, hipthrust, legcurl, calf, hang]),
        ],
        symbol: "arrow.up.arrow.down", colors: [Color(hex: 0x4F7CFF), Color(hex: 0x8B5CF6)])

    static let ppl6 = TrainingPlan(
        id: "ppl6", name: "6-Day Push / Pull / Legs", blurb: "Each muscle twice a week. For experienced lifters who can train most days.",
        weekdays: [2, 3, 4, 5, 6, 7],
        days: [
            WorkoutDay(id: "ppl-push1", short: "Push", title: "Push (heavy)", exercises: [bench, ohp, incline, lateral, pushdown]),
            WorkoutDay(id: "ppl-pull1", short: "Pull", title: "Pull (heavy)", exercises: [pullup, row, facepull, curl, hang]),
            WorkoutDay(id: "ppl-legs1", short: "Legs", title: "Legs (heavy)", exercises: [squat, rdl, legcurl, calf, plank]),
            WorkoutDay(id: "ppl-push2", short: "Push", title: "Push (volume)", exercises: [incline, dbohp, pushup, lateral, ohext]),
            WorkoutDay(id: "ppl-pull2", short: "Pull", title: "Pull (volume)", exercises: [pulldown, dbrow, facepull, hammer, abwheel]),
            WorkoutDay(id: "ppl-legs2", short: "Legs", title: "Legs (volume)", exercises: [goblet, hipthrust, lunge, legcurl, calf]),
        ],
        symbol: "bolt.fill", colors: [Color(hex: 0xFFB020), Color(hex: 0xFF5E3A)])

    static let minimal2 = TrainingPlan(
        id: "minimal2", name: "2-Day Minimalist", blurb: "Two short full-body sessions. Keeps your strength when life is busy.",
        weekdays: [3, 6],
        days: [
            WorkoutDay(id: "min-a", short: "Day A", title: "Full Body A", exercises: [squat, bench, row, plank]),
            WorkoutDay(id: "min-b", short: "Day B", title: "Full Body B", exercises: [rdl, ohp, pullup, hang]),
        ],
        symbol: "leaf.fill", colors: [Color(hex: 0x22C3EE), Color(hex: 0x3B82F6)])

    static let all: [TrainingPlan] = [split5, upperLower4, fullBody3, ppl6, minimal2]

    static func plan(_ id: String) -> TrainingPlan? { all.first { $0.id == id } }

    /// The plan you're on; "Custom" when the program has been edited away from every template.
    static var currentID: String {
        let stored = plan(UserDefaults.standard.string(forKey: currentKey) ?? split5.id)
        // A program that came from a backup can be a plan too, without anyone having picked it on this phone.
        return ([stored].compactMap { $0 } + all).first { sameDays($0.days, Program.days) }?.id ?? "custom"
    }

    static var currentName: String { plan(currentID)?.name ?? "Custom plan" }

    private static func sameDays(_ a: [WorkoutDay], _ b: [WorkoutDay]) -> Bool {
        a.map { $0.exercises.map(\.id) } == b.map { $0.exercises.map(\.id) }
    }

    static var hasBackup: Bool { UserDefaults.standard.data(forKey: backupKey) != nil }

    /// Keeps the program and training days there are now, for "Switch back to my previous plan".
    static func keepForSwitchingBack() {
        let d = UserDefaults.standard
        if let data = try? JSONEncoder().encode(ProgramStore.shared.days) { d.set(data, forKey: backupKey) }
        d.set(d.string(forKey: "trainingDays") ?? "2,3,4,5,6", forKey: backupDaysKey)
        d.set(d.string(forKey: currentKey) ?? split5.id, forKey: backupPlanKey)
    }

    /// Switches the program and training days. The old program is kept so you can switch back.
    static func apply(_ plan: TrainingPlan) {
        let d = UserDefaults.standard
        keepForSwitchingBack()
        ProgramStore.shared.days = plan.days
        d.set(plan.weekdays.map(String.init).joined(separator: ","), forKey: "trainingDays")
        d.set(plan.id, forKey: currentKey)
        startFresh(ProgramStore.shared.days)
    }

    /// Puts a plan in place without keeping the old program to switch back to (first-time setup).
    static func choose(_ plan: TrainingPlan) {
        let d = UserDefaults.standard
        ProgramStore.shared.days = plan.days
        d.set(plan.weekdays.map(String.init).joined(separator: ","), forKey: "trainingDays")
        d.set(plan.id, forKey: currentKey)
        startFresh(ProgramStore.shared.days)
    }

    /// The Workout tab shows the new plan's first day (instead of a day that no longer exists).
    private static func startFresh(_ days: [WorkoutDay]) {
        let d = UserDefaults.standard
        if let first = days.first { d.set(first.id, forKey: "selectedDayID") }
        d.removeObject(forKey: "dayPickedOn")
    }

    /// Goes back to the program you had before the last switch.
    static func restoreBackup() {
        let d = UserDefaults.standard
        guard let data = d.data(forKey: backupKey),
              let days = try? JSONDecoder().decode([WorkoutDay].self, from: data), !days.isEmpty else { return }
        ProgramStore.shared.days = days
        if let t = d.string(forKey: backupDaysKey) { d.set(t, forKey: "trainingDays") }
        if let p = d.string(forKey: backupPlanKey) { d.set(p, forKey: currentKey) }
        d.removeObject(forKey: backupKey)
        startFresh(days)
    }
}

/// Facts sent to Claude so it can pick a plan.
struct PlanContext {
    var goalWeight: Double?
    var bodyWeight: Double?
    var height: Double? = nil
    var workoutsLast4Weeks: Int
    var avgMinutes: Double
    var trainingDaysSet: Int
    var missedLast4Weeks: Int

    var prompt: String {
        let plans = PlanLibrary.all.map { "- \($0.id): \($0.name), \($0.perWeek) days a week. \($0.blurb)" }.joined(separator: "\n")
        return """
        You're a strength coach. Pick the best training plan for this lifter from the list.

        Lifter:
        - Body weight: \(bodyWeight.map { "\(Int($0)) lb" } ?? "unknown")
        - Goal weight: \(goalWeight.map { "\(Int($0)) lb" } ?? "not set")
        - Height: \(height.map { "\(Int($0.rounded())) inches" } ?? "unknown")
        - Training days set per week: \(trainingDaysSet)
        - Workouts finished in the last 4 weeks: \(workoutsLast4Weeks)
        - Training days missed in the last 4 weeks: \(missedLast4Weeks)
        - Average workout length: \(avgMinutes > 0 ? "\(Int(avgMinutes)) min" : "unknown")
        - Current plan: \(PlanLibrary.currentName)

        Plans:
        \(plans)

        Be realistic: if they miss a lot of days, suggest fewer days a week. Reply with only JSON:
        {"plan": "<plan id>", "why": "<two short, friendly sentences, plain words>"}
        """
    }
}

struct PlanSuggestion: Equatable {
    let planID: String
    let why: String
}

enum PlanAdvisor {
    static func suggest(_ ctx: PlanContext) async throws -> PlanSuggestion {
        let text = try await NutritionService.askClaude(content: [["type": "text", "text": ctx.prompt]], maxTokens: 400, effort: .low)
        guard let data = NutritionService.json(in: text),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = obj["plan"] as? String, PlanLibrary.plan(id) != nil else {
            throw NutritionError.unreadable
        }
        return PlanSuggestion(planID: id, why: (obj["why"] as? String) ?? "")
    }
}

// MARK: - Switch plan sheet

struct PlanPickerSheet: View {
    let context: PlanContext
    @Environment(\.dismiss) private var dismiss
    @State private var suggestion: PlanSuggestion?
    @State private var asking = false
    @State private var error: String?
    @State private var confirm: TrainingPlan?
    @State private var currentID = PlanLibrary.currentID
    @State private var canUndo = PlanLibrary.hasBackup
    var autoAsk = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    aiCard
                    SectionTitle("Plans")
                    ForEach(Array(PlanLibrary.all.enumerated()), id: \.element.id) { i, plan in
                        planCard(plan)
                            .staggeredAppear(i + 1)
                    }
                    if canUndo {
                        Button {
                            PlanLibrary.restoreBackup()
                            currentID = PlanLibrary.currentID
                            canUndo = false
                        } label: {
                            CenteredLabel("Switch back to my previous plan", systemImage: "arrow.uturn.backward")
                        }
                        .buttonStyle(SecondaryButtonStyle(height: 46))
                    }
                    Text("Switching keeps all your history, weights and PRs. Lifts shared between plans pick up where you left off. You can still edit any plan in Profile → Edit program.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                }
                .padding()
            }
            .background(Design.canvas.ignoresSafeArea())
            .navigationTitle("Training plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .confirmationDialog("Switch to \(confirm?.name ?? "")?", isPresented: Binding(
                get: { confirm != nil }, set: { if !$0 { confirm = nil } }), titleVisibility: .visible) {
                Button("Switch plan") {
                    if let p = confirm {
                        PlanLibrary.apply(p)
                        currentID = p.id
                        canUndo = true
                    }
                    confirm = nil
                }
            } message: {
                Text("Your training days change to \(confirm?.weekdayText ?? ""). History stays.")
            }
            .task { if autoAsk && suggestion == nil { await ask() } }
            .sensoryFeedback(.success, trigger: currentID)
        }
    }

    private var aiCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(.white.opacity(0.2), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text("Let AI pick for you").font(.headline).foregroundStyle(.white)
                Spacer()
            }
            if let s = suggestion, let p = PlanLibrary.plan(s.planID) {
                Text(p.name).font(.title3.bold()).foregroundStyle(.white)
                Text(s.why).font(.subheadline).foregroundStyle(.white.opacity(0.9))
                if p.id != currentID {
                    Button { confirm = p } label: {
                        Text("Use this plan").font(.subheadline.bold()).frame(maxWidth: .infinity).frame(height: 40)
                            .background(.white, in: Capsule())
                            .foregroundStyle(Color(hex: 0x5B4BDB))
                    }
                    .buttonStyle(PressableStyle())
                } else {
                    Label("You're already on it", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.bold()).foregroundStyle(.white)
                }
            } else {
                Text("Claude looks at your goal, body weight and how often you've trained lately, then picks the plan that fits.")
                    .font(.subheadline).foregroundStyle(.white.opacity(0.9))
                Button { Task { await ask() } } label: {
                    HStack(spacing: 8) {
                        if asking { ProgressView().tint(Color(hex: 0x5B4BDB)) }
                        Text(asking ? "Thinking…" : "Suggest a plan").font(.subheadline.bold())
                    }
                    .frame(maxWidth: .infinity).frame(height: 40)
                    .background(.white, in: Capsule())
                    .foregroundStyle(Color(hex: 0x5B4BDB))
                }
                .buttonStyle(PressableStyle())
                .disabled(asking)
            }
            if let error {
                Text(error).font(.caption).foregroundStyle(.white.opacity(0.9))
            }
        }
        .padding(18)
        .background(LinearGradient(colors: [Color(hex: 0x6D5DF6), Color(hex: 0x3B82F6)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: Design.cardCorner, style: .continuous))
        .staggeredAppear(0)
    }

    private func planCard(_ plan: TrainingPlan) -> some View {
        let current = plan.id == currentID
        let suggested = suggestion?.planID == plan.id
        return Button { if !current { confirm = plan } } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Image(systemName: plan.symbol)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(LinearGradient(colors: plan.colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(plan.name).font(.headline).foregroundStyle(.primary)
                        Text("\(plan.perWeek) days · \(plan.weekdayText)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 6)
                    if current {
                        Text("Current").font(.caption.bold()).foregroundStyle(.green)
                            .padding(.horizontal, 9).padding(.vertical, 4)
                            .background(Color.green.opacity(0.15), in: Capsule())
                    } else if suggested {
                        Label("AI pick", systemImage: "sparkles").font(.caption.bold()).foregroundStyle(.purple)
                            .padding(.horizontal, 9).padding(.vertical, 4)
                            .background(Color.purple.opacity(0.15), in: Capsule())
                    }
                }
                Text(plan.blurb).font(.subheadline).foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                FlowLayout(spacing: 6) {
                    ForEach(plan.days) { d in
                        Text(d.short)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(plan.colors[0].opacity(0.15), in: Capsule())
                            .foregroundStyle(plan.colors[0])
                    }
                }
            }
            .card()
            .overlay(
                RoundedRectangle(cornerRadius: Design.cardCorner, style: .continuous)
                    .strokeBorder(current ? Color.green.opacity(0.6) : suggested ? Color.purple.opacity(0.6) : .clear, lineWidth: 2)
            )
        }
        .buttonStyle(PressableStyle(scale: 0.98))
    }

    private func ask() async {
        asking = true
        error = nil
        defer { asking = false }
        do {
            let s = try await PlanAdvisor.suggest(context)
            withAnimation(Design.spring) { suggestion = s }
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't get a suggestion. Try again."
        }
    }
}
