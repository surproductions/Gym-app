import SwiftUI

/// App-wide settings, reached from the profile picture: Claude (used by meal photos, the coach, check-ins, plan
/// picks and animations), Apple Health, reminders, calendar, look and backups.
struct AppSettingsView: View {
    @State private var pickers = BackupPickers()

    /// The CI build number, to tell test builds apart ("dev" when built locally).
    static var buildStamp: String? {
        guard let s = Bundle.main.object(forInfoDictionaryKey: "GymLogBuildStamp") as? String, !s.isEmpty,
              !s.hasPrefix("$(") else { return nil }
        return s
    }

    var body: some View {
        Form {
            UnitsSection()
            ClaudeKeySection()
            HealthSettingsSection()
            ReminderSection()
            CalendarSyncSection()
            ThemeSection()
            BackupSection(pickers: pickers)
            Section {
            } footer: {
                Text("Gym Log \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""))" + (Self.buildStamp.map { " · build \($0)" } ?? ""))
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
            }
        }
        .backupPickers(pickers)
        .labelStyle(BadgeLabelStyle())
        .cleanSections()
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .themedBackground()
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
            Text("Switching only changes how weights show and the −/+ steps (2.5 kg instead of 5 lb). Your history, backups and friends stay the same.")
        }
    }
}

/// The Claude API key, the model, and automatic AI animations: one place for everything that uses Claude.
struct ClaudeKeySection: View {
    @AppStorage(NutritionSettings.modelKey) private var model = NutritionSettings.models[0].id
    @AppStorage(AIMoves.autoKey) private var aiAnimations = true
    @State private var apiKey = ""
    @State private var hasKey = false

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
                    Keychain.set(apiKey.trimmingCharacters(in: .whitespacesAndNewlines), for: Keychain.claudeAccount)
                    apiKey = ""
                    hasKey = true
                    AIMoves.shared.autoCreate()
                }
                .disabled(apiKey.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            Picker("Model", selection: $model) {
                ForEach(NutritionSettings.models, id: \.id) { Text($0.label).tag($0.id) }
            }
            Toggle("Make animations for new exercises", isOn: $aiAnimations)
                .onChange(of: aiAnimations) { _, on in if on { AIMoves.shared.autoCreate() } }
        } header: {
            Text("Claude AI")
        } footer: {
            Text("Used for meal photo estimates, the coach, weekly check-ins, training plan picks and exercise animations. Create a key at console.anthropic.com → API Keys. It's stored in this phone's Keychain and only sent to Anthropic; most requests cost about a cent or less.")
        }
        .onAppear { hasKey = !(Keychain.get(Keychain.claudeAccount) ?? "").isEmpty }
    }
}

/// Training days and the program, as their own page.
struct TrainingSettingsView: View {
    @AppStorage("trainingDays") private var trainingDaysRaw = "2,3,4,5,6"

    var body: some View {
        Form {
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
                Text("Change days, exercises, sets, reps and rest times. To switch to a different plan, use Training plan on the Home tab.")
            }
        }
        .labelStyle(BadgeLabelStyle())
        .cleanSections()
        .navigationTitle("Training")
        .navigationBarTitleDisplayMode(.inline)
        .themedBackground()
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
        }
        .padding(.vertical, 2)
    }
}
