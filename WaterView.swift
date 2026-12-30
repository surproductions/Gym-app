import SwiftUI
import SwiftData
import UserNotifications
import UIKit

// MARK: - Settings and math

enum WaterSettings {
    static let unitKey = "waterInML"
    static let remindersKey = "waterRemindersOn"
    static let startKey = "waterStartMinutes"
    static let endKey = "waterEndMinutes"
    static let intervalKey = "waterIntervalMinutes"

    static var inML: Bool { UserDefaults.standard.bool(forKey: unitKey) }
    static var remindersOn: Bool { UserDefaults.standard.bool(forKey: remindersKey) }
    static var start: Int { UserDefaults.standard.object(forKey: startKey) as? Int ?? 8 * 60 }
    static var end: Int { UserDefaults.standard.object(forKey: endKey) as? Int ?? 22 * 60 }
    static var interval: Int { max(60, UserDefaults.standard.object(forKey: intervalKey) as? Int ?? 90) }
}

enum Goals {
    static var trainingDays: Set<Int> {
        Set((UserDefaults.standard.string(forKey: "trainingDays") ?? "2,3,4,5,6").split(separator: ",").compactMap { Int($0) })
    }

    static func isTrainingDay(_ date: Date) -> Bool {
        trainingDays.contains(Calendar.current.component(.weekday, from: date))
    }

    /// Ounces: the person's own goal, or about half their body weight in oz, plus 16 oz on gym days.
    static func waterGoal(person: Person?, bodyWeight: Double?, on date: Date = .now) -> Double {
        if let g = person?.waterGoal, g > 0 { return g }
        let base = ((bodyWeight ?? 140) / 2 / 2).rounded() * 2
        return base + (isTrainingDay(date) ? 16 : 0)
    }

    static func ounces(on date: Date, _ water: [WaterEntry]) -> Double {
        water.filter { Calendar.current.isDate($0.date, inSameDayAs: date) }.reduce(0) { $0 + $1.ounces }
    }

    /// Whether a day's eating meets the calorie goal: close to it or above when gaining or holding weight. When losing
    /// weight the goal is a limit, so it's met by staying near it: not over, and not by barely eating (or logging).
    static func caloriesMet(_ kcal: Double, target: Double, losing: Bool) -> Bool {
        losing ? kcal >= target * 0.75 && kcal <= target * 1.05 : kcal >= target * 0.95
    }

    /// The goal weight is below today's.
    static func isLosing(goal: Double?, bodyWeight: Double?) -> Bool {
        guard let goal, let bodyWeight else { return false }
        return goal < bodyWeight - 1
    }

    /// Days in a row the check passes, counting back from today (today counts only once it's met).
    static func streak(_ met: (Date) -> Bool, skip: (Date) -> Bool = { _ in false }) -> Int {
        let cal = Calendar.current
        var day = cal.startOfDay(for: .now)
        var count = 0
        if met(day) { count = 1 }
        for _ in 0..<365 {
            day = cal.day(-1, from: day)
            if skip(day) { continue }
            if met(day) { count += 1 } else { break }
        }
        return count
    }
}

// MARK: - Water card (Food tab)

struct WaterCard: View {
    let person: Person
    let water: [WaterEntry]
    let bodyWeight: Double?
    @Environment(\.modelContext) private var context
    @AppStorage(WaterSettings.unitKey) private var inML = false
    @State private var showCustom = false
    @State private var cardWidth: CGFloat = 0

    /// Centers the ring over the first quick-add button (the cup), so the check and the cup line up.
    private var ringInset: CGFloat {
        guard cardWidth > 0 else { return 0 }
        let column = (cardWidth - 3 * 8) / 4
        return max(0, (column - 64) / 2)
    }

