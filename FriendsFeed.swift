import SwiftData
import SwiftUI
import UIKit

// MARK: - Live "at the gym" status

extension FriendSnapshot {
    /// The workout in progress, if it's recent enough to still be real.
    var liveNow: Live? {
        guard let live, Date.now.timeIntervalSince(live.startedAt) < 4 * 3600 else { return nil }
        return live
    }
}

struct LiveBadge: View {
    let live: FriendSnapshot.Live

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(Color.green).frame(width: 7, height: 7)
            Text("At the gym · \(live.day) · ")
            + Text(live.startedAt, style: .relative)
        }
        .font(.caption.bold())
        .foregroundStyle(.green)
        .lineLimit(1)
    }
}

// MARK: - Activity feed

struct FeedEvent: Identifiable {
    let id: String
    let friend: FriendRow
    let date: Date
    let icon: String
    let color: Color
    let title: String
    let detail: String
    let reaction: String   // what the 🔥 says, e.g. "your Push day"
}

extension CardioItem {
    /// "run", "bike ride", "yoga workout".
    var activity: String {
        switch kind {
        case "Walk", "Run", "Hike", "Swim": kind.lowercased()
        case "Bike": "bike ride"
        case "Workout": "workout"
        case "HIIT": "HIIT workout"
        default: "\(kind.lowercased()) workout"
        }
    }

    /// "went for a run", or "did a yoga workout": nobody goes for a yoga.
    var sentence: String {
        let out = ["Walk", "Run", "Hike", "Swim", "Bike"].contains(kind)
        let article = "aeiou".contains(activity.prefix(1)) ? "an" : "a"
        return "\(out ? "went for" : "did") \(article) \(activity)"
    }
}

enum Feed {
    /// "Push + Core workout", "Leg day", "workout": the name of a day, in the middle of a sentence.
    static func workout(_ day: String) -> String {
        let words = day.split(separator: " "), last = words.last?.lowercased() ?? "workout"
        if ["workout", "day", "session"].contains(last) { return words.count > 1 ? day : last }
        return "\(day) workout"
    }

    static func events(_ friends: [FriendRow], days: Int = 14) -> [FeedEvent] {
        let cal = Calendar.current
        let since = cal.date(byAdding: .day, value: -days, to: .now) ?? .now
        var out: [FeedEvent] = []
        for f in friends where f.accepted {
            guard let s = f.snapshot else { continue }
            for w in s.workouts ?? [] where w.date >= since {
                out.append(FeedEvent(id: "\(f.id)-w-\(w.date.timeIntervalSince1970)", friend: f, date: w.date, icon: "dumbbell.fill", color: .blue,
                                     title: "\(f.name) finished \(w.day)",
                                     detail: "\(w.done)/\(w.total) exercises · \(w.minutes) min" + (w.avgHR.map { " · ♥︎ \(Int($0))" } ?? ""),
                                     reaction: "your \(workout(w.day))"))
            }
            for p in s.prs ?? [] where p.date >= since {
                out.append(FeedEvent(id: "\(f.id)-pr-\(p.exercise)-\(p.date.timeIntervalSince1970)", friend: f, date: p.date, icon: "trophy.fill", color: .yellow,
                                     title: "\(f.name) hit a PR 🏆", detail: "\(p.exercise): \(p.text)", reaction: "that \(p.exercise) PR"))
            }
            for c in s.cardio ?? [] where c.start >= since {
                out.append(FeedEvent(id: "\(f.id)-c-\(c.id)", friend: f, date: c.start, icon: c.icon, color: .green,
                                     title: "\(f.name) \(c.sentence)", detail: c.summary, reaction: "your \(c.activity)"))
            }
            if let t = s.targets {
                for d in s.food ?? [] where d.date >= since && !cal.isDateInToday(d.date) {
                    if t.met(by: d) {
                        out.append(FeedEvent(id: "\(f.id)-f-\(d.date.timeIntervalSince1970)", friend: f, date: d.date.addingTimeInterval(22 * 3600),
                                             icon: "fork.knife.circle.fill", color: .pink,
                                             title: "\(f.name) hit their food goals", detail: "\(Int(d.kcal)) kcal · \(Int(d.protein)) g protein",
                                             reaction: "hitting your food goals"))
                    }
                }
            }
            if let goal = s.waterGoal {
                for d in s.water ?? [] where d.date >= since && !cal.isDateInToday(d.date) && d.oz >= goal {
                    out.append(FeedEvent(id: "\(f.id)-h-\(d.date.timeIntervalSince1970)", friend: f, date: d.date.addingTimeInterval(21 * 3600),
                                         icon: "drop.fill", color: .cyan,
                                         title: "\(f.name) hit their water goal", detail: WaterShared.format(d.oz, ml: WaterSettings.inML), reaction: "staying hydrated"))
                }
            }
        }
        return out.sorted { $0.date > $1.date }
    }
}

