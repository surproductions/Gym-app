import Charts
import UIKit
import SwiftUI

/// The Friends part of the People tab.
struct FriendsSection: View {
    let person: Person
    @State private var store: FriendsStore
    @State private var showJoin = false
    @State private var showAdd = false
    @State private var code = ""
    @State private var addResult: String?

    init(person: Person) {
        self.person = person
        _store = State(initialValue: FriendsStore(personID: person.id))
    }

    private var incoming: [FriendRow] { store.friends.filter { !$0.accepted && $0.incoming } }
    private var outgoing: [FriendRow] { store.friends.filter { !$0.accepted && !$0.incoming } }
    private var accepted: [FriendRow] { store.friends.filter(\.accepted) }

    var body: some View {
        Section {
            if let me = store.me {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Your friend code").font(.caption).foregroundStyle(.secondary)
                        Text(me.invite_code).font(.title2.bold().monospaced())
                    }
                    Spacer()
                    ShareLink(item: "Add me on Gym Log! My friend code is \(me.invite_code)") {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .buttonStyle(ChipButtonStyle())
                    .accessibilityLabel("Share your friend code")
                }

                ForEach(incoming) { f in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(f.name).font(.headline)
                            Text("wants to be friends").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Accept") { Task { await store.respond(f, accept: true) } }
                            .buttonStyle(ChipButtonStyle(filled: true))
                        Button("No") { Task { await store.respond(f, accept: false) } }
                            .buttonStyle(ChipButtonStyle())
                    }
                    .disabled(store.loading)
                }

                ForEach(accepted) { f in
                    NavigationLink {
                        FriendDetailView(friend: f, store: store)
                    } label: {
                        FriendRowView(friend: f)
                    }
                }

                if !accepted.isEmpty {
                    NavigationLink {
                        FeedView(store: store)
                    } label: {
                        HStack {
                            Label("Activity", systemImage: "list.bullet.rectangle.portrait")
                            Spacer()
                            let liveCount = accepted.filter { $0.snapshot?.liveNow != nil }.count
                            if liveCount > 0 {
                                Text("\(liveCount) at the gym").font(.caption.bold()).foregroundStyle(.green)
                            }
                        }
                    }
                    NavigationLink {
                        RecapView(person: person, store: store)
                    } label: {
                        Label("Weekly recap", systemImage: "trophy")
                    }
                }

                ForEach(outgoing) { f in
                    Label("Waiting for \(f.name) to accept", systemImage: "hourglass")
                        .font(.subheadline).foregroundStyle(.secondary)
                }

                Button {
                    code = ""
                    showAdd = true
                } label: {
                    Label("Add a friend", systemImage: "person.badge.plus")
                }
                .alert("Add a friend", isPresented: $showAdd) {
                    TextField("Friend code", text: $code)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    Button("Add") {
                        Task { addResult = await store.add(code: code) }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Ask your friend for the 6-letter code under Profile → Friends in Gym Log.")
                }
                .alert(addResult ?? "", isPresented: Binding(get: { addResult != nil }, set: { if !$0 { addResult = nil } })) {
                    Button("OK", role: .cancel) {}
                }

                if !store.cheers.isEmpty {
                    DisclosureGroup("Cheers you got (\(store.cheers.count))") {
                        ForEach(Array(store.cheers.reversed().prefix(10))) { c in
                            HStack(alignment: .top) {
                                Text(c.emoji)
                                VStack(alignment: .leading) {
                                    Text(c.from).font(.subheadline.bold())
                                    if let m = c.message, !m.isEmpty { Text(m).font(.subheadline) }
                                    Text(c.at, style: .relative).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                NavigationLink {
                    FriendPrivacyView(store: store)
                } label: {
                    Label("What friends can see", systemImage: "eye")
                }

                ShareLink(item: AppUpdate.installURL,
                          message: Text("Get Gym Log (or update it): open this link on your iPhone and tap Install.")) {
                    Label("Share the app install link", systemImage: "link")
                }
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        IconBadge(systemName: "person.2.fill", tint: .blue, size: 40)
                        Text(store.keyIsElsewhere ? FriendsStore.keyIsElsewhereText
                             : "See your friends' workouts, PRs, weight and food, and let them see yours. You pick what to share.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Button {
                        showJoin = true
                    } label: {
                        CenteredLabel(store.keyIsElsewhere ? "Start again" : "Start sharing with friends", systemImage: "person.2.wave.2.fill")
                    }
                    .buttonStyle(PrimaryButtonStyle(height: 46))
                    .sheet(isPresented: $showJoin) {
                        JoinFriendsSheet(defaultName: person.givenName ?? "") { name, w, b, f in
                            Task { await store.startSharing(name: name, workouts: w, body: b, food: f) }
                        }
                    }
                }
                .padding(.vertical, 8)
            }

            if store.loading { ProgressView() }
            if let e = store.error { Text(e).font(.caption).foregroundStyle(.red) }
        } footer: {
            if store.me != nil {
                Text("Friends see what you share, updated whenever you open Gym Log. Cheers show up as notifications next time the app is opened.")
            }
        }
        .task { await store.refresh() }
    }
}

struct FriendRowView: View {
    let friend: FriendRow

    var body: some View { wholeView.crowded() }

    @ViewBuilder private var wholeView: some View {
        let s = friend.snapshot
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(Color.accentColor.opacity(0.2))
                Text(String(friend.name.prefix(1)).uppercased()).font(.headline)
            }
            .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(friend.name).font(.headline)
                if let live = s?.liveNow { LiveBadge(live: live) }
                if let st = s?.streak {
                    Text("\(st.weekDone)/\(st.weekPlanned) this week" + (st.weeks > 0 ? " · 🔥 \(st.weeks)-week streak" : ""))
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let t = FriendToday(s), t.hasAnything {
                    HStack(spacing: 10) {
                        if let oz = t.waterOz, let g = t.waterGoal { chip("drop.fill", oz / max(g, 1), .cyan) }
                        if let k = t.kcal, let g = t.kcalTarget { chip("flame.fill", k / max(g, 1), .orange) }
                        if let p = t.protein, let g = t.proteinTarget { chip("fork.knife", p / max(g, 1), .pink) }
                        if let w = t.workedOut { Image(systemName: w ? "checkmark.circle.fill" : "dumbbell")
                            .font(.caption).foregroundStyle(w ? Color.green : Color.secondary) }
                    }
                }
                if let at = friend.snapshot_at {
                    Text("Updated \(at.formatted(.relative(presentation: .named)))")
                        .font(.caption2).foregroundStyle(.tertiary)
                } else {
                    Text("Hasn't synced yet").font(.caption2).foregroundStyle(.tertiary)
                }
            }
        }
    }
}

private func chip(_ icon: String, _ fraction: Double, _ color: Color) -> some View {
    HStack(spacing: 2) {
        Image(systemName: fraction >= 1 ? "checkmark.circle.fill" : icon)
        Text("\(Int(min(fraction, 9.99) * 100))%").monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
    }
    .font(.caption2.bold())
    .foregroundStyle(fraction >= 1 ? Color.green : color)
}

/// A friend's progress today, worked out from what they share.
struct FriendToday {
    var waterOz: Double?
    var waterGoal: Double?
    var kcal: Double?
    var kcalTarget: Double?
    var protein: Double?
    var proteinTarget: Double?
    var workedOut: Bool?