    private var today: [WaterEntry] {
        _ = DayClock.shared.day   // empties on a new day
        return water.filter { Calendar.current.isDateInToday($0.date) }
    }
    private var total: Double { today.reduce(0) { $0 + $1.ounces } }
    private var goal: Double { Goals.waterGoal(person: person, bodyWeight: bodyWeight) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 16) {
                ZStack {
                    Circle().stroke(Color.cyan.opacity(0.2), lineWidth: 10)
                    Circle()
                        .trim(from: 0, to: min(1, total / max(goal, 1)))
                        .stroke(Color.cyan, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.spring(response: 0.6, dampingFraction: 0.85), value: total)
                    // Fitted to a fixed box so the drop sits in the exact middle of the ring.
                    SymbolBox(name: total >= goal ? "checkmark" : "drop.fill", size: 22, weight: .bold)
                        .foregroundStyle(.cyan)
                        .contentTransition(.symbolEffect(.replace))
                }
                .frame(width: 64, height: 64)
                .padding(.leading, ringInset)

                VStack(alignment: .leading, spacing: 2) {
                    Text("WATER").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                    Text(WaterShared.format(total, ml: inML))
                        .font(.title2.bold().monospacedDigit())
                        .contentTransition(.numericText(value: total))
                        .animation(.snappy, value: total)
                    Text(total >= goal ? "Goal hit ✓" : "of \(WaterShared.format(goal, ml: inML)) · \(WaterShared.format(goal - total, ml: inML)) to go")
                        .font(.caption)
                        .foregroundStyle(total >= goal ? Color.green : Color.secondary)
                }
                Spacer()
                if let last = today.max(by: { $0.date < $1.date }) {
                    Button {
                        context.delete(last)
                    } label: {
                        Image(systemName: "arrow.uturn.backward.circle")
                            .font(.title2)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Undo last water")
                }
            }

            HStack(spacing: 8) {
                addButton(inML ? "250 ml" : "8 oz", icon: "cup.and.saucer.fill") {
                    add(inML ? 250 / WaterShared.mlPerOz : 8)
                }
                addButton(inML ? "500 ml" : "16.9 oz", icon: "waterbottle.fill") {
                    add(inML ? 500 / WaterShared.mlPerOz : 16.9)
                }
                addButton(inML ? "1 L" : "32 oz", icon: "drop.fill") {
                    add(inML ? 1000 / WaterShared.mlPerOz : 32)
                }
                addButton("Custom", icon: "plus") { showCustom = true }
                    .accessibilityLabel("Add a custom amount")
            }
        }
        .padding(.vertical, 4)
        .background {
            GeometryReader { g in
                Color.clear
                    .onAppear { cardWidth = g.size.width }
                    // Only real width changes (rotation, split view): never a feedback loop with the ring's padding.
                    .onChange(of: g.size.width) { _, w in if abs(w - cardWidth) > 1 { cardWidth = w } }
            }
        }
        .sheet(isPresented: $showCustom) {
            CustomWaterSheet(inML: inML) { oz in add(oz) }
                .presentationDetents([.height(240)])
        }
    }

    /// Every icon (cup, bottle, drop, plus) is fitted into the same box and centered, so the icons sit in the
    /// middle of their buttons and the labels line up.
    private func addButton(_ label: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                SymbolBox(name: icon, size: 20)
                    .frame(maxWidth: .infinity)
                Text(label)
                    .font(.caption2.bold())
                    .foregroundStyle(Color.primary)   // Light blue on pale blue can't be read this small.
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .foregroundStyle(.cyan)
            .background(Color.cyan.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressableStyle())
    }

    private func add(_ oz: Double) {
        context.insert(WaterEntry(personID: person.id, ounces: oz))
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}

struct CustomWaterSheet: View {
    let inML: Bool
    let onAdd: (Double) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var amount = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                HStack(spacing: 12) {
                    IconBadge(systemName: "drop.fill", tint: .cyan, size: 30)
                    TextField(inML ? "Amount in ml" : "Amount in oz", text: $amount)
                        .keyboardType(.decimalPad)
                        .focused($focused)
                    Text(inML ? "ml" : "oz").foregroundStyle(.secondary)
                }
            }
            .menuPage("Add water")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        if let v = Typed.number(amount), v > 0 {
                            onAdd(inML ? v / WaterShared.mlPerOz : v)
                        }
                        hideKeyboard()
                        dismiss()
                    }
                    .bold()
                }
            }
            .onAppear { focused = true }
        }
    }
}

// MARK: - Today's goals + streaks

struct GoalsCard: View {
    let person: Person
    let water: [WaterEntry]
    let foods: [FoodEntry]
    let sessions: [Session]
    let bodyWeight: Double?
    let calorieTarget: Double
    let proteinTarget: Double
    @AppStorage(WaterSettings.unitKey) private var inML = false
    @AppStorage("trainingDays") private var trainingDaysRaw = "2,3,4,5,6"