struct FeedView: View {
    let store: FriendsStore
    @State private var reacted: Set<String> = []

    var body: some View {
        let live = store.friends.filter { $0.accepted && $0.snapshot?.liveNow != nil }
        let events = Feed.events(store.friends)
        List {
            if !live.isEmpty {
                Section("At the gym now") {
                    ForEach(live) { f in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(f.name).font(.headline)
                                if let l = f.snapshot?.liveNow {
                                    LiveBadge(live: l)
                                    Text("\(l.done)/\(l.total) exercises done").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            reactButton(id: "live-\(f.id)", friend: f, emoji: "💪", message: "Get it! 💪")
                        }
                    }
                }
            }
            Section {
                if let e = store.error { Text(e).font(.caption).foregroundStyle(.red) }
                if events.isEmpty {
                    Text("Nothing yet. When friends finish workouts, hit PRs, go for runs or hit their goals, it shows up here.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(events) { e in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: e.icon)
                            .foregroundStyle(e.color)
                            .frame(width: 28, height: 28)
                            .background(e.color.opacity(0.15), in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.title).font(.subheadline.bold())
                            Text(e.detail).font(.caption).foregroundStyle(.secondary)
                            Text(e.date.formatted(.relative(presentation: .named))).font(.caption2).foregroundStyle(.tertiary)
                        }
                        Spacer()
                        reactButton(id: e.id, friend: e.friend, emoji: "🔥", message: "🔥 on \(e.reaction)!")
                    }
                }
            } header: {
                Text("Last 2 weeks")
            }
        }
        .navigationTitle("Activity")
        .refreshable { await store.refresh() }
        .themedBackground()
        .task { await store.refresh() }
    }

    private func reactButton(id: String, friend: FriendRow, emoji: String, message: String) -> some View {
        Button {
            Task {
                if await store.cheer(friend, emoji: emoji, message: message) {
                    reacted.insert(id)
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
            }
        } label: {
            Text(reacted.contains(id) ? "✓" : emoji).font(.title3)
                .frame(width: 40, height: 34)
                .background(Color(.secondarySystemFill), in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(reacted.contains(id))
    }
}

// MARK: - Weekly recap

struct RecapRow: Identifiable {
    let id: String
    let name: String
    let isMe: Bool
    var workouts = 0
    var planned = 0
    var foodDays = 0
    var waterDays = 0
    var cardioMinutes = 0
    var prs = 0
    var shares = (workouts: true, food: true)
}

enum Recap {
    static var weekStart: Date { Calendar.current.dateInterval(of: .weekOfYear, for: .now)?.start ?? .now }

    static func row(id: String, name: String, isMe: Bool, s: FriendSnapshot?, sharesWorkouts: Bool, sharesFood: Bool) -> RecapRow {
        var r = RecapRow(id: id, name: name, isMe: isMe, shares: (sharesWorkouts, sharesFood))
        guard let s else { return r }
        let start = weekStart
        let cal = Calendar.current
        r.workouts = Set((s.workouts ?? []).filter { $0.date >= start }.map { cal.startOfDay(for: $0.date) }).count
        r.planned = s.streak?.weekPlanned ?? 0
        r.prs = (s.prs ?? []).filter { $0.date >= start }.count
        r.cardioMinutes = Int((s.cardio ?? []).filter { $0.start >= start }.reduce(0.0) { $0 + Double($1.minutes) })
        if let t = s.targets {
            r.foodDays = (s.food ?? []).filter { $0.date >= start && t.met(by: $0) }.count
        }
        if let g = s.waterGoal {
            r.waterDays = (s.water ?? []).filter { $0.date >= start && $0.oz >= g }.count
        }
        return r
    }

    /// Award title → winner names (ties share it; nobody wins with zero).
    static func awards(_ rows: [RecapRow]) -> [(String, String, [String])] {
        func best(_ key: (RecapRow) -> Int, _ filter: (RecapRow) -> Bool = { _ in true }) -> [String] {
            let pool = rows.filter(filter)
            guard let top = pool.map(key).max(), top > 0 else { return [] }
            return pool.filter { key($0) == top }.map(\.name)
        }
        return [
            ("🏆", "Most workouts", best({ $0.workouts }, { $0.shares.workouts })),
            ("⚡", "Most PRs", best({ $0.prs }, { $0.shares.workouts })),
            ("🍗", "Food goals", best({ $0.foodDays }, { $0.shares.food })),
            ("💧", "Hydration", best({ $0.waterDays }, { $0.shares.food })),
            ("🏃", "Most cardio", best({ $0.cardioMinutes }, { $0.shares.workouts })),
        ].filter { !$0.2.isEmpty }
    }
}

struct RecapView: View {
    let person: Person
    let store: FriendsStore
    @Query private var sessions: [Session]
    @Query(sort: \SetEntry.date) private var sets: [SetEntry]
    @Query(sort: \WeightEntry.date) private var weights: [WeightEntry]
    @Query(sort: \BodyWeight.date) private var bodies: [BodyWeight]
    @Query private var foods: [FoodEntry]
    @Query(sort: \WaterEntry.date) private var water: [WaterEntry]

    var body: some View {
        let mine = FriendSnapshot.build(person: person, sessions: sessions, sets: sets, weights: weights,
                                        bodies: bodies, foods: foods, water: water, cardio: HealthStore.shared.recent)
        let me = store.me
        var rows = [Recap.row(id: "me", name: "You", isMe: true, s: mine, sharesWorkouts: true, sharesFood: true)]
        for f in store.friends where f.accepted {
            rows.append(Recap.row(id: f.id.uuidString, name: f.name, isMe: false, s: f.snapshot,
                                  sharesWorkouts: f.share_workouts, sharesFood: f.share_food))
        }
        rows.sort { ($0.workouts, $0.foodDays + $0.waterDays) > ($1.workouts, $1.foodDays + $1.waterDays) }
        let awards = Recap.awards(rows)
        let weekLabel = Recap.weekStart.formatted(.dateTime.month(.abbreviated).day())

        return List {
            if !awards.isEmpty {
                Section("This week's winners") {
                    ForEach(awards.indices, id: \.self) { i in
                        let a = awards[i]
                        HStack {
                            Text(a.0).font(.title2)
                            VStack(alignment: .leading) {
                                Text(a.1).font(.caption).foregroundStyle(.secondary)
                                Text(a.2.joined(separator: " & ")).font(.headline)
                            }
                        }
                    }
                }
            }
            Section {
                ForEach(rows) { r in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(r.name).font(.headline)
                            if r.isMe { Text("(\(me?.name ?? person.name))").font(.caption).foregroundStyle(.secondary) }
                            Spacer()
                            if r.shares.workouts {
                                Text("\(r.workouts)\(r.planned > 0 ? "/\(r.planned)" : "") workouts").font(.subheadline.bold().monospacedDigit())
                            }
                        }
                        FlowLayout(spacing: 14) {   // Wraps with big text.
                            if r.shares.food {
                                stat("fork.knife", "Food goal days", "\(r.foodDays)/7", .pink)
                                stat("drop.fill", "Water goal days", "\(r.waterDays)/7", .cyan)
                            }
                            if r.shares.workouts {
                                stat("figure.run", "Cardio", "\(r.cardioMinutes) min", .green)
                                stat("trophy.fill", "Records", "\(r.prs) PR\(r.prs == 1 ? "" : "s")", .yellow)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                Text("Week of \(weekLabel)")
            } footer: {
                Text("Food and water count days you hit your goals. Resets every \(Recap.weekStart.formatted(.dateTime.weekday(.wide))).")
            }
        }
        .navigationTitle("Weekly recap")
        .refreshable { await store.refresh() }
        .themedBackground()
        .task { await store.refresh() }
    }

    private func stat(_ icon: String, _ name: String, _ text: String, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).foregroundStyle(color).accessibilityHidden(true)
            Text(text).foregroundStyle(.secondary)   // Yellow on white can't be read this small.
        }
        .font(.caption.monospacedDigit())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name): \(text)")
    }
}