    var hasAnything: Bool { waterOz != nil || kcal != nil || workedOut != nil }

    init?(_ s: FriendSnapshot?) {
        guard let s else { return nil }
        let cal = Calendar.current
        if let water = s.water {
            waterOz = water.last(where: { cal.isDateInToday($0.date) })?.oz ?? 0
            waterGoal = s.waterGoal
        }
        if let food = s.food {
            let today = food.last(where: { cal.isDateInToday($0.date) })
            kcal = today?.kcal ?? 0
            protein = today?.protein ?? 0
            kcalTarget = s.targets?.kcal
            proteinTarget = s.targets?.protein
        }
        if let w = s.workouts {
            workedOut = w.contains { cal.isDateInToday($0.date) }
        }
    }
}

struct GoalRow: View {
    let icon: String
    let label: String
    let value: Double
    let goal: Double
    let unit: String
    let color: Color
    let sent: Bool
    let onNudge: () -> Void

    private var done: Bool { value >= goal * 0.98 }

    var body: some View { wholeView.crowded() }

    @ViewBuilder private var wholeView: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(label, systemImage: done ? "checkmark.circle.fill" : icon)
                    .labelStyle(.titleAndIcon)
                    .foregroundStyle(done ? Color.green : color)
                    .font(.subheadline.bold())
                    .fixedSize()
                Spacer(minLength: 6)
                // Without the unit when there's no room for it, or over two lines.
                ViewThatFits(in: .horizontal) {
                    Text("\(Int(value)) / \(Int(goal)) \(unit)")
                    Text("\(Int(value)) / \(Int(goal))")
                    Text("\(Int(value))\n/ \(Int(goal))").lineLimit(2).multilineTextAlignment(.trailing).minimumScaleFactor(0.6)
                }
                .font(.subheadline.monospacedDigit()).lineLimit(1)
                if !done { NudgeButton(sent: sent, action: onNudge) }
            }
            ProgressView(value: min(value, goal), total: max(goal, 1)).tint(done ? .green : color)
        }
        .padding(.vertical, 2)
    }
}

