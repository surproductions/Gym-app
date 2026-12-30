import HealthKit
import Observation
import SwiftUI

/// A walk, run or other workout from Apple Health (or logged here, which saves it to Health).
struct CardioItem: Codable, Identifiable, Hashable {
    var id: UUID
    var kind: String
    var start: Date
    var minutes: Int
    var miles: Double?
    var kcal: Double?

    var icon: String {
        switch kind {
        case "Run": "figure.run"
        case "Walk": "figure.walk"
        case "Hike": "figure.hiking"
        case "Bike": "figure.outdoor.cycle"
        case "Strength": "dumbbell.fill"
        case "HIIT": "figure.highintensity.intervaltraining"
        case "Yoga": "figure.yoga"
        case "Swim": "figure.pool.swim"
        case "Elliptical": "figure.elliptical"
        case "Stairs": "figure.stair.stepper"
        case "Rowing": "figure.rower"
        case "Core": "figure.core.training"
        case "Pilates": "figure.pilates"
        case "Dance": "figure.dance"
        case "Basketball": "figure.basketball"
        case "Soccer": "figure.soccer"
        case "Tennis": "figure.tennis"
        default: "figure.mixed.cardio"
        }
    }

    var summary: String {
        var parts = ["\(minutes) min"]
        if let m = miles, m > 0 { parts.append(String(format: "%.2f", Units.showDistance(m)) + " " + Units.distance) }
        if let k = kcal, k > 0 { parts.append("\(Int(k)) kcal") }
        return parts.joined(separator: " · ")
    }
}

enum HealthSettings {
    static let onKey = "healthOn"
    static let eatBackKey = "healthEatBack"
    static let saveGymKey = "healthSaveGym"
    static let historyKey = "healthHistory"
    /// The person whose phone this is (Health data is theirs, not everyone's on a shared phone).
    static let personKey = "healthPersonID"

    static var on: Bool { UserDefaults.standard.bool(forKey: onKey) }
    static var eatBack: Bool { UserDefaults.standard.bool(forKey: eatBackKey) }
    static var saveGym: Bool { UserDefaults.standard.object(forKey: saveGymKey) as? Bool ?? true }
    static var showHistory: Bool { UserDefaults.standard.object(forKey: historyKey) as? Bool ?? true }

    /// Whether Apple Health workouts belong on this person's calendar.
    static func historyApplies(to personID: UUID) -> Bool {
        guard on, showHistory else { return false }
        let owner = UserDefaults.standard.string(forKey: personKey) ?? ""
        return owner.isEmpty || owner == personID.uuidString
    }
}

@Observable
@MainActor
final class HealthStore {
    static let shared = HealthStore()

    let store = HKHealthStore()
    /// Active calories burned today (everything Apple Health counted: walking around, workouts, the Watch).
    var activeKcalToday: Double = 0
    /// The day that number is for.
    @ObservationIgnored private var activeDay: Date?
    /// Active calories for each day of about the last 6 months, by start of day (for the calorie balance).
    var activeKcalByDay: [Date: Double] = [:]
    /// Walks, runs and other workouts from the last 14 days, newest first.
    var recent: [CardioItem] = []
    /// Every workout in Apple Health (Apple Watch and other apps), all time, minus the ones Gym Log saved itself.
    var history: [CardioItem] = []
    /// `history` grouped by the start of each day.
    var historyByDay: [Date: [CardioItem]] = [:]
    var lastError: String?

    var available: Bool { HKHealthStore.isHealthDataAvailable() }

    private let energy = HKQuantityType(.activeEnergyBurned)
    private let distance = HKQuantityType(.distanceWalkingRunning)
    private let cycling = HKQuantityType(.distanceCycling)

    var today: [CardioItem] { recent.filter { Calendar.current.isDateInToday($0.start) } }

    func requestAccess() async -> Bool {
        guard available else { return false }
        do {
            try await store.requestAuthorization(
                toShare: [HKObjectType.workoutType(), energy, distance],
                read: [HKObjectType.workoutType(), energy, distance, cycling, HKQuantityType(.stepCount)])
            UserDefaults.standard.set(true, forKey: HealthSettings.onKey)
            if (UserDefaults.standard.string(forKey: HealthSettings.personKey) ?? "").isEmpty {
                UserDefaults.standard.set(UserDefaults.standard.string(forKey: "activePersonID") ?? "", forKey: HealthSettings.personKey)
            }
            await refresh()
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    func refresh() async {
        guard available, HealthSettings.on else { return }
        let cal = Calendar.current
        let startOfDay = cal.startOfDay(for: .now)

        let todayPredicate = HKQuery.predicateForSamples(withStart: startOfDay, end: .now)
        let sum = HKStatisticsQueryDescriptor(predicate: .quantitySample(type: energy, predicate: todayPredicate), options: .cumulativeSum)
        if let r = try? await sum.result(for: store) {
            activeKcalToday = r.sumQuantity()?.doubleValue(for: .kilocalorie()) ?? 0
            activeDay = startOfDay
        } else if activeDay != startOfDay {
            activeKcalToday = 0   // nothing recorded yet today: don't keep showing yesterday's
        }

        await loadDailyActive()

        let since = cal.day(-14, from: startOfDay)
        let query = HKSampleQueryDescriptor(
            predicates: [.workout(HKQuery.predicateForSamples(withStart: since, end: .now))],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)],
            limit: 60)
        if let workouts = try? await query.result(for: store) {
            recent = workouts.map(item(from:))
        }
        await loadHistory()
    }

