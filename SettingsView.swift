import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Person.createdAt) private var people: [Person]
    @Query(sort: \BodyWeight.date) private var bodyWeights: [BodyWeight]
    @Query private var sessions: [Session]
    @Query private var entries: [WeightEntry]
    @AppStorage("activePersonID") private var activePersonID = ""
    @AppStorage("trainingDays") private var trainingDaysRaw = "2,3,4,5,6"
    @AppStorage(PlanLibrary.currentKey) private var planID = PlanLibrary.split5.id
    @State private var newName = ""
    @State private var todayWeight = ""
    @State private var personToDelete: Person?
    @Environment(\.dismiss) private var dismiss
    /// Opened from the profile picture: shows a Done button.
    var inSheet = false

    init(inSheet: Bool = false) {
        self.inSheet = inSheet
    }

    private var person: Person? {
        people.first { $0.id.uuidString == activePersonID } ?? people.first
    }

    /// The plan you're on, "Custom plan" once the program has been edited (the same as on the Training page).
    private var planName: String {
        _ = planID   // redraws after a switch
        return PlanLibrary.currentName
    }

    var body: some View {
        NavigationStack {
            Form {
                if let p = person {
                    Section { ProfileHero(person: p, sessions: sessions, bodyWeights: bodyWeights) }
                }

                Section {
                    ForEach(people) { p in
                        PersonRow(person: p, isActive: p.id.uuidString == activePersonID) {
                            activePersonID = p.id.uuidString
                        }
                    }
                    .onDelete { idx in
                        if people.count > 1, let i = idx.first { personToDelete = people[i] }
                    }
                    HStack {
                        TextField("Add a friend's name", text: $newName)
                            .submitLabel(.done)
                            .onSubmit(addPerson)
                        Button("Add", action: addPerson)
                            .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } header: {
                    Text("People")
                } footer: {
                    Text("Tap a name to switch who you're logging for. Each person keeps their own weights and calendar.")
                }

                Section {
                    NavigationLink { AppSettingsView() } label: {
                        ProfileMenuRow(title: "Settings", subtitle: "Claude key, reminders, look, backups",
                                       systemImage: "gearshape.fill", tint: .gray)
                    }
                    NavigationLink { TrainingSettingsView() } label: {
                        ProfileMenuRow(title: "Training", subtitle: "Days and program",
                                       systemImage: "dumbbell.fill", tint: .orange,
                                       value: planName)
                    }
                    if let p = person {
                        NavigationLink { FriendsPage(person: p) } label: {
                            ProfileMenuRow(title: "Friends", subtitle: "Share progress and cheer each other on",
                                           systemImage: "person.2.fill", tint: .blue)
                        }
                    }
                }
            }
            .labelStyle(BadgeLabelStyle())
            .cleanSections()
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle("Profile")
            .toolbar {
                if inSheet {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
            }
            .themedBackground()
            .confirmationDialog(
                "Delete \(personToDelete?.givenName ?? "this person")?",
                isPresented: Binding(get: { personToDelete != nil }, set: { if !$0 { personToDelete = nil } }),
                titleVisibility: .visible
            ) {
                Button("Delete person and their history", role: .destructive) {
                    if let p = personToDelete { delete(p) }
                }
            } message: {
                if let p = personToDelete, FriendsIdentity.cachedMe(p.id) != nil {
                    Text("What they share with friends is deleted too.")
                }
            }
        }
    }

    private func addPerson() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        context.insert(Person(name: name))
        newName = ""
    }

    private func delete(_ p: Person) {
        // On disk first: deleting in bulk, below, only finds what's there.
        try? context.save()
        // A workout they had going: its rest timer and the one on the Lock Screen go with it.
        if sessions.contains(where: { $0.personID == p.id && !$0.isFinished }) {
            UserDefaults.standard.set(0.0, forKey: "restEnd")
            RestNotifier.cancel()
            LiveWorkout.end()
        }
        sessions.filter { $0.personID == p.id }.forEach { context.delete($0) }
        entries.filter { $0.personID == p.id }.forEach { context.delete($0) }
        bodyWeights.filter { $0.personID == p.id }.forEach { context.delete($0) }
        // Sets, meals and water too: "their history" is all of it.
        let id = p.id
        try? context.delete(model: SetEntry.self, where: #Predicate { $0.personID == id })
        try? context.delete(model: FoodEntry.self, where: #Predicate { $0.personID == id })
        try? context.delete(model: WaterEntry.self, where: #Predicate { $0.personID == id })
        SavedMealStore.forget(id)
        ExerciseNotes.shared.forget(id)
        LoadKinds.shared.forget(id)
        context.delete(p)
        personToDelete = nil
        let others = people.filter { $0.id != id }
        Task { await FriendsSync.leave(id, stillHere: others) }
    }
}

/// Top of the People tab: who you're logging for, with this week at a glance.
struct ProfileHero: View {
    let person: Person
    let sessions: [Session]
    let bodyWeights: [BodyWeight]
    @AppStorage(ThemeSettings.key) private var themeID = Theme.classic.id

    private var initials: String {
        let parts = person.name.split(separator: " ").prefix(2)
        let s = parts.compactMap { $0.first }.map(String.init).joined()
        return s.isEmpty ? "?" : s.uppercased()
    }

    @State private var appeared = false

    var body: some View {
        let accent = Theme.named(themeID).accent == .primary ? Color.blue : Theme.named(themeID).accent
        let cal = Calendar.current
        let mine = sessions.filter { $0.personID == person.id && $0.endedAt != nil }
        let week = mine.filter { cal.isDate($0.startedAt, equalTo: .now, toGranularity: .weekOfYear) }.count
        let total = mine.count
        let weight = bodyWeights.last { $0.personID == person.id }?.weight
        let goal = person.goalWeight.map { " · Goal \(formatWeight($0)) \(Units.unit)" } ?? ""
        VStack(spacing: 14) {
            Text(initials)
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 78, height: 78)
                .background(LinearGradient(colors: [accent, accent.opacity(0.65)], startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.22), lineWidth: 2))
                .shadow(color: accent.opacity(0.4), radius: 12, y: 6)
                .scaleEffect(appeared ? 1 : 0.7)
                .opacity(appeared ? 1 : 0)
            VStack(spacing: 3) {
                Text(person.name.isEmpty ? "You" : person.name).font(.title2.bold()).lineLimit(1)
                Text("Logging for this person" + goal).font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                heroStat(appeared ? "\(week)" : "0", "This week", "flame.fill", .orange)
                heroStat(appeared ? "\(total)" : "0", "Workouts", "figure.strengthtraining.traditional", .green)
                heroStat(weight.map { "\(formatWeight($0))" } ?? "–", Units.unit, "scalemass.fill", .pink)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .onAppear {
            guard !appeared else { return }
            withAnimation(.spring(response: 0.55, dampingFraction: 0.72).delay(0.05)) { appeared = true }
        }
    }

    private func heroStat(_ value: String, _ label: String, _ symbol: String, _ tint: Color) -> some View {
        VStack(spacing: 6) {
            IconBadge(systemName: symbol, tint: tint, size: 28)
            Text(value).font(.headline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
                .contentTransition(.numericText())
            Text(label).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Design.tileFill, in: RoundedRectangle(cornerRadius: Design.tileCorner, style: .continuous))
    }
}

struct PersonRow: View {
    @Bindable var person: Person
    let isActive: Bool
    let onSelect: () -> Void
    /// The name before it was changed: one left empty goes back to it.
    @State private var savedName = ""
    @FocusState private var typing: Bool

    var body: some View {
        HStack {
            Button(action: onSelect) {
                Image(systemName: isActive ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isActive ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Log for \(person.name)")
            .accessibilityAddTraits(isActive ? .isSelected : [])
            TextField("Name", text: $person.name)
                .focused($typing)
                .onChange(of: typing) { _, now in
                    if now { savedName = person.name } else { keepAName() }
                }
                .onDisappear(perform: keepAName)
        }
    }

    private func keepAName() {
        guard person.modelContext != nil, !person.isDeleted,
              person.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        person.name = savedName.isEmpty ? Person.noName : savedName
    }
}

struct BodyWeightSection: View {
    let person: Person
    let entries: [BodyWeight]
    @Environment(\.modelContext) private var context
    @State private var input = ""
    @State private var goalInput = ""
    @FocusState private var focused: Field?
    private enum Field { case goal, today }

    var body: some View {
        Section {
            HStack {
                Text("Latest")
                Spacer()
                if let last = entries.last {
                    Text("\(formatWeight(last.weight)) \(Units.unit) · \(last.date.formatted(.dateTime.month(.abbreviated).day()))")
                        .foregroundStyle(.secondary)
                } else {
                    Text("Not logged").foregroundStyle(.secondary)
                }
            }
            HStack {
                Text("Goal")
                Spacer()
                TextField(Units.unit, text: $goalInput)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 80)
                    .focused($focused, equals: .goal)
                    .onChange(of: goalInput) { _, _ in saveGoal() }
                if focused == .goal {
                    Button("Done") { focused = nil; hideKeyboard() }
                        .buttonStyle(.borderedProminent)
                }
            }
            if let goal = person.goalWeight, let last = entries.last {
                let diff = goal - last.weight
                Text(abs(diff) < 0.5 ? "Goal reached 🎉"
                     : diff > 0 ? "\(formatWeight(diff)) \(Units.unit) to gain" : "\(formatWeight(-diff)) \(Units.unit) to lose")
                    .foregroundStyle(abs(diff) < 0.5 ? Color.green : Color.secondary)
            }
            HStack {
                TextField("Today's weight (\(Units.unit))", text: $input)
                    .keyboardType(.decimalPad)
                    .focused($focused, equals: .today)
                Button("Log") { log(); focused = nil; hideKeyboard() }
                    .disabled(Units.parseAboveZero(input) == nil)
            }
        } header: {
            Text(person.whose("body weight"))
        } footer: {
            Text("Set the goal above your weight to gain, or below it to lose. Progress and food targets follow it.")
        }
        // (Each row says when it comes up again: not while the goal is being typed.)
        .onAppear { if focused != .goal { goalInput = formatWeight(person.goalWeight) } }
        .onChange(of: person.id) { _, _ in goalInput = formatWeight(person.goalWeight) }
    }

    private func saveGoal() {
        person.goalWeight = Units.parseAboveZero(goalInput)
    }

    private func log() {
        guard let v = Units.parseAboveZero(input) else { return }
        if let existing = entries.last(where: { Calendar.current.isDateInToday($0.date) }) {
            existing.weight = v
        } else {
            context.insert(BodyWeight(personID: person.id, weight: v))
        }
        input = ""
    }
}

struct WeekdayPicker: View {
    @Binding var raw: String
    private let cal = Calendar.current

    private var selected: Set<Int> { Set(raw.split(separator: ",").compactMap { Int($0) }) }

    var body: some View {
        let order = (0..<7).map { (cal.firstWeekday - 1 + $0) % 7 + 1 }
        HStack(spacing: 6) {
            ForEach(order, id: \.self) { wd in
                let on = selected.contains(wd)
                Button {
                    var s = selected
                    if on { s.remove(wd) } else { s.insert(wd) }
                    raw = s.sorted().map(String.init).joined(separator: ",")
                } label: {
                    Text(cal.shortWeekdaySymbols[wd - 1].prefix(2))
                        .font(.subheadline.bold())
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(on ? Color.accentColor : Color(.tertiarySystemFill), in: Capsule())
                        .foregroundStyle(on ? Color.white : Color.primary)
                }
                .buttonStyle(.borderless)
            }
        }
    }
}

struct ReminderSection: View {
    @AppStorage("remindersOn") private var remindersOn = false
    @AppStorage("reminderMinutes") private var reminderMinutes = 17 * 60
    @AppStorage(SmartReminders.key) private var smartOn = false
    @AppStorage("activePersonID") private var activePersonID = ""
    @Query private var sessions: [Session]
    @Query(sort: \Person.createdAt) private var people: [Person]
    @State private var showDenied = false

    private var usualText: String? {
        guard let p = people.first(where: { $0.id.uuidString == activePersonID }) ?? people.first,
              let m = SmartReminders.usualStart(sessions: sessions, personID: p.id),
              let d = Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: .now) else { return nil }
        return d.formatted(date: .omitted, time: .shortened)
    }

    private var time: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(bySettingHour: reminderMinutes / 60, minute: reminderMinutes % 60,
                                      second: 0, of: .now) ?? .now
            },
            set: {
                let c = Calendar.current.dateComponents([.hour, .minute], from: $0)
                reminderMinutes = (c.hour ?? 17) * 60 + (c.minute ?? 0)
            }
        )
    }

    var body: some View {
        Section {
            Toggle("Workout reminders", isOn: $remindersOn)
            if remindersOn {
                DatePicker("Remind me at", selection: time, displayedComponents: .hourAndMinute)
            }
            Toggle("Smart nudge", isOn: $smartOn)
                .alert("Notifications are off", isPresented: $showDenied) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text("To get reminders, turn on notifications for Gym Log in the iPhone Settings app under Notifications.")
                }
        } header: {
            Text("Reminders")
        } footer: {
            Text("On your training days you'll get a reminder with a bit of motivation. It's skipped if you've already been that day.\n\nSmart nudge: if you haven't started an hour after your usual time, you get a nudge. Rest days are skipped. "
                 + (usualText.map { "You usually start around \($0)." } ?? "It learns your usual time after 3 workouts."))
        }
        .onChange(of: smartOn) { _, on in
            guard on else { return }
            Task {
                if !(await Reminders.requestPermission()) {
                    smartOn = false
                    showDenied = true
                }
            }
        }
        .onChange(of: remindersOn) { _, on in
            guard on else { return }
            Task {
                if !(await Reminders.requestPermission()) {
                    remindersOn = false
                    showDenied = true
                }
            }
        }
    }
}