struct NudgeButton: View {
    let sent: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(sent ? "Sent" : "Nudge", systemImage: sent ? "checkmark" : "bell.fill")
        }
        .buttonStyle(ChipButtonStyle())
        .fixedSize()
        .disabled(sent)
    }
}

struct JoinFriendsSheet: View {
    let defaultName: String
    let onJoin: (String, Bool, Bool, Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var workouts = true
    @State private var body_ = true
    @State private var food = true

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name friends will see", text: $name)
                } header: {
                    Text("Your name")
                }
                Section {
                    Toggle(isOn: $workouts) { MenuLabel("Workouts, lifts and PRs", icon: "dumbbell.fill", tint: .orange) }
                    Toggle(isOn: $body_) { MenuLabel("Body weight and goal", icon: "scalemass.fill", tint: .pink) }
                    Toggle(isOn: $food) { MenuLabel("Food and water", icon: "fork.knife", tint: .green) }
                } header: {
                    Text("What friends can see")
                } footer: {
                    Text("Only people you accept as friends can see this. You can change it or stop sharing anytime. Your data is stored on a Gym Log server.")
                }
            }
            .menuPage("Share with friends")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start") {
                        onJoin(name.trimmingCharacters(in: .whitespaces), workouts, body_, food)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear { name = defaultName }
        }
    }
}

struct FriendPrivacyView: View {
    let store: FriendsStore
    @State private var workouts = true
    @State private var body_ = true
    @State private var food = true
    @State private var confirmLeave = false
    @AppStorage(FriendsSync.announceKey) private var announce = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $announce) { MenuLabel("Tell friends when I start a workout", icon: "bell.fill", tint: .red) }
            } footer: {
                Text("Friends get a notification like \"Alex is at the gym: Push day. Join in?\" Your live status shows in their app either way, if you share workouts.")
            }
            Section {
                Toggle(isOn: $workouts) { MenuLabel("Workouts, lifts and PRs", icon: "dumbbell.fill", tint: .orange) }
                Toggle(isOn: $body_) { MenuLabel("Body weight and goal", icon: "scalemass.fill", tint: .pink) }
                Toggle(isOn: $food) { MenuLabel("Food and water", icon: "fork.knife", tint: .green) }
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if let e = store.error { Text("That wasn't changed. \(e)").foregroundStyle(.red) }
                    Text("Turning something off hides it from all your friends right away.")
                }
            }
            // One change at a time, so what the server has and what these say can't get mixed up.
            .disabled(store.loading)
            Section {
                Button("Stop sharing and delete my friend data", role: .destructive) { confirmLeave = true }
            } footer: {
                Text("Removes you from everyone's friend list and deletes what you've shared from the server. Your workouts on this phone stay.")
            }
        }
        .menuPage("What friends see")
        .onAppear {
            store.error = nil
            store.reload()
            showShares()
        }
        .onChange(of: [workouts, body_, food]) { _, v in
            guard let me = store.me, v != [me.share_workouts, me.share_body, me.share_food] else { return }
            Task {
                await store.updateShares(workouts: v[0], body: v[1], food: v[2])
                // Without a connection the server still shares what it did, so the switches go back.
                showShares()
            }
        }
        .confirmationDialog("Stop sharing?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Stop sharing", role: .destructive) {
                Task {
                    await store.leave()
                    if store.me == nil { dismiss() }
                }
            }
        }
    }

    /// The switches the way the server has them.
    private func showShares() {
        guard let me = store.me else { return }
        workouts = me.share_workouts
        body_ = me.share_body
        food = me.share_food
    }
}

// MARK: - One friend

struct FriendDetailView: View {
    let friend: FriendRow
    let store: FriendsStore
    @State private var sent: String?
    @State private var nudged: Set<String> = []
    @State private var liftIndex = 0
    @State private var confirmRemove = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize

    private let cheers: [(String, String)] = [
        ("🔥", "Keep it up!"), ("💪", "Strong work!"), ("👏", "Proud of you"), ("🏋️", "Gym today?"),
    ]

    private var current: FriendRow { store.friends.first { $0.id == friend.id } ?? friend }

