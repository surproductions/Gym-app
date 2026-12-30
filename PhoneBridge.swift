import Foundation
import Observation
import SwiftData
import WatchConnectivity

/// The heart rate the Watch is sending during a workout.
@Observable
final class LiveHeart {
    static let shared = LiveHeart()
    var bpm: Double?
    var updated: Date?

    /// Only shown while it's fresh.
    var current: Int? {
        guard let bpm, let updated, Date.now.timeIntervalSince(updated) < 45 else { return nil }
        return Int(bpm)
    }
}

/// iPhone side of the Apple Watch link: sends today's workout and water, and saves sets and water logged on the Watch.
final class PhoneBridge: NSObject, WCSessionDelegate {
    static let shared = PhoneBridge()

    func activate() {
        #if DEBUG
        if FileLink.folder != nil {
            FileLink.listen(as: "phone") { message in
                Task { @MainActor in
                    if message[WatchKeys.action] as? String == WatchKeys.refresh { self.pushContext() } else { self.handle(message) }
                }
            }
            return
        }
        #endif
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    // MARK: Sending

    @MainActor
    func pushContext() {
        #if DEBUG
        if FileLink.folder != nil {
            if let data = contextData() { FileLink.send([WatchKeys.context: data], to: "watch", latest: true) }
            return
        }
        #endif
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
              WCSession.default.isWatchAppInstalled, let data = contextData() else {
            watchLog("not sent: \(Self.state)")
            return
        }
        do {
            try WCSession.default.updateApplicationContext([WatchKeys.context: data])
            watchLog("sent \(data.count) bytes")
        } catch {
            watchLog("sending failed: \(error)")
        }
    }

    private static var state: String {
        let s = WCSession.default
        return "activated \(s.activationState == .activated), paired \(s.isPaired), installed \(s.isWatchAppInstalled), reachable \(s.isReachable)"
    }

    @MainActor
    private func contextData() -> Data? {
        buildContext().flatMap { try? JSONEncoder().encode($0) }
    }

    @MainActor private var pending: Task<Void, Never>?

    /// A moment from now, for something that can change several times in a row (swiping through the days).
    @MainActor
    func pushSoon() {
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(nanoseconds: 800_000_000)
            if !Task.isCancelled { pushContext() }
        }
    }

    @MainActor
    private func buildContext() -> WatchContext? {
        let context = AppDatabase.shared.container.mainContext
        guard let person = activePerson(context) else { return nil }
        let sessions = ((try? context.fetch(FetchDescriptor<Session>())) ?? []).of(person)
        // A workout left open from an earlier day isn't in progress (the iPhone shows it as unfinished): the Watch
        // shows the workout it would start, and logging from the Watch saves the old one first.
        let open = sessions.first { !$0.isFinished }
        let live = open?.isStale == true ? nil : open
        let day = live.map { Program.day(of: $0) } ?? Self.dayForNewWorkout(sessions, person: person, closing: open)
        let sets = ((try? context.fetch(FetchDescriptor<SetEntry>())) ?? []).of(person)
        let weights = ((try? context.fetch(FetchDescriptor<WeightEntry>(sortBy: [SortDescriptor(\.date)]))) ?? [])
            .of(person)
        let water = ((try? context.fetch(FetchDescriptor<WaterEntry>())) ?? []).of(person)
        let bodies = ((try? context.fetch(FetchDescriptor<BodyWeight>(sortBy: [SortDescriptor(\.date)]))) ?? [])
            .of(person)

        // The same exercises, set counts and weights as the Workout tab: swaps, travel mode, short on time and
        // auto-progression included.
        let plan = TodayPlan(day: day, session: live, person: person.id)
        let from = Session.currentSets(from: live), earlier = Session.earlierSets(before: live)
        let exercises = plan.slots.map { slot -> WatchExercise in
            let ex = plan.exercise(for: slot)
            let mySets = sets.filter { $0.exerciseID == ex.id }.sorted { $0.date < $1.date }
            let myWeights = weights.filter { $0.exerciseID == ex.id }
            let auto = Progression.auto(for: ex, sets: mySets, weights: myWeights, sessions: sessions, since: earlier)
            let today = mySets.filter { $0.date >= from }
            let last = mySets.last
            return WatchExercise(id: slot.id, exerciseID: ex.id, name: ex.name, scheme: ex.scheme,
                                 weight: auto?.new ?? myWeights.last { $0.load(in: ex) == ex.load }?.weight,
                                 setsDone: today.count, targetSets: ex.sets, rest: ex.rest,
                                 timed: ex.isTimed, assisted: ex.isAssisted, lastReps: last?.reps, repTop: ex.repTop,
                                 done: live?.completedIDs.contains(slot.id) ?? false,
                                 muscles: ex.muscleGroups.map(\.rawValue))
        }
        return WatchContext(personName: person.name, dayTitle: day.title, colorIndex: Program.index(of: day.id),
                            inProgress: live != nil, exercises: exercises,
                            waterOz: Goals.ounces(on: .now, water),
                            waterGoalOz: Goals.waterGoal(person: person, bodyWeight: bodies.last?.weight),
                            inML: WaterSettings.inML, updated: .now, inKg: Units.isKg)
    }