    private func kcal(_ d: Date) -> Double {
        foods.filter { Calendar.current.isDate($0.date, inSameDayAs: d) }.reduce(0) { $0 + $1.calories }
    }
    private func caloriesMet(_ d: Date) -> Bool {
        Goals.caloriesMet(kcal(d), target: calorieTarget, losing: Goals.isLosing(goal: person.goalWeight, bodyWeight: bodyWeight))
    }
    private func protein(_ d: Date) -> Double {
        foods.filter { Calendar.current.isDate($0.date, inSameDayAs: d) }.reduce(0) { $0 + $1.protein }
    }
    private func trained(_ d: Date) -> Bool {
        sessions.contains { $0.isFinished && Calendar.current.isDate($0.startedAt, inSameDayAs: d) }
    }
    private func waterMet(_ d: Date) -> Bool {
        Goals.ounces(on: d, water) >= Goals.waterGoal(person: person, bodyWeight: bodyWeight, on: d)
    }

    private struct GoalRow: Identifiable {
        let title: String
        let icon: String
        let color: Color
        let done: Bool
        let detail: String
        let streak: Int
        var id: String { title }
    }

    private func rows(today: Date) -> [GoalRow] {
        var out = [
            GoalRow(title: "Water", icon: "drop.fill", color: .cyan, done: waterMet(today),
                    detail: "\(WaterShared.format(Goals.ounces(on: today, water), ml: inML)) of \(WaterShared.format(Goals.waterGoal(person: person, bodyWeight: bodyWeight), ml: inML))",
                    streak: Goals.streak(waterMet)),
            GoalRow(title: "Protein", icon: "bolt.heart.fill", color: .red, done: protein(today) >= proteinTarget,
                    detail: "\(Int(protein(today))) of \(Int(proteinTarget)) g",
                    streak: Goals.streak { protein($0) >= proteinTarget }),
            GoalRow(title: "Calories", icon: "flame.fill", color: .orange, done: caloriesMet(today),
                    detail: "\(Int(kcal(today))) of \(Int(calorieTarget)) kcal",
                    streak: Goals.streak(caloriesMet)),
        ]
        if Goals.isTrainingDay(today) || trained(today) {
            out.append(GoalRow(title: "Workout", icon: "dumbbell.fill", color: .green, done: trained(today),
                               detail: trained(today) ? "Done" : "Training day",
                               streak: Goals.streak(trained, skip: { !Goals.isTrainingDay($0) && !trained($0) })))
        }
        return out
    }

    var body: some View {
        let _ = DayClock.shared.day   // redraws on a new day
        let list = rows(today: .now)
        let doneCount = list.filter(\.done).count
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("Today").font(.headline)
                Text("· \(doneCount) of \(list.count) completed")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText(value: Double(doneCount)))
                    .animation(.snappy, value: doneCount)
                Spacer()
            }
            ProgressCapsule(value: Double(doneCount) / Double(max(1, list.count)), tint: .green, height: 6)
            ForEach(Array(list.enumerated()), id: \.element.id) { i, r in
                row(r).staggeredAppear(i)
            }
        }
        .padding(.vertical, 4)
        .id(trainingDaysRaw)
    }

    /// Icon tile, name and progress, streak, then a check on the right.
    private func row(_ r: GoalRow) -> some View {
        HStack(spacing: 12) {
            SymbolBox(name: r.icon, size: 16)
                .foregroundStyle(r.color)
                .frame(width: 36, height: 36)
                .background(r.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(r.title).font(.subheadline.weight(.semibold))
                Text(r.detail).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if r.streak > 1 {
                Text("🔥\(r.streak)")
                    .font(.caption.bold().monospacedDigit())
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.orange.opacity(0.12), in: Capsule())
                    .accessibilityLabel("\(r.streak) day streak")
            }
            Image(systemName: r.done ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(r.done ? Color.green : Color(.tertiaryLabel))
                .contentTransition(.symbolEffect(.replace))
                .animation(.snappy, value: r.done)
                .accessibilityLabel(r.done ? "\(r.title) done" : "\(r.title) not done yet")
        }
    }
}

// MARK: - Water settings (inside Food settings)

struct WaterSettingsSection: View {
    @Bindable var person: Person
    let suggestedOz: Double
    @AppStorage(WaterSettings.unitKey) private var inML = false
    @AppStorage(WaterSettings.remindersKey) private var remindersOn = false
    @AppStorage(WaterSettings.startKey) private var start = 8 * 60
    @AppStorage(WaterSettings.endKey) private var end = 22 * 60
    @AppStorage(WaterSettings.intervalKey) private var interval = 90
    @State private var goalText = ""
    @FocusState private var focused: Bool

