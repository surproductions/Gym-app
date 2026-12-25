import SwiftUI
import SwiftData

/// App-wide settings, reached from the profile picture: Claude (used by meal photos, the coach, check-ins, plan
/// picks and animations), Apple Health, reminders, calendar, look and backups.
struct AppSettingsView: View {
    @State private var query = ""
    @State private var hasKey = false
    @AppStorage(Units.key) private var useKg = false
    @AppStorage(ThemeSettings.key) private var themeID = Theme.classic.id
    @AppStorage(HealthSettings.onKey) private var healthOn = false
    @AppStorage(CalendarSync.onKey) private var calendarOn = false
    @AppStorage("remindersOn") private var remindersOn = false
    @AppStorage("reminderMinutes") private var reminderMinutes = 17 * 60

    /// The CI build number, to tell test builds apart ("dev" when built locally).
    static var buildStamp: String? {
        guard let s = Bundle.main.object(forInfoDictionaryKey: "GymLogBuildStamp") as? String, !s.isEmpty,
              !s.hasPrefix("$(") else { return nil }
        return s
    }

    /// One line in the list: what it is, its current value, and the page it opens.
    private struct Row: Identifiable {
        let title: String
        let icon: String
        let tint: Color
        let value: String
        let keywords: String
        let page: AnyView
        var id: String { title }
    }

    private var reminderText: String {
        guard remindersOn else { return "Off" }
        let d = Calendar.current.date(bySettingHour: reminderMinutes / 60, minute: reminderMinutes % 60, second: 0, of: .now) ?? .now
        return d.formatted(date: .omitted, time: .shortened)
    }

    private var groups: [(String, [Row])] {
        [
            ("General", [
                Row(title: "Units", icon: "scalemass.fill", tint: .gray, value: useKg ? "kg" : "lb",
                    keywords: "pounds kilograms kg lb weight", page: AnyView(SettingsPage("Units") { UnitsSection() })),
                Row(title: "Appearance", icon: "paintpalette.fill", tint: .purple, value: Theme.named(themeID).name,
                    keywords: "theme colour color dark light icon app icon", page: AnyView(SettingsPage("Appearance") { ThemeSection() })),
                Row(title: "Customize tabs", icon: "square.grid.2x2.fill", tint: .teal, value: "",
                    keywords: "sections home progress food show hide", page: AnyView(TabSectionsView())),
            ]),
            ("Connected", [
                Row(title: "Apple Health", icon: "heart.fill", tint: .pink, value: healthOn ? "On" : "Off",
                    keywords: "health watch calories workouts steps", page: AnyView(SettingsPage("Apple Health") { HealthSettingsSection() })),
                Row(title: "Calendar", icon: "calendar", tint: .red, value: calendarOn ? "On" : "Off",
                    keywords: "calendar events schedule", page: AnyView(SettingsPage("Calendar") { CalendarSyncSection() })),
                Row(title: "Reminders", icon: "bell.fill", tint: .orange, value: reminderText,
                    keywords: "notifications reminder nudge", page: AnyView(SettingsPage("Reminders") { ReminderSection() })),
                Row(title: "Claude AI", icon: "sparkles", tint: Color(red: 0.85, green: 0.47, blue: 0.34),
                    value: hasKey ? "Key saved" : "Not set",
                    keywords: "ai claude key api model animations coach meal photo",
                    page: AnyView(SettingsPage("Claude AI") { ClaudeKeySection() })),
            ]),
            ("Your data", [
                Row(title: "Backup", icon: "externaldrive.fill", tint: .green, value: "",
                    keywords: "backup restore export import file auto", page: AnyView(BackupPage())),
            ]),
        ]
    }