    /// Active calories per day for the calorie balance (today included, so far).
    func loadDailyActive() async {
        guard available, HealthSettings.on else { activeKcalByDay = [:]; return }
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        let start = cal.day(-(CalorieBalance.sixMonths + 1), from: today)
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: energy, predicate: HKQuery.predicateForSamples(withStart: start, end: .now)),
            options: .cumulativeSum,
            anchorDate: start,
            intervalComponents: DateComponents(day: 1))
        guard let collection = try? await descriptor.result(for: store) else { return }
        var out: [Date: Double] = [:]
        collection.enumerateStatistics(from: start, to: .now) { stats, _ in
            if let kcal = stats.sumQuantity()?.doubleValue(for: .kilocalorie()) {
                out[cal.startOfDay(for: stats.startDate)] = kcal
            }
        }
        activeKcalByDay = out
    }

    /// Pulls every past workout from Apple Health for the calendar.
    func loadHistory() async {
        guard available, HealthSettings.on, HealthSettings.showHistory else {
            history = []
            historyByDay = [:]
            return
        }
        let query = HKSampleQueryDescriptor(
            predicates: [.workout()],
            sortDescriptors: [SortDescriptor(\.startDate)],
            limit: nil)
        guard let workouts = try? await query.result(for: store) else { return }
        // Skip Gym Log's own saves (phone and Watch); those sessions are already on the calendar.
        // (An app installed from a file can get another name from the tool that signs it.)
        let mine = ["com.surproductions.gymlog", Bundle.main.bundleIdentifier ?? "com.surproductions.gymlog"]
        let items = workouts
            .filter { w in !mine.contains { w.sourceRevision.source.bundleIdentifier.hasPrefix($0) } && w.duration >= 5 * 60 }
            .map(item(from:))
        let cal = Calendar.current
        history = items
        historyByDay = Dictionary(grouping: items) { cal.startOfDay(for: $0.start) }
    }

    private func item(from w: HKWorkout) -> CardioItem {
        let kind: String
        switch w.workoutActivityType {
        case .walking: kind = "Walk"
        case .running: kind = "Run"
        case .hiking: kind = "Hike"
        case .cycling: kind = "Bike"
        case .traditionalStrengthTraining, .functionalStrengthTraining: kind = "Strength"
        case .highIntensityIntervalTraining: kind = "HIIT"
        case .yoga: kind = "Yoga"
        case .swimming: kind = "Swim"
        case .elliptical: kind = "Elliptical"
        case .stairClimbing, .stairs: kind = "Stairs"
        case .rowing: kind = "Rowing"
        case .coreTraining: kind = "Core"
        case .pilates: kind = "Pilates"
        case .dance, .cardioDance, .socialDance: kind = "Dance"
        case .mixedCardio: kind = "Cardio"
        case .basketball: kind = "Basketball"
        case .soccer: kind = "Soccer"
        case .tennis: kind = "Tennis"
        default: kind = "Workout"
        }
        var kcal: Double?
        if let stats = w.statistics(for: energy), let q = stats.sumQuantity() {
            kcal = q.doubleValue(for: .kilocalorie())
        }
        var miles: Double?
        for type in [distance, cycling] where miles == nil {
            if let stats = w.statistics(for: type), let q = stats.sumQuantity() {
                miles = q.doubleValue(for: .mile())
            }
        }
        return CardioItem(id: w.uuid, kind: kind, start: w.startDate, minutes: Int(w.duration / 60), miles: miles, kcal: kcal)
    }

    /// Rough calories for a walk or run: MET × kg × hours (pace sets the MET when distance is known).
    static func estimateKcal(run: Bool, minutes: Int, miles: Double?, bodyWeightLb: Double?) -> Double {
        let kg = (bodyWeightLb ?? 150) * 0.4536
        let hours = Double(minutes) / 60
        var met = run ? 9.8 : 3.5
        if let miles, miles > 0, hours > 0 {
            let mph = miles / hours
            met = run ? max(6, mph * 1.65) : (mph < 2.5 ? 2.8 : mph < 3.5 ? 3.5 : mph < 4.2 ? 4.3 : 5.0)
        }
        return (met * kg * hours).rounded()
    }

    /// Saves a workout to Apple Health (walk, run or a Gym Log strength session).
    func save(kind: HKWorkoutActivityType, start: Date, end: Date, kcal: Double?, miles: Double?) async -> Bool {
        guard available else { return false }
        let config = HKWorkoutConfiguration()
        config.activityType = kind
        config.locationType = kind == .traditionalStrengthTraining ? .indoor : .outdoor
        let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: .local())
        do {
            try await builder.beginCollection(at: start)
            var samples: [HKSample] = []
            if let kcal, kcal > 0 {
                samples.append(HKQuantitySample(type: energy, quantity: HKQuantity(unit: .kilocalorie(), doubleValue: kcal), start: start, end: end))
            }
            if let miles, miles > 0 {
                samples.append(HKQuantitySample(type: distance, quantity: HKQuantity(unit: .mile(), doubleValue: miles), start: start, end: end))
            }
            if !samples.isEmpty { try await builder.addSamples(samples) }
            try await builder.endCollection(at: end)
            _ = try await builder.finishWorkout()
            await refresh()
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    /// Called when a gym workout is finished (skipped when the Watch already tracked it).
    func saveGymWorkout(start: Date, end: Date, bodyWeightLb: Double?) async {
        guard HealthSettings.on, HealthSettings.saveGym, end.timeIntervalSince(start) > 5 * 60 else { return }
        if let t = LiveHeart.shared.updated, Date.now.timeIntervalSince(t) < 15 * 60 { return }
        let kg = (bodyWeightLb ?? 150) * 0.4536
        let kcal = (5.0 * kg * end.timeIntervalSince(start) / 3600).rounded()
        _ = await save(kind: .traditionalStrengthTraining, start: start, end: end, kcal: kcal, miles: nil)
    }
}

