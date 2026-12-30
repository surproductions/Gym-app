import SwiftUI
import WatchConnectivity
import WatchKit

@main
struct GymLogWatchApp: App {
    @StateObject private var model = WatchModel.shared
    @StateObject private var heart = HeartTracker.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                HomeView()
            }
            .environmentObject(model)
            .environmentObject(heart)
        }
        .onChange(of: scenePhase) { _, phase in if phase == .active { model.refresh() } }
    }
}

// MARK: - Link to the iPhone

final class WatchModel: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = WatchModel()

    @Published var ctx: WatchContext?
    @Published var restEnd: Date?
    @Published var restLabel = ""

    private let cacheKey = "lastContext"

    override init() {
        super.init()
        if let data = UserDefaults.standard.data(forKey: cacheKey) {
            ctx = try? JSONDecoder().decode(WatchContext.self, from: data)
        }
        #if DEBUG
        if FileLink.folder != nil {
            FileLink.listen(as: "watch") { if let data = $0[WatchKeys.context] as? Data { self.apply(data) } }
            return
        }
        #endif
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    private func apply(_ data: Data) {
        guard let c = try? JSONDecoder().decode(WatchContext.self, from: data) else { return watchLog("can't read \(data.count) bytes") }
        watchLog("got \(c.dayTitle)")
        UserDefaults.standard.set(data, forKey: cacheKey)
        DispatchQueue.main.async {
            let wasGoing = self.ctx?.inProgress ?? false
            self.ctx = c
            // Workout finished on the iPhone: end heart-rate tracking too.
            if wasGoing && !c.inProgress && HeartTracker.shared.running { HeartTracker.shared.stop() }
        }
    }

    private var lastAsked = Date.distantPast

    /// On opening the app: a new day starts clean, and the iPhone is asked for what's current. It may not have been
    /// opened since yesterday, and then this still showed yesterday's workout, all ticked off.
    func refresh(tries: Int = 3) {
        if let today = ctx?.onNewDay() {
            ctx = today
            if !today.inProgress && HeartTracker.shared.running { HeartTracker.shared.stop() }
        }
        #if DEBUG
        if FileLink.folder != nil { return FileLink.send([WatchKeys.action: WatchKeys.refresh], to: "phone") }
        #endif
        let s = WCSession.default
        watchLog("asking: activated \(s.activationState == .activated), reachable \(s.isReachable), companion \(s.isCompanionAppInstalled)")
        guard s.activationState == .activated, s.isReachable, Date.now.timeIntervalSince(lastAsked) > 5 else { return }
        lastAsked = .now
        s.sendMessage([WatchKeys.action: WatchKeys.refresh], replyHandler: { reply in
            if let data = reply[WatchKeys.context] as? Data { self.apply(data) }
        }, errorHandler: { error in
            watchLog("no answer: \(error)")
            // The iPhone app may still have been starting up for it.
            guard tries > 1 else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { self.refresh(tries: tries - 1) }
        })
    }

    /// Logged before the link to the iPhone was up (the first moment after opening the app): sent as soon as it is.
    private var waiting: [[String: Any]] = []

    /// Sends right away when the iPhone is reachable, otherwise queues it.
    func send(_ message: [String: Any]) {
        let s = WCSession.default
        // When it was done and a name of its own: the iPhone may get it much later, or twice.
        let message = message.merging([WatchKeys.date: Date.now.timeIntervalSince1970,
                                       WatchKeys.id: UUID().uuidString]) { mine, _ in mine }
        #if DEBUG
        if FileLink.folder != nil { return FileLink.send(message, to: "phone") }
        #endif
        guard s.activationState == .activated else {
            waiting.append(message)
            return
        }
        if s.isReachable {
            s.sendMessage(message, replyHandler: { _ in }, errorHandler: { _ in s.transferUserInfo(message) })
        } else {
            s.transferUserInfo(message)
        }
    }

    func logSet(_ ex: WatchExercise, weight: Double, reps: Int) {
        send([WatchKeys.action: WatchKeys.logSet, WatchKeys.slotID: ex.id, WatchKeys.exerciseID: ex.exerciseID,
              WatchKeys.weight: weight, WatchKeys.reps: reps])
        // Show it right away; the iPhone sends the real numbers back.
        var finished = false
        var nextName: String?
        if var c = ctx, let i = c.exercises.firstIndex(where: { $0.id == ex.id }) {
            c.exercises[i].setsDone += 1
            c.exercises[i].weight = weight
            c.exercises[i].lastReps = reps
            if c.exercises[i].setsDone >= c.exercises[i].targetSets { c.exercises[i].done = true }
            finished = c.exercises[i].done
            if finished {
                // The next unfinished exercise after this one (wrapping around).
                let order = Array(c.exercises[(i + 1)...]) + Array(c.exercises[..<i])
                nextName = order.first { !$0.done }?.name
            }
            c.inProgress = true
            c.updated = .now
            ctx = c
        }
        WKInterfaceDevice.current().play(.success)
        if !finished {
            startRest(seconds: ex.rest, label: ex.name)
        } else if let nextName {
            // That was the last set: the rest leads into the next exercise.
            startRest(seconds: ex.rest, label: "Up next: \(nextName)")
        }
        if !HeartTracker.shared.running { HeartTracker.shared.start() }
    }

    func addWater(_ oz: Double) {
        send([WatchKeys.action: WatchKeys.addWater, WatchKeys.ounces: oz])
        ctx?.waterOz += oz
        ctx?.updated = .now
        WKInterfaceDevice.current().play(.click)
    }

    func toggleDone(_ ex: WatchExercise) {
        send([WatchKeys.action: WatchKeys.toggleDone, WatchKeys.slotID: ex.id, WatchKeys.done: !ex.done])
        if var c = ctx, let i = c.exercises.firstIndex(where: { $0.id == ex.id }) {
            c.exercises[i].done.toggle()
            ctx = c
        }
    }

    func startRest(seconds: Int, label: String) {
        restLabel = label
        let end = Date.now.addingTimeInterval(Double(seconds))
        restEnd = end
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(seconds) * 1_000_000_000)
            guard self.restEnd == end else { return }
            WKInterfaceDevice.current().play(.notification)
            self.restEnd = nil
        }
    }

    // MARK: WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        if let data = session.receivedApplicationContext[WatchKeys.context] as? Data { apply(data) }
        DispatchQueue.main.async {
            let waiting = self.waiting
            self.waiting = []
            waiting.forEach(self.send)
            self.refresh()
        }
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        if session.isReachable { DispatchQueue.main.async { self.refresh() } }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        if let data = applicationContext[WatchKeys.context] as? Data { apply(data) }
    }
}