    var body: some View {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        Form {
            ForEach(groups, id: \.0) { group in
                let rows = group.1.filter { q.isEmpty || $0.title.lowercased().contains(q) || $0.keywords.contains(q) }
                if !rows.isEmpty {
                    Section(group.0) {
                        ForEach(rows) { r in
                            NavigationLink { r.page } label: {
                                HStack {
                                    Label(r.title, systemImage: r.icon).tint(r.tint)
                                    Spacer()
                                    Text(r.value).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                        }
                    }
                }
            }
            Section {
            } footer: {
                Text("Gym Log \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""))" + (Self.buildStamp.map { " · build \($0)" } ?? ""))
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search settings")
        .labelStyle(BadgeLabelStyle())
        .cleanSections()
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .themedBackground()
        .onAppear { hasKey = Keychain.claudeKey != nil }
    }
}

/// One settings area on its own page.
struct SettingsPage<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        Form { content }
            .labelStyle(BadgeLabelStyle())
            .cleanSections()
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .themedBackground()
    }
}

/// Backups on their own page (with the file pickers it needs).
struct BackupPage: View {
    @State private var pickers = BackupPickers()

    var body: some View {
        SettingsPage("Backup") { BackupSection(pickers: pickers) }
            .backupPickers(pickers)
    }
}

/// Pounds or kilograms. Everything is stored in pounds, so switching never changes your history.
struct UnitsSection: View {
    @AppStorage(Units.key) private var useKg = false

    var body: some View {
        Section {
            Picker("Weights", selection: $useKg) {
                Text("Pounds (lb)").tag(false)
                Text("Kilograms (kg)").tag(true)
            }
            .pickerStyle(.segmented)
        } header: {
            Text("Units")
        } footer: {
            Text("Switching only changes how weights and distances show and the −/+ steps (2.5 kg instead of 5 lb). Your history, backups and friends stay the same.")
        }
    }
}

/// The Claude API key, the model, and automatic AI animations: one place for everything that uses Claude.
struct ClaudeKeySection: View {
    @AppStorage(NutritionSettings.modelKey) private var model = NutritionSettings.models[0].id
    @AppStorage(AIMoves.autoKey) private var aiAnimations = true
    @State private var apiKey = ""
    @State private var hasKey = false
    @State private var saveFailed = false

    var body: some View {
        Section {
            if hasKey {
                Label("Claude key saved on this phone", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.green)
                Button("Remove key", role: .destructive) {
                    Keychain.set(nil, for: Keychain.claudeAccount)
                    hasKey = false
                }
            } else {
                SecureField("Paste your Claude API key", text: $apiKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Save key") {
                    saveFailed = !Keychain.set(apiKey.trimmingCharacters(in: .whitespacesAndNewlines), for: Keychain.claudeAccount)
                    guard !saveFailed else { return }
                    apiKey = ""
                    hasKey = true
                    AIMoves.shared.autoCreate()
                }
                .disabled(apiKey.trimmingCharacters(in: .whitespaces).isEmpty)
                if saveFailed {
                    Text("This phone didn't let the app save the key. Restart the phone and try again.")
                        .font(.caption).foregroundStyle(.red)
                }
            }
            Picker("Model", selection: $model) {
                ForEach(NutritionSettings.models, id: \.id) { Text($0.label).tag($0.id) }
            }
            Toggle("Make animations for new exercises", isOn: $aiAnimations)
                .onChange(of: aiAnimations) { _, on in if on { AIMoves.shared.autoCreate() } }
        } header: {
            Text("Claude AI")
        } footer: {
            Text("Used for meal photo estimates, the coach, weekly check-ins, training plan picks and exercise animations. Create a key at console.anthropic.com → API Keys. It's stored in this phone's Keychain and only sent to Anthropic. A request usually costs a cent or two, an animation a few cents.")
        }
        .onAppear { hasKey = Keychain.claudeKey != nil }
    }
}

/// Training days and the program, as their own page.
struct TrainingSettingsView: View {
    @AppStorage("trainingDays") private var trainingDaysRaw = "2,3,4,5,6"
    @AppStorage(PlanLibrary.currentKey) private var planIDRaw = PlanLibrary.split5.id
    @AppStorage("activePersonID") private var activePersonID = ""
    @Query(sort: \Person.createdAt) private var people: [Person]
    @Query(sort: \Session.startedAt) private var sessions: [Session]
    @Query(sort: \BodyWeight.date) private var bodyWeights: [BodyWeight]
    @State private var planSheet: PlanSheet?
    @State private var program = ProgramStore.shared

    private enum PlanSheet: String, Identifiable {
        case browse, ask
        var id: String { rawValue }
    }

    private var person: Person? { people.first { $0.id.uuidString == activePersonID } ?? people.first }

    var body: some View {
        Form {
            Section {
                planSummary
                Button { planSheet = .browse } label: {
                    Label("Switch plan", systemImage: "arrow.triangle.2.circlepath")
                }
                Button { planSheet = .ask } label: {
                    Label("Ask AI to pick a plan", systemImage: "sparkles")
                }
            } header: {
                Text("Training plan")
            } footer: {
                Text("Switching keeps your history, charts and PRs. You can switch back any time.")
            }
            Section {
                WeekdayPicker(raw: $trainingDaysRaw)
            } header: {
                Text("Training days")
            } footer: {
                Text("A training day with no workout logged shows as missed on the calendar.")
            }
            Section {
                NavigationLink {
                    ProgramEditorView()
                } label: {
                    Label("Edit program", systemImage: "list.bullet.rectangle")
                }
            } footer: {
                Text("Change days, exercises, sets, reps and rest times.")
            }
        }
        .sheet(item: $planSheet) { mode in
            if let p = person {
                PlanPickerSheet(context: planContext(p), autoAsk: mode == .ask)
            }
        }
        .labelStyle(BadgeLabelStyle())
        .cleanSections()
        .navigationTitle("Training")
        .navigationBarTitleDisplayMode(.inline)
        .themedBackground()
    }
    /// The plan you're on and its days.
    private var planSummary: some View {
        let _ = (planIDRaw, program.days.count)
        let plan = PlanLibrary.plan(PlanLibrary.currentID)
        let colors = plan?.colors ?? [Color(hex: 0x8E8E93), Color(hex: 0x636366)]
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: plan?.symbol ?? "list.bullet.rectangle")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(PlanLibrary.currentName).font(.headline)
                    Text("\(plural(Program.days.count, "workout")) · \(plural(Goals.trainingDays.count, "day")) a week")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            FlowLayout(spacing: 6) {
                ForEach(Program.days) { d in
                    Text(d.short)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Design.tileFill, in: Capsule())
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func planContext(_ p: Person) -> PlanContext {
        let data = HomeData(person: p,
                            sessions: sessions.filter { $0.personID == p.id },
                            sets: [], foods: [], water: [],
                            bodyWeights: bodyWeights.filter { $0.personID == p.id })
        return PlanContext.from(person: p, data: data)
    }
}

/// Friends, as their own page.
struct FriendsPage: View {
    let person: Person

    var body: some View {
        Form { FriendsSection(person: person).id(person.id) }
            .labelStyle(BadgeLabelStyle())
            .cleanSections()
            .navigationTitle("Friends")
            .navigationBarTitleDisplayMode(.inline)
            .themedBackground()
    }
}

/// One row in the Profile menu: a colored badge, a title and a short subtitle.
struct ProfileMenuRow: View {
    let title: String
    let subtitle: String
    let systemImage: String
    let tint: Color
    /// Shown on the right, like "Push Pull Legs" for the plan you're on.
    var value: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(tint.gradient, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.body)
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            if let value {
                Spacer(minLength: 8)
                Text(value).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }
}