// MARK: - Food tab: calories burned, walks and runs

struct ActivitySection: View {
    let bodyWeight: Double?
    @State private var health = HealthStore.shared
    @AppStorage(HealthSettings.onKey) private var healthOn = false
    @AppStorage(HealthSettings.eatBackKey) private var eatBack = false
    @State private var showLog = false
    @State private var denied = false

    var body: some View {
        Section {
            if !healthOn {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        IconBadge(systemName: "heart.fill", tint: .pink, size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Apple Health").font(.subheadline.weight(.semibold))
                            Text("See calories you burn, and log walks and runs.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Button {
                        Task { if !(await health.requestAccess()) { denied = true } }
                    } label: {
                        CenteredLabel("Connect Apple Health", systemImage: "heart.text.square.fill")
                    }
                    .buttonStyle(PrimaryButtonStyle(tint: .pink, height: 46))
                    .alert("Apple Health isn't available", isPresented: $denied) {
                        Button("OK", role: .cancel) {}
                    } message: {
                        Text("Allow Gym Log in the Health app under Profile → Apps → Gym Log.")
                    }
                }
                .padding(.vertical, 8)
            } else {
                HStack(spacing: 12) {
                    IconBadge(systemName: "flame.fill", tint: .orange, size: 40)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Burned today").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        (Text("\(Int(health.activeKcalToday))").font(.title2.bold().monospacedDigit())
                         + Text(" kcal").font(.subheadline.weight(.semibold)).foregroundColor(.secondary))
                    }
                    Spacer()
                }
                .padding(.vertical, 4)
                Toggle(isOn: $eatBack) { MenuLabel("Add it to my calorie goal", icon: "flame.fill", tint: .orange) }
                    .font(.subheadline)
                ForEach(health.today) { c in
                    Label {
                        HStack {
                            Text(c.kind).font(.subheadline.bold())
                            Spacer()
                            Text(c.summary).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    } icon: {
                        IconBadge(systemName: c.icon, tint: .green, size: 30)
                    }
                }
                Button {
                    showLog = true
                } label: {
                    Label("Log a walk or run", systemImage: "figure.walk")
                }
                .sheet(isPresented: $showLog) { LogCardioSheet(bodyWeight: bodyWeight) }
            }
        } header: {
            Text("Activity")
        } footer: {
            if healthOn {
                Text(eatBack
                     ? "Your calorie goal goes up by what you burn (active calories from Apple Health)."
                     : "Walks and runs you log here are saved to Apple Health. Ones from the Watch or other apps show up too.")
            }
        }
        .task { await health.refresh() }
    }
}

struct LogCardioSheet: View {
    let bodyWeight: Double?
    @Environment(\.dismiss) private var dismiss
    @State private var run = false
    @State private var minutes = 30
    @State private var distanceText = ""
    @State private var endTime = Date.now
    @State private var saving = false
    @State private var error: String?
    @FocusState private var focused: Bool