// MARK: - Screens

private let palette: [Color] = [.red, .blue, .orange, .green, .purple, .teal, .pink]

struct HomeView: View {
    @EnvironmentObject var model: WatchModel

    var body: some View {
        List {
            if let c = model.ctx {
                if let end = model.restEnd {
                    RestRow(end: end, label: model.restLabel)
                }
                Section { HeartRow() }
                Section {
                    WaterRowWatch(ctx: c)
                }
                Section(c.dayTitle) {
                    ForEach(c.exercises) { ex in
                        NavigationLink(value: ex) {
                            HStack {
                                Image(systemName: ex.done ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(ex.done ? palette[c.colorIndex % palette.count] : .secondary)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(ex.name).font(.footnote.weight(.semibold)).lineLimit(2)
                                    Text("\(ex.setsDone)/\(ex.targetSets) sets"
                                         + (ex.weight.map { " · \(fmt(WatchUnits.show($0, kg: c.inKg ?? false))) \(WatchUnits.unit(c.inKg ?? false))" } ?? ""))
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "iphone.and.arrow.forward").font(.title2)
                    Text("Open Gym Log on your iPhone to sync today's workout.")
                        .font(.footnote).multilineTextAlignment(.center)
                }
            }
        }
        .navigationTitle("Gym Log")
        .navigationDestination(for: WatchExercise.self) { ex in
            ExerciseScreen(exerciseID: ex.id)
        }
    }
}

struct HeartRow: View {
    @EnvironmentObject var heart: HeartTracker

    var body: some View {
        if heart.running {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Image(systemName: "heart.fill").foregroundStyle(.red)
                    Text(heart.heartRate > 0 ? "\(Int(heart.heartRate))" : "--")
                        .font(.title2.bold().monospacedDigit())
                    Text("bpm").font(.caption2).foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int(heart.calories)) kcal").font(.caption2.monospacedDigit()).foregroundStyle(.orange)
                }
                if let start = heart.startDate {
                    Text(start, style: .timer).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                }
                Button("End tracking", role: .destructive) { heart.stop() }
                    .font(.caption2)
                    .buttonStyle(.bordered)   // otherwise a tap anywhere on the row ends it
                    .controlSize(.small)
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Button {
                    heart.start()
                } label: {
                    Label("Track heart rate", systemImage: "heart.fill")
                }
                .tint(.red)
                if let s = heart.lastSummary {
                    Text(s).font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct WaterRowWatch: View {
    @EnvironmentObject var model: WatchModel
    let ctx: WatchContext

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(waterText(ctx.waterOz, ml: ctx.inML), systemImage: "drop.fill").foregroundStyle(.cyan)
                Spacer()
                Text("/ " + waterText(ctx.waterGoalOz, ml: ctx.inML)).font(.caption2).foregroundStyle(.secondary)
            }
            .font(.footnote.bold())
            ProgressView(value: min(1, ctx.waterOz / max(1, ctx.waterGoalOz))).tint(.cyan)
            HStack {
                Button { model.addWater(ctx.inML ? 250 / 29.5735 : 8) } label: {
                    Text(ctx.inML ? "+250" : "+8 oz").frame(maxWidth: .infinity)
                }
                Button { model.addWater(ctx.inML ? 500 / 29.5735 : 16) } label: {
                    Text(ctx.inML ? "+500" : "+16 oz").frame(maxWidth: .infinity)
                }
            }
            .font(.caption2.bold())
            .lineLimit(1).minimumScaleFactor(0.7)
            // With a style of their own: otherwise they're only words, and a tap anywhere on the row counts for both.
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(.cyan)
        }
    }
}

struct RestRow: View {
    let end: Date
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("REST").font(.caption2).foregroundStyle(.secondary)
            // The rest can be over by the time the Watch wakes up and draws this.
            Text(timerInterval: Date.now...max(end, .now), countsDown: true)
                .font(.title2.bold().monospacedDigit())
                .foregroundStyle(.orange)
            Text(label).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

struct ExerciseScreen: View {
    @EnvironmentObject var model: WatchModel
    let exerciseID: String
    @State private var weight: Double = 0
    @State private var reps: Int = 8
    @State private var loaded = false
    /// Who the crown belongs to. Without this it scrolls the page until the weight is tapped, whatever it says there.
    @FocusState private var crownOnWeight: Bool

    private var ex: WatchExercise? { model.ctx?.exercises.first { $0.id == exerciseID } }
    /// The iPhone shows weights in kilograms: so does this screen (the crown moves 1.25 kg instead of 2.5 lb).
    private var kg: Bool { model.ctx?.inKg ?? false }
    private var step: Double { kg ? 1.25 : 2.5 }
    /// Room to go up from what's lifted now: a leg press can be past the usual 600 lb, and the crown would have pulled it
    /// back down to that.
    private var most: Double {
        let usual: Double = kg ? 300 : 600, now = WatchUnits.show(ex?.weight ?? 0, kg: kg)
        return now * 1.5 > usual ? (now * 1.5 / step).rounded(.up) * step : usual
    }

    var body: some View {
        if let ex {
            ScrollView {
                VStack(spacing: 8) {
                    Text(ex.name).font(.footnote.bold()).multilineTextAlignment(.center)
                    Text("\(ex.scheme) · set \(min(ex.setsDone + 1, max(ex.targetSets, ex.setsDone + 1)))")
                        .font(.caption2).foregroundStyle(.secondary)
                    if let muscles = ex.muscles, !muscles.isEmpty {
                        // Same warm red the iPhone uses to highlight worked muscles.
                        Text(muscles.joined(separator: " · "))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color(red: 1.0, green: 0.33, blue: 0.24))
                            .multilineTextAlignment(.center)
                            .accessibilityLabel("Works " + muscles.joined(separator: ", "))
                    }

                    // Weight: turn the Digital Crown
                    VStack(spacing: 0) {
                        Text("\(fmt(weight))")
                            .font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())
                            .accessibilityIdentifier("weight")
                        Text("\(WatchUnits.unit(kg))" + (ex.assisted ? " assist · turn crown" : " · turn crown"))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    .focusable(true)
                    .focused($crownOnWeight)
                    .digitalCrownRotation($weight, from: 0, through: most, by: step, sensitivity: .medium,
                                          isContinuous: false, isHapticFeedbackEnabled: true)

                    // Same-size − and + on either side of the value, evenly spaced.
                    HStack(spacing: 6) {
                        Button { reps = max(1, reps - (ex.timed ? 5 : 1)) } label: {
                            Image(systemName: "minus").font(.body.bold()).frame(maxWidth: .infinity)
                        }
                        .frame(width: 44)
                        .accessibilityLabel(ex.timed ? "Shorter" : "Fewer reps")
                        Text(ex.timed ? "\(reps)s" : "\(reps)")
                            .font(.title3.bold().monospacedDigit())
                            .frame(maxWidth: .infinity)
                        Button { reps += ex.timed ? 5 : 1 } label: {
                            Image(systemName: "plus").font(.body.bold()).frame(maxWidth: .infinity)
                        }
                        .frame(width: 44)
                        .accessibilityLabel(ex.timed ? "Longer" : "More reps")
                    }

                    Button {
                        model.logSet(ex, weight: WatchUnits.toLb(weight, kg: kg), reps: reps)
                    } label: {
                        // With what it logs: by now the weight can be scrolled out of sight, and the crown still changes it.
                        VStack(spacing: 0) {
                            Label("Log set", systemImage: "checkmark")
                            Text(what(ex)).font(.caption2.monospacedDigit()).opacity(0.8).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .tint(.green)
                    .accessibilityLabel("Log set")
                    .accessibilityValue(what(ex))

                    // Finished: go straight to the next exercise (the rest timer already names it).
                    if ex.done, let next = nextExercise(after: ex) {
                        NavigationLink(value: next) {
                            Label("Next: \(next.name)", systemImage: "arrow.right.circle.fill")
                                .font(.footnote.weight(.semibold))
                                .lineLimit(2)
                                .frame(maxWidth: .infinity)
                        }
                        .tint(.blue)
                    }

                    Button(ex.done ? "Mark not done" : "Mark done") { model.toggleDone(ex) }
                        .font(.caption2)
                }
            }
            .defaultFocus($crownOnWeight, true)
            .onAppear {
                crownOnWeight = true
                guard !loaded else { return }
                loaded = true
                // In kilograms, to a tenth like the iPhone shows it (135 lb is 61.2 kg), or a quarter (11.25).
                let shown = WatchUnits.show(ex.weight ?? 0, kg: kg), quarter = (shown * 4).rounded() / 4
                weight = abs(shown - quarter) < 0.005 ? quarter : (shown * 10).rounded() / 10
                reps = ex.lastReps ?? ex.repTop ?? (ex.timed ? 30 : 8)
            }
        } else {
            Text("This exercise isn't in today's workout anymore.").font(.footnote)
        }
    }

    /// "135 lb × 8", "8 reps" without a weight, "30 s".
    private func what(_ ex: WatchExercise) -> String {
        let count = ex.timed ? "\(reps) s" : "\(reps)"
        guard weight > 0 else { return ex.timed ? count : count + (reps == 1 ? " rep" : " reps") }
        return "\(fmt(weight)) \(WatchUnits.unit(kg)) × \(count)"
    }

    /// The next unfinished exercise after this one (wrapping around), if any.
    private func nextExercise(after ex: WatchExercise) -> WatchExercise? {
        guard let list = model.ctx?.exercises, let i = list.firstIndex(where: { $0.id == ex.id }) else { return nil }
        return (Array(list[(i + 1)...]) + Array(list[..<i])).first { !$0.done }
    }
}

private func fmt(_ v: Double) -> String {
    let r = (v * 100).rounded() / 100
    if r == r.rounded() { return String(Int(r)) }
    return String(format: r * 10 == (r * 10).rounded() ? "%.1f" : "%.2f", r)
}

/// Weights come from the iPhone in pounds; these show and read them in the iPhone's unit.
enum WatchUnits {
    static let lbPerKg = 2.2046226218
    static func show(_ lb: Double, kg: Bool) -> Double { kg ? lb / lbPerKg : lb }
    static func toLb(_ shown: Double, kg: Bool) -> Double { kg ? shown * lbPerKg : shown }
    static func unit(_ kg: Bool) -> String { kg ? "kg" : "lb" }
}

private func waterText(_ oz: Double, ml: Bool) -> String {
    ml ? "\(Int((oz * 29.5735).rounded())) ml" : "\(Int(oz.rounded())) oz"
}