    var body: some View {
        Section {
            SegmentedPills(options: [PillOption(value: false, label: "oz"), PillOption(value: true, label: "ml")],
                           selection: $inML, label: "Units")
            HStack {
                MenuLabel("Daily goal", icon: "drop.fill", tint: .cyan)
                Spacer()
                TextField(inML ? "\(Int(suggestedOz * WaterShared.mlPerOz))" : "\(Int(suggestedOz))", text: $goalText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 80)
                    .focused($focused)
                    .onChange(of: goalText) { _, v in
                        // Blank or 0 goes back to the suggestion.
                        person.waterGoal = Typed.number(v).flatMap { $0 > 0 ? (inML ? $0 / WaterShared.mlPerOz : $0) : nil }
                    }
                Text(inML ? "ml" : "oz").foregroundStyle(.secondary)
                if focused {
                    Button("Done") { focused = false; hideKeyboard() }.buttonStyle(ChipButtonStyle(filled: true))
                }
            }
            Toggle(isOn: $remindersOn) { MenuLabel("Water reminders", "Only when you're behind", icon: "bell.fill", tint: .orange) }
            if remindersOn {
                DatePicker(selection: minutesBinding($start), displayedComponents: .hourAndMinute) {
                    MenuLabel("From", icon: "sunrise.fill", tint: .orange)
                }
                DatePicker(selection: minutesBinding($end), displayedComponents: .hourAndMinute) {
                    MenuLabel("Until", icon: "moon.fill", tint: .orange)
                }
                Picker(selection: $interval) {
                    Text("1 hour").tag(60)
                    Text("1½ hours").tag(90)
                    Text("2 hours").tag(120)
                    Text("3 hours").tag(180)
                } label: {
                    MenuLabel("Every", icon: "repeat", tint: .orange)
                }
            }
        } header: {
            Text("Water")
        } footer: {
            Text("Leave the goal blank to use the suggested one, from your body weight and training days.")
        }
        .onAppear {
            if !focused { showGoal() }   // each row, when it comes up again
        }
        // The goal typed in one unit reads as that many of the other otherwise.
        .onChange(of: inML) { _, _ in showGoal() }
        .onChange(of: remindersOn) { _, on in
            if on { Task { if !(await Reminders.requestPermission()) { remindersOn = false } } }
        }
    }

    private func showGoal() { goalText = Self.goalText(person.waterGoal, ml: inML) }

    /// The goal as typed text. Ounces of water, not a weight: kilograms being on mustn't change it.
    static func goalText(_ oz: Double?, ml: Bool) -> String {
        oz.map { ml ? "\(Int(($0 * WaterShared.mlPerOz).rounded()))" : formatNumber(($0 * 10).rounded() / 10) } ?? ""
    }

    private func minutesBinding(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding(
            get: { Calendar.current.date(bySettingHour: minutes.wrappedValue / 60, minute: minutes.wrappedValue % 60, second: 0, of: .now) ?? .now },
            set: {
                let c = Calendar.current.dateComponents([.hour, .minute], from: $0)
                minutes.wrappedValue = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            })
    }
}

// MARK: - Water reminders, post-workout nudge, weekly recap

enum WaterReminders {
    private static let prefix = "water-"
    static let postWorkoutID = "water-post-workout"

    /// Today: only slots where you'd be behind pace given what you've drunk so far. Next 2 days: every slot.
    /// Rescheduled every time water is logged or the app opens, so the messages stay current.
    static func reschedule(todayOz: Double, goalOz: Double, room: Int) {
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { pending in
            let ids = pending.map(\.identifier).filter { $0.hasPrefix(prefix) && $0 != postWorkoutID }
            center.removePendingNotificationRequests(withIdentifiers: ids)
            guard WaterSettings.remindersOn else { return }

            var room = room
            let ml = WaterSettings.inML
            for slot in slots(start: WaterSettings.start, end: WaterSettings.end, interval: WaterSettings.interval) {
                if slot.today && (todayOz >= goalOz || todayOz >= goalOz * slot.share) { continue }   // on pace for this slot
                guard room > 0 else { break }
                room -= 1

                let content = UNMutableNotificationContent()
                content.title = "💧 Time for water"
                content.body = slot.today && Calendar.current.isDateInToday(slot.date)
                    ? "You're at \(WaterShared.format(todayOz, ml: ml)) of \(WaterShared.format(goalOz, ml: ml)). Grab a glass."
                    : ["Grab a glass of water.", "Hydration check: drink a glass now.", "Water helps you recover. Have some."].randomElement()!
                content.sound = .default
                center.add(UNNotificationRequest(identifier: "\(prefix)\(Int(slot.date.timeIntervalSince1970))", content: content,
                                                 trigger: UNCalendarNotificationTrigger.once(at: slot.date)))
            }
        }
    }

