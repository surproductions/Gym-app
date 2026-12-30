import SwiftUI

/// The slider button on the Workout tab: progression, travel, missed days, short on time and music.
struct WorkoutOptionsSheet: View {
    /// The workout that's going, if any.
    var session: Session? = nil
    @Environment(\.dismiss) private var dismiss
    @AppStorage(TrainingSettings.autoProgressKey) private var autoProgress = true
    @AppStorage(TrainingSettings.autoProgressSessionsKey) private var autoProgressSessions = 1
    @AppStorage(TrainingSettings.travelKey) private var travelMode = false
    @AppStorage(TrainingSettings.travelGearKey) private var travelGear = TravelGear.dumbbells.rawValue
    @AppStorage(TrainingSettings.splitModeKey) private var splitMode = SplitMode.shift.rawValue
    @AppStorage(TrainingSettings.shortOnTimeKey) private var shortOnTimeRaw = ""
    @AppStorage(GymMusic.appKey) private var musicApp = GymMusic.App.spotify.rawValue
    @AppStorage(GymMusic.linkKey) private var musicLink = ""
    @AppStorage(GymMusic.autoKey) private var musicAutoPlay = false
    @AppStorage("autoRest") private var autoRest = true
    @AppStorage("restFullScreen") private var restFullScreen = true
    @AppStorage("exerciseFullScreen") private var exerciseFullScreen = true
    @AppStorage(Warmups.key) private var warmups = true
    @AppStorage(AIMoves.autoKey) private var aiAnimations = true
    @AppStorage(WorkoutNudges.onKey) private var workoutNudges = true
    @FocusState private var linkFocused: Bool

    private var shortBinding: Binding<Int> {
        Binding(
            get: { _ = shortOnTimeRaw; return ShortOnTime.minutes(during: session) ?? 0 },
            set: {
                ShortOnTime.setToday($0 == 0 ? nil : $0)
                shortOnTimeRaw = UserDefaults.standard.string(forKey: TrainingSettings.shortOnTimeKey) ?? ""
            })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(isOn: $autoProgress) {
                        MenuLabel("Auto-progression", "Goes up a step when you hit every rep", icon: "chart.line.uptrend.xyaxis", tint: .green)
                    }
                    if autoProgress {
                        Picker(selection: $autoProgressSessions) {
                            Text("1 session").tag(1)
                            Text("2 in a row").tag(2)
                        } label: {
                            MenuLabel("Go up after", icon: "checkmark.circle.fill", tint: .green)
                        }
                    }
                } header: {
                    Text("Progression")
                } footer: {
                    Text("Assisted moves go the other way: a little less help each time.")
                }

                Section("During a workout") {
                    Toggle(isOn: $exerciseFullScreen) {
                        MenuLabel("Full-screen exercise mode", "One exercise at a time, with a stopwatch for holds",
                                  icon: "arrow.up.left.and.arrow.down.right", tint: .blue)
                    }
                    Toggle(isOn: $warmups) {
                        MenuLabel("Suggest warm-up sets", "Lighter sets before the first heavy one", icon: "flame.fill", tint: .orange)
                    }
                    Toggle(isOn: $autoRest) {
                        MenuLabel("Start rest timer after each set", icon: "timer", tint: .teal)
                    }
                    if autoRest {
                        Toggle(isOn: $restFullScreen) {
                            MenuLabel("Show it full screen", icon: "rectangle.inset.filled", tint: .teal)
                        }
                    }
                    Toggle(isOn: $workoutNudges) {
                        MenuLabel("Remind me to finish workouts", "When every exercise is done, or nothing's logged for 10 minutes",
                                  icon: "bell.fill", tint: .red)
                    }
                }

                Section {
                    Picker(selection: shortBinding) {
                        Text("Off").tag(0)
                        ForEach(ShortOnTime.choices, id: \.self) { Text("\($0) min").tag($0) }
                    } label: {
                        MenuLabel("Short on time", "Keeps your main lifts, trims the rest", icon: "hourglass", tint: .orange)
                    }
                    Toggle(isOn: $travelMode) {
                        MenuLabel("Travel mode", "Hotel-gym or bodyweight versions of each lift", icon: "airplane", tint: .blue)
                    }
                    if travelMode {
                        SegmentedPills(options: [PillOption(value: TravelGear.dumbbells.rawValue, label: "Hotel gym"),
                                                 PillOption(value: TravelGear.none.rawValue, label: "No equipment")],
                                       selection: $travelGear, label: "Equipment")
                    }
                } header: {
                    Text("Today")
                } footer: {
                    Text("Short on time resets tomorrow. Travel mode leaves your normal weights alone.")
                }

                Section {
                    MenuLabel("If I miss a day", icon: "calendar", tint: .purple)
                    SegmentedPills(options: SplitMode.allCases.map { PillOption(value: $0.rawValue, label: $0.label) },
                                   selection: $splitMode, label: "If I miss a day")
                } header: {
                    Text("Missed days")
                } footer: {
                    Text((SplitMode(rawValue: splitMode) ?? .shift).detail)
                }

                Section {
                    Toggle(isOn: $aiAnimations) {
                        MenuLabel("Make animations for new exercises", "Claude draws the ones the app doesn't have, a few cents each",
                                  icon: "sparkles", tint: Design.claude)
                    }
                    .onChange(of: aiAnimations) { _, on in
                        if on { AIMoves.shared.autoCreate() }
                    }
                } header: {
                    Text("AI animations")
                } footer: {
                    Text("Uses your Claude key from Profile → Settings.")
                }

                Section {
                    Picker(selection: $musicApp) {
                        ForEach(GymMusic.App.allCases) { Text($0.label).tag($0.rawValue) }
                    } label: {
                        MenuLabel("App", icon: "music.note", tint: .pink)
                    }
                    HStack(spacing: 12) {
                        IconBadge(systemName: "link", tint: .gray, size: 30)
                        TextField("Playlist link (optional)", text: $musicLink)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($linkFocused)
                        if linkFocused {
                            Button("Done") { linkFocused = false }.buttonStyle(ChipButtonStyle(filled: true))
                        }
                    }
                    Toggle(isOn: $musicAutoPlay) {
                        MenuLabel("Open it when I start a workout", icon: "play.fill", tint: .green)
                    }
                    Button { GymMusic.play() } label: { Label("Test it", systemImage: "speaker.wave.2.fill") }
                } header: {
                    Text("Gym music")
                } footer: {
                    Text("Copy a playlist's link from its Share button. Without one, the Music button just opens the app.")
                }
            }
            .menuPage("Workout options")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
