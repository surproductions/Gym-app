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
                    Toggle("Auto-progression", isOn: $autoProgress)
                    if autoProgress {
                        Picker("Go up after", selection: $autoProgressSessions) {
                            Text("1 session at target").tag(1)
                            Text("2 sessions in a row").tag(2)
                        }
                    }
                    Toggle("Full-screen exercise mode", isOn: $exerciseFullScreen)
                    Toggle("Suggest warm-up sets", isOn: $warmups)
                    Toggle("Start rest timer after each set", isOn: $autoRest)
                    if autoRest {
                        Toggle("Show it full screen", isOn: $restFullScreen)
                    }
                } header: {
                    Text("Progression")
                } footer: {
                    Text("When you hit the top of your rep range on every set, the next workout starts one step heavier (or with less help on assisted moves like machine or band pull-ups: when none is left, you can go on to added weight). Tap Assisted or Added on the exercise to say which you're doing. You'll see a green \"Auto\" note on that exercise. Full-screen mode adds a Start button to each exercise: log sets, rest and move on from one clean screen, with a stopwatch for planks and other timed holds. After the last set of an exercise, the rest timer counts down to the next exercise and its alert names it.")
                }

                Section {
                    Toggle("Remind me to finish workouts", isOn: $workoutNudges)
                } header: {
                    Text("Reminders")
                } footer: {
                    Text("When every exercise is done, a notification reminds you to finish the workout. If nothing is logged for 10 minutes (and again at 30) while a workout is open, you get a \"Still working out?\" reminder, even with the app closed. Finish workout or Keep going right from the notification.")
                }

                Section {
                    Toggle("Make animations for new exercises", isOn: $aiAnimations)
                        .onChange(of: aiAnimations) { _, on in
                            if on { AIMoves.shared.autoCreate() }
                        }
                } header: {
                    Text("AI animations")
                } footer: {
                    Text("When you add an exercise the app has no animation for (in Edit program, or as a swap), Claude draws one automatically, a few cents each with your Claude key from Profile → Settings. You can also make or redo one from any exercise's form tips.")
                }

                Section {
                    Picker("Today", selection: shortBinding) {
                        Text("Full workout").tag(0)
                        ForEach(ShortOnTime.choices, id: \.self) { Text("\($0) minutes").tag($0) }
                    }
                } header: {
                    Text("Short on time")
                } footer: {
                    Text("Keeps your first two main lifts, cuts the rest to 2 sets, and drops the last exercises until it fits. Resets tomorrow.")
                }

                Section {
                    Toggle("Travel mode", isOn: $travelMode)
                    if travelMode {
                        Picker("Equipment", selection: $travelGear) {
                            ForEach(TravelGear.allCases) { Text($0.label).tag($0.rawValue) }
                        }
                    }
                } header: {
                    Text("Travel")
                } footer: {
                    Text("Swaps each lift for a hotel-gym or bodyweight version. Your normal weights stay untouched; turn it off when you're home.")
                }

                Section {
                    Picker("If I miss a day", selection: $splitMode) {
                        ForEach(SplitMode.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                } header: {
                    Text("Missed days")
                } footer: {
                    Text((SplitMode(rawValue: splitMode) ?? .shift).detail)
                }

                Section {
                    Picker("App", selection: $musicApp) {
                        ForEach(GymMusic.App.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                    HStack {
                        TextField("Playlist link (optional)", text: $musicLink)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($linkFocused)
                        if linkFocused {
                            Button("Done") { linkFocused = false }.buttonStyle(.borderedProminent)
                        }
                    }
                    Toggle("Open it when I start a workout", isOn: $musicAutoPlay)
                    Button("Test it") { GymMusic.play() }
                } header: {
                    Text("Gym music")
                } footer: {
                    Text("Paste a playlist link from the app's Share → Copy link. Without a link, the Music button just opens the app.")
                }
            }
            .navigationTitle("Workout options")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.immediately)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