    /// The distance typed (in miles or kilometers), in miles.
    private var miles: Double? { Typed.number(distanceText).flatMap { $0 > 0 ? Units.toMiles($0) : nil } }
    private var kcal: Double { HealthStore.estimateKcal(run: run, minutes: minutes, miles: miles, bodyWeightLb: bodyWeight) }
    /// Past the world record for a mile: the distance or the time is a slip.
    private var tooFast: Bool { (miles ?? 0) / (Double(minutes) / 60) > 16.5 }
    /// Time per mile or kilometer, while it's a pace and not a rounding of nothing.
    private var pace: String? {
        guard let miles, !tooFast else { return nil }
        let seconds = Int((Double(minutes) * 60 / Units.showDistance(miles)).rounded())
        return seconds < 3600 ? "\(formatClock(seconds)) /\(Units.distance)" : nil
    }

    var body: some View {
        NavigationStack {
            Form {
                // On its own, so the card under it keeps its round corners.
                Section {
                    ExerciseFigure(move: ExerciseMoves.gait(run: run), muscles: [.quads, .hamstrings, .glutes])
                        .frame(height: 150)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
                SegmentedPills(options: [PillOption(value: false, label: "Walk"), PillOption(value: true, label: "Run")],
                               selection: $run, label: "Type")
                Stepper(value: $minutes, in: 5...300, step: 5) {
                    MenuLabel("\(minutes) minutes", icon: "clock.fill", tint: .teal)
                }
                HStack {
                    MenuLabel("Distance", icon: "ruler.fill", tint: .blue).layoutPriority(1)
                    TextField("optional", text: $distanceText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .focused($focused)
                    Text(Units.distance).foregroundStyle(.secondary)
                    if focused {
                        Button("Done") { focused = false }.buttonStyle(ChipButtonStyle(filled: true))
                    }
                }
                DatePicker(selection: $endTime, in: ...Date.now, displayedComponents: [.date, .hourAndMinute]) {
                    MenuLabel("Finished", icon: "flag.checkered", tint: .green)
                }
                Section {
                    HStack {
                        MenuLabel("About \(Int(kcal)) kcal", icon: "flame.fill", tint: .orange)
                        Spacer()
                        if let pace { Text(pace).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                    }
                } footer: {
                    Text(tooFast ? "That's faster than anyone has run. Check the distance and the time."
                         : "Estimated from your body weight\(miles == nil ? "" : " and pace"). It's saved to Apple Health.")
                        .foregroundStyle(tooFast ? Color.red : Color.secondary)
                }
                if let error { Text(error).foregroundStyle(.red).font(.caption) }
            }
            .menuPage("Log a \(run ? "run" : "walk")")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Saving…" : "Save") {
                        saving = true
                        Task {
                            let start = endTime.addingTimeInterval(-Double(minutes) * 60)
                            if await HealthStore.shared.save(kind: run ? .running : .walking, start: start, end: endTime, kcal: kcal, miles: miles) {
                                dismiss()
                            } else {
                                error = HealthStore.shared.lastError ?? "Couldn't save to Apple Health."
                            }
                            saving = false
                        }
                    }
                    .disabled(saving || tooFast)
                }
            }
        }
    }
}

struct HealthSettingsSection: View {
    /// Off on its own page, which says it at the top already.
    var titled = true
    @AppStorage(HealthSettings.onKey) private var healthOn = false
    @AppStorage(HealthSettings.saveGymKey) private var saveGym = true
    @AppStorage(HealthSettings.eatBackKey) private var eatBack = false
    @AppStorage(HealthSettings.historyKey) private var showHistory = true

    var body: some View {
        Section {
            if healthOn {
                Toggle(isOn: $saveGym) { MenuLabel("Save gym workouts to Health", icon: "square.and.arrow.down.fill", tint: .pink) }
                Toggle(isOn: $showHistory) { MenuLabel("Show Health workouts on the calendar", icon: "calendar", tint: .red) }
                    .onChange(of: showHistory) { Task { await HealthStore.shared.loadHistory() } }
                Toggle(isOn: $eatBack) { MenuLabel("Add calories burned to my goal", icon: "flame.fill", tint: .orange) }
                Button("Turn off Apple Health in Gym Log", role: .destructive) { healthOn = false }
            } else {
                Button { Task { _ = await HealthStore.shared.requestAccess() } } label: {
                    MenuLabel("Connect Apple Health", icon: "heart.fill", tint: .pink)
                }
            }
        } header: {
            if titled { Text("Apple Health") }
        } footer: {
            Text("Reads calories burned and past workouts, also from Apple Watch. Saves the walks, runs and gym workouts you log here.")
        }
    }
}