    /// How many fit. iOS keeps 64 notifications waiting, the ones that come first, and forgets the rest: with everything
    /// switched on, that was the last week of gym reminders and "Haven't seen you in a while".
    static func room(gymDays: Int, reminders: Bool, smart: Bool) -> Int {
        // The gym's own, and one each for the rest timer, the three about an open workout, after a workout and the recap.
        Reminders.most - 6 - (reminders ? gymDays * Reminders.windowDays / 7 + 1 : 0)
            - (smart ? gymDays * SmartReminders.windowDays / 7 : 0)
    }

    /// When to remind over the next three days, whether it's for today's goal, and how much of it should be in by then
    /// (0 to 1). Times are in minutes after midnight. An end at or before the start is on the next day: "until 12 AM" is
    /// midnight tonight.
    static func slots(start: Int, end: Int, interval: Int, now: Date = .now) -> [(date: Date, today: Bool, share: Double)] {
        let cal = Calendar.current
        let end = end > start ? end : end + 24 * 60, interval = max(15, interval)
        var out: [(date: Date, today: Bool, share: Double)] = []
        // From yesterday: after midnight, last night's range may still be going.
        for offset in -1..<3 {
            var minute = start + interval
            while minute <= end {
                defer { minute += interval }
                // By the clock: minutes counted from midnight are an hour off on the day the clocks change.
                let day = cal.day(offset + minute / (24 * 60), from: now)
                guard let fire = cal.date(bySettingHour: minute / 60 % 24, minute: minute % 60, second: 0, of: day),
                      fire > now else { continue }
                out.append((fire, offset == 0, Double(minute - start) / Double(end - start)))
            }
        }
        return out
    }

    static func postWorkout() {
        guard WaterSettings.remindersOn else { return }
        let content = UNMutableNotificationContent()
        content.title = "Great workout 💪"
        content.body = "Drink about \(WaterSettings.inML ? "500 ml" : "16 oz") of water to help you recover."
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(
            identifier: postWorkoutID, content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 20 * 60, repeats: false)))
    }
}

enum WeeklyRecap {
    static let id = "weekly-recap"

    /// The week the next recap (Sunday, 7 PM) is about: the one with that Sunday's Thursday in it. Weeks that start on a
    /// Monday end that evening. The ones that start on a Sunday, like in the US, ended the night before: the week the day
    /// is in has only just begun, and a recap of that said "0 workouts".
    static func week(for now: Date = .now, calendar cal: Calendar = .current) -> DateInterval? {
        guard let recap = cal.nextDate(after: now, matching: DateComponents(hour: 19, weekday: 1), matchingPolicy: .nextTime),
              let thursday = cal.date(byAdding: .day, value: -3, to: recap) else { return nil }
        return cal.dateInterval(of: .weekOfYear, for: thursday)
    }

    /// Sunday 7 PM summary of the week (rebuilt every time the app syncs).
    static func schedule(workouts: Int, target: Int, waterDays: Int, proteinDays: Int, weightChange: Double?, prs: Int) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        guard UserDefaults.standard.bool(forKey: "remindersOn") || WaterSettings.remindersOn else { return }
        var comps = DateComponents()
        comps.weekday = 1
        comps.hour = 19
        let content = UNMutableNotificationContent()
        content.title = "Your week in Gym Log"
        var parts = ["\(workouts)/\(target) workouts", "water goal \(waterDays)/7 days", "protein \(proteinDays)/7 days"]
        if prs > 0 { parts.append("\(prs) PR\(prs == 1 ? "" : "s") 🏆") }
        if let w = weightChange, abs(w) >= 0.1 { parts.append("weight \(w > 0 ? "+" : "−")\(String(format: "%.1f", Units.show(abs(w)))) \(Units.unit)") }
        let friends = UserDefaults.standard.dictionaryRepresentation().keys.contains { $0.hasPrefix("friends-me-") }
        content.body = parts.joined(separator: " · ") + ". Open the app for your AI check-in"
            + (friends ? " and see who won the week with your friends." : ".")
        content.sound = .default
        center.add(UNNotificationRequest(identifier: id, content: content,
                                         trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
    }
}