    @MainActor
    private func activePerson(_ context: ModelContext) -> Person? {
        let people = ((try? context.fetch(FetchDescriptor<Person>(sortBy: [SortDescriptor(\.createdAt)]))) ?? [])
        let id = UserDefaults.standard.string(forKey: "activePersonID") ?? ""
        return people.first { $0.id.uuidString == id } ?? people.first
    }

    // MARK: Receiving

    @MainActor
    private func handle(_ message: [String: Any]) {
        AppDatabase.shared.retry()   // does nothing when it's open
        let context = AppDatabase.shared.container.mainContext
        guard let person = activePerson(context) else { return }
        // When it was done on the Watch: with the iPhone out of reach it can arrive hours later. Never in the future,
        // whatever the Watch's clock says.
        let sent = (message[WatchKeys.date] as? Double).map { Date(timeIntervalSince1970: $0) }
        let date = min(Date.now, sent ?? Date.now)
        let id = (message[WatchKeys.id] as? String).flatMap(UUID.init(uuidString:))
        switch message[WatchKeys.action] as? String {
        case WatchKeys.addWater:
            if let oz = message[WatchKeys.ounces] as? Double, oz > 0 {
                if let id, let n = try? context.fetchCount(FetchDescriptor<WaterEntry>(predicate: #Predicate { $0.id == id })),
                   n > 0 { return }   // sent twice
                let entry = WaterEntry(personID: person.id, ounces: oz, date: date)
                if let id { entry.id = id }
                context.insert(entry)
            }
        case WatchKeys.logSet:
            guard let slotID = message[WatchKeys.slotID] as? String,
                  let exID = message[WatchKeys.exerciseID] as? String,
                  var ex = Program.exercise(exID)?.done(by: person.id),
                  let weight = message[WatchKeys.weight] as? Double,
                  let reps = message[WatchKeys.reps] as? Int, reps > 0 else { return }
            if let id, let n = try? context.fetchCount(FetchDescriptor<SetEntry>(predicate: #Predicate { $0.id == id })),
               n > 0 { return }   // sent twice
            let s = Self.session(context, person: person, at: date, slotID: slotID)
            // As many sets as planned today (fewer when short on time).
            if let today = TodayPlan(day: Program.day(of: s), session: s, person: person.id).exercise(slotID: slotID),
               today.id == ex.id { ex.sets = today.sets }
            Self.logSet(context, in: s, person: person, slotID: slotID, ex: ex, weight: weight, reps: reps, at: date, id: id)
        case WatchKeys.heartLive:
            if let bpm = message[WatchKeys.bpm] as? Double {
                LiveHeart.shared.bpm = bpm
                LiveHeart.shared.updated = .now
            }
            return
        case WatchKeys.heartSummary:
            guard let start = message[WatchKeys.start] as? Double, let end = message[WatchKeys.end] as? Double else { return }
            let startDate = Date(timeIntervalSince1970: start), endDate = Date(timeIntervalSince1970: end)
            let sessions = ((try? context.fetch(FetchDescriptor<Session>())) ?? []).of(person)
            // The workout that overlaps the Watch's tracking the most (or the closest one that day).
            let match = sessions
                .filter { Calendar.current.isDate($0.startedAt, inSameDayAs: startDate) }
                .min { abs($0.startedAt.timeIntervalSince(startDate)) < abs($1.startedAt.timeIntervalSince(startDate)) }
            guard let s = match else { return }
            if let v = message[WatchKeys.avgHR] as? Double, v > 0 { s.avgHeartRate = v }
            if let v = message[WatchKeys.maxHR] as? Double, v > 0 { s.maxHeartRate = v }
            if let v = message[WatchKeys.kcal] as? Double, v > 0 { s.activeCalories = v }
            _ = endDate
            LiveHeart.shared.bpm = nil
        case WatchKeys.toggleDone:
            guard let slotID = message[WatchKeys.slotID] as? String else { return }
            let s = Self.session(context, person: person, at: date, slotID: slotID)
            let done = message[WatchKeys.done] as? Bool ?? !s.completedIDs.contains(slotID)
            s.completedIDs = s.completedIDs.filter { $0 != slotID } + (done ? [slotID] : [])
        default:
            return
        }
        try? context.save()
        pushContext()
    }

    /// The workout something done on the Watch at `date` belongs to: the one in progress, or a new one. A workout left
    /// open from an earlier day is saved as it was first, like Finish & save on the iPhone, so today's sets don't land
    /// in it. What arrives late goes to the workout it was part of, even if that has been finished since. A new one is
    /// for the day that has the exercise done (`slotID`): the Watch may still be showing an earlier day's.
    @MainActor
    static func session(_ context: ModelContext, person: Person, at date: Date = .now, slotID: String? = nil) -> Session {
        let cal = Calendar.current
        let sessions = ((try? context.fetch(FetchDescriptor<Session>())) ?? []).of(person)
        let late = Date.now.timeIntervalSince(date) > 120
        if late, let match = sessions
            .filter({ s in
                guard s.startedAt <= date.addingTimeInterval(60) else { return false }
                if let end = s.endedAt { return date <= end.addingTimeInterval(600) }
                return cal.isDate(date, inSameDayAs: s.startedAt) || date.timeIntervalSince(s.startedAt) < 3 * 3600
            })
            .max(by: { $0.startedAt < $1.startedAt }) {
            if let end = match.endedAt, date > end { match.endedAt = date }
            return match
        }
        let open = sessions.first(where: { !$0.isFinished })
        // Started on the iPhone after this was done: a workout of its own, already over.
        let superseded = open.map { !$0.isStale && late && $0.startedAt > date } ?? false
        if let open, !open.isStale, !superseded { return open }
        let next = dayForNewWorkout(sessions, person: person, closing: open)
        let has = { (d: WorkoutDay) in slotID == nil || d.exercises.contains { $0.id == slotID } }
        let day = has(next) ? next : Program.days.first(where: has) ?? next
        if let stale = open, stale.isStale {
            let sets = (try? context.fetch(FetchDescriptor<SetEntry>())) ?? []
            let end = stale.staleEnd(sets: sets)
            stale.endedAt = end
            let bw = ((try? context.fetch(FetchDescriptor<BodyWeight>(sortBy: [SortDescriptor(\.date)]))) ?? [])
                .last { $0.personID == person.id }?.weight
            let start = stale.startedAt
            Task { await HealthStore.shared.saveGymWorkout(start: start, end: end, bodyWeightLb: bw) }
        }
        let s = Session(personID: person.id, dayID: day.id,
                        totalCount: TodayPlan(day: day, session: nil, person: person.id).slots.count, startedAt: date)
        if superseded { s.endedAt = date.addingTimeInterval(60) }
        context.insert(s)
        return s
    }

    /// The day a new workout from the Watch is for: the one the Workout tab would start (picked by hand today, or up
    /// next), or, when a workout from an earlier day is still open (and gets saved first), the one after it.
    @MainActor
    private static func dayForNewWorkout(_ sessions: [Session], person: Person, closing open: Session?) -> WorkoutDay {
        let finished = Planner.finishedSorted(sessions, personID: person.id)
        guard let stale = open, stale.isStale else {
            let d = UserDefaults.standard
            return Planner.dayToStart(finished: finished, picked: d.string(forKey: "selectedDayID") ?? "d1",
                                      pickedOn: d.string(forKey: "dayPickedOn") ?? "")
        }
        return Planner.nextDay(finished: finished + [stale])
    }

    @MainActor
    static func logSet(_ context: ModelContext, in s: Session, person: Person, slotID: String, ex: Exercise,
                       weight: Double, reps: Int, at date: Date = .now, id: UUID? = nil) {
        let cal = Calendar.current
        let date = max(date, s.startedAt)
        let sets = ((try? context.fetch(FetchDescriptor<SetEntry>())) ?? []).filter {
            $0.personID == person.id && $0.exerciseID == ex.id && s.includes($0)
                && $0.date <= (s.endedAt ?? .distantFuture)
        }
        let stamp = LoadKinds.shared.stamp(for: ex, person: person.id)
        let entry = SetEntry(personID: person.id, exerciseID: ex.id, setIndex: (sets.map(\.setIndex).max() ?? 0) + 1,
                             weight: weight, reps: reps, date: date, loadKind: stamp)
        if let id { entry.id = id }
        context.insert(entry)

        // Keep the working weight in step with the phone's logic.
        let all = sets.filter { $0.load(in: ex) == ex.load }.map(\.weight) + [weight]
        let working = Progression.working(all, for: ex) ?? weight
        let thatDay = ((try? context.fetch(FetchDescriptor<WeightEntry>())) ?? []).filter {
            $0.personID == person.id && $0.exerciseID == ex.id
                && (cal.isDate($0.date, inSameDayAs: date) || ($0.date >= s.startedAt && $0.date <= date))
        }
        if let e = thatDay.max(by: { $0.date < $1.date }) {
            e.weight = working
            e.loadKind = stamp
        } else {
            context.insert(WeightEntry(personID: person.id, exerciseID: ex.id, weight: working, date: date, loadKind: stamp))
        }
        if sets.count + 1 >= ex.sets, !s.completedIDs.contains(slotID) { s.completedIDs = s.completedIDs + [slotID] }
    }

    // MARK: WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.pushContext() }
    }

    /// A Watch was paired, or Gym Log was put on it, while the app was open: it has nothing to show yet.
    func sessionWatchStateDidChange(_ session: WCSession) {
        watchLog("the Watch changed: \(Self.state)")
        Task { @MainActor in self.pushContext() }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) { WCSession.default.activate() }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        Task { @MainActor in
            // The Watch app was opened and asks what's current.
            if message[WatchKeys.action] as? String == WatchKeys.refresh {
                var reply: [String: Any] = [:]
                if let data = self.contextData() { reply[WatchKeys.context] = data }
                replyHandler(reply)
                watchLog("the Watch asked; answered with \((reply[WatchKeys.context] as? Data)?.count ?? 0) bytes")
                return
            }
            self.handle(message)
            replyHandler(["ok": true])
        }
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        Task { @MainActor in self.handle(message) }
    }

    /// Queued messages sent while the iPhone wasn't reachable.
    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        Task { @MainActor in self.handle(userInfo) }
    }
}