    var body: some View {
        let f = current
        let s = f.snapshot
        List {
            if let t = FriendToday(s), t.hasAnything {
                Section {
                    if let oz = t.waterOz, let goal = t.waterGoal {
                        let size = WaterSettings.inML ? WaterShared.mlPerOz : 1
                        GoalRow(icon: "drop.fill", label: "Water", value: oz * size, goal: goal * size, unit: WaterSettings.inML ? "ml" : "oz", color: .cyan,
                                sent: nudged.contains("water")) {
                            // In percent: they may count in the other unit.
                            nudge("water", "💧", "Drink some water! You're at \(Int(oz / max(goal, 1) * 100))% of your goal today.")
                        }
                    }
                    if let kcal = t.kcal, let target = t.kcalTarget {
                        GoalRow(icon: "flame.fill", label: "Calories", value: kcal, goal: target, unit: "kcal", color: .orange,
                                sent: nudged.contains("kcal")) {
                            nudge("kcal", "🍽️", "Time to eat! You're at \(Int(kcal)) of \(Int(target)) kcal today.")
                        }
                    }
                    if let p = t.protein, let target = t.proteinTarget {
                        GoalRow(icon: "fork.knife", label: "Protein", value: p, goal: target, unit: "g", color: .pink,
                                sent: nudged.contains("protein")) {
                            nudge("protein", "🍗", "Get your protein in! \(Int(p)) of \(Int(target)) g so far today.")
                        }
                    }
                    if let done = t.workedOut {
                        HStack {
                            Label(done ? "Worked out today" : "No workout yet today",
                                  systemImage: done ? "checkmark.circle.fill" : "dumbbell")
                                .foregroundStyle(done ? Color.green : Color.primary)
                            Spacer()
                            if !done {
                                NudgeButton(sent: nudged.contains("gym")) {
                                    nudge("gym", "🏋️", "Gym today? Let's get it 💪")
                                }
                            }
                        }
                    }
                } header: {
                    Text("Today")
                } footer: {
                    if let at = f.snapshot_at {
                        let time = Calendar.current.isDateInToday(at) ? at.formatted(date: .omitted, time: .shortened)
                            : at.formatted(.relative(presentation: .named))
                        Text("As of \(time). Nudges show up as a notification on their phone.")
                    }
                }
            }

            Section {
                HStack(spacing: 8) {
                    ForEach(cheers.indices, id: \.self) { i in
                        let c = cheers[i]
                        Button {
                            Task {
                                if await store.cheer(f, emoji: c.0, message: c.1) { sent = "Sent \(c.0) to \(f.name)" }
                            }
                        } label: {
                            VStack(spacing: 2) {
                                Text(c.0).font(.title2)
                                Text(c.1).font(.caption2).multilineTextAlignment(.center)
                                    // Large text needs two lines; all four take them, so the buttons stay the same height.
                                    .lineLimit(textSize > .xLarge ? 2 : 1, reservesSpace: true).minimumScaleFactor(0.7)
                            }
                            .foregroundStyle(.tint)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8).padding(.horizontal, 2)
                            .background(Design.tileFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                if let e = store.error {
                    Text(e).font(.caption).foregroundStyle(.red)
                } else if let sent {
                    Text(sent).font(.caption).foregroundStyle(.green)
                }
            } header: {
                Text("Send a cheer")
            }

            if s == nil {
                Section { Text("\(f.name) hasn't synced yet. Their stats show up after they open Gym Log.").foregroundStyle(.secondary) }
            }

            if let st = s?.streak {
                Section("This week") {
                    HStack {
                        stat("\(st.weekDone)/\(st.weekPlanned)", "workouts")
                        Divider()
                        stat("\(st.weeks)", "week streak")
                        if let w = s?.workouts?.last {
                            Divider()
                            stat(w.date.formatted(.dateTime.weekday(.abbreviated)), "last workout")
                        }
                    }
                }
            } else if s != nil && !f.share_workouts {
                Section { Label("\(f.name) isn't sharing workouts", systemImage: "eye.slash").foregroundStyle(.secondary) }
            }

            if let ws = s?.workouts, !ws.isEmpty {
                Section("Recent workouts") {
                    ForEach(ws.suffix(8).reversed()) { w in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(w.day).font(.subheadline.bold())
                                Text(w.date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing) {
                                Text("\(w.done)/\(w.total) · \(w.minutes) min").font(.caption.monospacedDigit())
                                if let hr = w.avgHR { Text("♥︎ \(Int(hr)) bpm").font(.caption2).foregroundStyle(.red) }
                            }
                        }
                    }
                }
            }

            if let prs = s?.prs, !prs.isEmpty {
                Section("Best lifts") {
                    ForEach(prs.prefix(10)) { p in
                        HStack {
                            Text(p.exercise).font(.subheadline)
                            Spacer()
                            Text(p.text)
                                .font(.subheadline.monospacedDigit().bold())
                        }
                    }
                }
            }

            if let lifts = s?.lifts, !lifts.isEmpty {
                Section("Lift progress") {
                    Picker("Lift", selection: $liftIndex) {
                        ForEach(lifts.indices, id: \.self) { Text(lifts[$0].exercise).tag($0) }
                    }
                    let l = lifts[min(liftIndex, lifts.count - 1)]
                    Chart(l.points, id: \.date) {
                        LineMark(x: .value("Date", $0.date), y: .value(Units.unit, Units.show($0.value)))
                        PointMark(x: .value("Date", $0.date), y: .value(Units.unit, Units.show($0.value))).symbolSize(20)
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .frame(height: 160)
                }
            }

            if let bw = s?.body, !bw.isEmpty {
                Section("Body weight") {
                    HStack {
                        stat("\(formatWeight(bw.last!.value)) \(Units.unit)", "now")
                        if let g = s?.goalWeight {
                            Divider()
                            stat("\(formatWeight(g)) \(Units.unit)", "goal")
                        }
                        if bw.count > 1 {
                            Divider()
                            let change = bw.last!.value - bw.first!.value
                            stat(String(format: "%+.1f", Units.show(change)), "since \(bw.first!.date.formatted(.dateTime.month(.abbreviated).day()))")
                        }
                    }
                    if bw.count > 1 {
                        Chart {
                            ForEach(bw, id: \.date) {
                                LineMark(x: .value("Date", $0.date), y: .value(Units.unit, Units.show($0.value)))
                            }
                            if let g = s?.goalWeight {
                                RuleMark(y: .value("Goal", Units.show(g))).lineStyle(StrokeStyle(dash: [4, 4])).foregroundStyle(.green)
                            }
                        }
                        .chartYScale(domain: .automatic(includesZero: false))
                        .frame(height: 160)
                    }
                }
            } else if s != nil && !f.share_body {
                Section { Label("\(f.name) isn't sharing body weight", systemImage: "eye.slash").foregroundStyle(.secondary) }
            }

            if let food = s?.food, !food.isEmpty {
                Section("Food (last days logged)") {
                    ForEach(food.suffix(7).reversed(), id: \.date) { d in
                        HStack {
                            Text(Calendar.current.isDateInToday(d.date) ? "Today" : d.date.formatted(.dateTime.weekday(.abbreviated).day()))
                                .font(.subheadline)
                            Spacer()
                            Text("\(Int(d.kcal)) kcal · \(Int(d.protein)) g").font(.subheadline.monospacedDigit())
                                .foregroundStyle(hit(d) ? Color.green : Color.primary)
                        }
                    }
                    if let t = s?.targets {
                        Text("Targets: \(Int(t.kcal)) kcal · \(Int(t.protein)) g protein").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if let water = s?.water, !water.isEmpty {
                Section("Water") {
                    ForEach(water.suffix(5).reversed(), id: \.date) { d in
                        HStack {
                            Text(Calendar.current.isDateInToday(d.date) ? "Today" : d.date.formatted(.dateTime.weekday(.abbreviated).day()))
                            Spacer()
                            Text(WaterShared.format(d.oz, ml: WaterSettings.inML)
                                 + (s?.waterGoal.map { " / " + WaterShared.format($0, ml: WaterSettings.inML) } ?? "")).monospacedDigit()
                        }
                        .font(.subheadline)
                    }
                }
            } else if s != nil && !f.share_food {
                Section { Label("\(f.name) isn't sharing food", systemImage: "eye.slash").foregroundStyle(.secondary) }
            }

            Section {
                Button("Remove friend", role: .destructive) { confirmRemove = true }
            }
        }
        .menuPage(f.name)
        .refreshable { await store.refresh() }
        .confirmationDialog("Remove \(f.name)?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                Task {
                    await store.remove(f)
                    dismiss()
                }
            }
        } message: {
            Text("You'll stop seeing each other's stats. You can add each other again with your codes.")
        }
    }

    private func nudge(_ key: String, _ emoji: String, _ message: String) {
        Task {
            if await store.cheer(current, emoji: emoji, message: message) {
                nudged.insert(key)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
        }
    }

    private func hit(_ d: FriendSnapshot.DayFood) -> Bool {
        current.snapshot?.targets?.met(by: d) ?? false
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.headline.monospacedDigit())
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}
