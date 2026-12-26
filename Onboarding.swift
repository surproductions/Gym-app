import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// MARK: - When to show it

enum Onboarding {
    static let doneKey = "onboardingDone"
    static let inProgressKey = "onboardingInProgress"

    /// First launch only. Someone updating from an older version already has an active person saved, so they
    /// never see it; someone who closed the app halfway through setup sees it again.
    static var shouldShow: Bool {
        let d = UserDefaults.standard
        #if DEBUG
        if d.bool(forKey: "dbgReset") { return false }   // UI tests start from an empty app, past setup
        #endif
        if d.bool(forKey: doneKey) { return false }
        return (d.string(forKey: "activePersonID") ?? "").isEmpty || d.bool(forKey: inProgressKey)
    }

    static func markDone() {
        let d = UserDefaults.standard
        d.set(true, forKey: doneKey)
        d.removeObject(forKey: inProgressKey)
    }

    /// What setup asked for, saved into the app: the person's name, goal and height, today's weight and the plan.
    @MainActor
    static func save(name: String, weightLb: Double?, goalLb: Double?, heightIn: Double?, planID: String?,
                     birthYear: Int? = nil, sex: TargetMath.Sex? = nil, context: ModelContext) {
        let people = (try? context.fetch(FetchDescriptor<Person>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        let activeID = UserDefaults.standard.string(forKey: "activePersonID") ?? ""
        let person: Person
        if let p = people.first(where: { $0.id.uuidString == activeID }) ?? people.first {
            person = p
        } else {
            person = Person(name: Person.noName)
            context.insert(person)
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        person.name = trimmed.isEmpty ? (person.name.isEmpty ? Person.noName : person.name) : trimmed
        if let goalLb, goalLb > 0 { person.goalWeight = goalLb }
        if let heightIn, heightIn > 0 { person.height = heightIn }
        if let birthYear { person.birthYear = birthYear }
        if let sex { person.sex = sex == .unspecified ? nil : sex.rawValue }
        // Calories and protein stay unset, so they're worked out from these facts and follow your weight.
        if let weightLb, weightLb > 0 {
            let bodies = (try? context.fetch(FetchDescriptor<BodyWeight>())) ?? []
            BodyWeightLog.save(weightLb, person: person, entries: bodies, context: context)
        }
        UserDefaults.standard.set(person.id.uuidString, forKey: "activePersonID")
        if let planID, let plan = PlanLibrary.plan(planID) { PlanLibrary.choose(plan) }
        try? context.save()
        markDone()
    }
}

/// Heights are stored in inches; shown as 5′ 10″ or 178 cm.
enum Height {
    static let cmPerInch = 2.54

    static func format(_ inches: Double?) -> String {
        guard let inches, inches > 0 else { return "Not set" }
        if Units.isKg { return "\(Int((inches * cmPerInch).rounded())) cm" }
        let total = Int(inches.rounded())
        return "\(total / 12)′ \(total % 12)″"
    }
}

// MARK: - The setup flow

struct OnboardingView: View {
    enum Step: Int, CaseIterable {
        case welcome, name, body, height, about, plan, targets, tour, done, restore

        /// The steps counted in the progress bar.
        static let counted: [Step] = [.name, .body, .height, .about, .plan, .targets, .tour]
    }

    var start: Step = .welcome
    let onFinish: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(Units.key) private var useKg = false
    @AppStorage(ThemeSettings.key) private var themeID = Theme.classic.id

    @State private var step: Step = .welcome
    @State private var forward = true
    @State private var name = ""
    @State private var weight: Double = 170
    @State private var goalKind: GoalKind = .maintain
    @State private var goal: Double = 165
    /// Until you set a goal weight yourself, it goes along with today's.
    @State private var pickedGoal = false
    @State private var heightIn: Double = 69
    @State private var planID = PlanLibrary.split5.id
    @State private var age = 30
    @State private var sex: TargetMath.Sex = .unspecified
    @State private var days = 4
    @State private var experience: TargetMath.Experience = .some
    /// Once you pick a plan yourself, changing days or experience doesn't replace it.
    @State private var pickedPlan = false
    @State private var tourPage = 0
    @State private var started = false
    @FocusState private var nameFocused: Bool

    enum GoalKind: String, CaseIterable, Identifiable {
        case lose = "Lose", maintain = "Maintain", gain = "Gain"
        var id: String { rawValue }
    }

    private var accent: Color {
        let a = Theme.named(themeID).accent
        return a == .primary ? .blue : a
    }

    var body: some View { wholeView.crowded() }

    @ViewBuilder private var wholeView: some View {
        ZStack {
            OnboardingBackdrop(tint: accent)
            VStack(spacing: 0) {
                topBar
                ZStack {
                    page(step)
                        .id(step)
                        .transition(.asymmetric(
                            insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                            removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
            }
        }
        .tint(accent)
        .onAppear {
            guard !started else { return }
            started = true
            step = start
            UserDefaults.standard.set(true, forKey: Onboarding.inProgressKey)
        }
        .sensoryFeedback(.selection, trigger: step)
    }

    // MARK: Navigation

    private func go(_ to: Step) {
        nameFocused = false
        // Restore slides in from the right; leaving it for setup keeps going forward.
        forward = to == .restore || (step == .restore ? to != .welcome : to.rawValue > step.rawValue)
        if reduceMotion { step = to } else { withAnimation(.spring(response: 0.5, dampingFraction: 0.88)) { step = to } }
    }

    private func next() {
        switch step {
        case .welcome: go(.name)
        case .name: go(.body)
        case .body:
            settleGoal()
            go(.height)
        case .height: go(.about)
        case .about: go(.plan)
        case .plan: go(.targets)
        case .targets: go(.tour)
        case .tour:
            if tourPage < TourCard.all.count - 1 {
                withAnimation(Design.spring) { tourPage += 1 }
            } else {
                go(.done)
            }
        case .done: finish()
        case .restore: go(.name)
        }
    }

    private func back() {
        switch step {
        case .name, .restore: go(.welcome)
        case .body: go(.name)
        case .height: go(.body)
        case .about: go(.height)
        case .plan: go(.about)
        case .targets: go(.plan)
        case .tour:
            if tourPage > 0 { withAnimation(Design.spring) { tourPage -= 1 } } else { go(.targets) }
        case .done: go(.tour)
        case .welcome: break
        }
    }

    private func finish() {
        Onboarding.save(name: name, weightLb: weight, goalLb: goalLb, heightIn: heightIn, planID: planID,
                        birthYear: TargetMath.currentYear - age, sex: sex, context: context)
        // Metric weights usually mean metric water too.
        UserDefaults.standard.set(useKg, forKey: WaterSettings.unitKey)
        onFinish()
    }

    private var goalLb: Double? { goalKind == .maintain ? weight : goal }

    private var recommendation: (plan: TrainingPlan, why: String) {
        TargetMath.recommendedPlan(days: days, experience: experience,
                                   direction: TargetMath.direction(weightLb: weight, goalLb: goalLb))
    }

    private var trainingDaysPerWeek: Int { PlanLibrary.plan(planID)?.perWeek ?? days }

    private var calories: Double {
        TargetMath.calories(weightLb: weight, heightIn: heightIn, age: age, sex: sex,
                            trainingDays: trainingDaysPerWeek, goalLb: goalLb)
    }

    private func waterText(_ oz: Double) -> String {
        useKg ? String(format: "%.1f L", oz * 29.5735 / 1000) : "\(Int(oz)) oz"
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack(spacing: 14) {
            if step != .welcome {
                Button(action: back) {
                    Image(systemName: "chevron.left")
                        .font(.headline)
                        .frame(width: 40, height: 40)
                        .background(Design.tileFill, in: Circle())
                }
                .buttonStyle(PressableStyle(scale: 0.9))
                .accessibilityLabel("Back")
            }
            if let index = Step.counted.firstIndex(of: step) {
                HStack(spacing: 6) {
                    ForEach(Step.counted.indices, id: \.self) { i in
                        Capsule()
                            .fill(i <= index ? accent : Color.secondary.opacity(0.22))
                            .frame(height: 5)
                    }
                }
                .animation(Design.spring, value: step)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Step \(index + 1) of \(Step.counted.count)")
            } else {
                Spacer()
            }
            if step != .done && step != .restore {
                Button("Skip") { go(.restore) }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12).frame(height: 40)
                    .background(Design.tileFill, in: Capsule())
                    .buttonStyle(PressableStyle(scale: 0.94))
                    .accessibilityHint("Skips setup. You can bring back a backup if you've used Gym Log before.")
            }
        }
        .frame(height: 44)
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    // MARK: Pages

    @ViewBuilder
    private func page(_ s: Step) -> some View {
        switch s {
        case .welcome: welcome
        case .name: namePage
        case .body: bodyPage
        case .height: heightPage
        case .about: aboutPage
        case .plan: planPage
        case .targets: targetsPage
        case .tour: tourPageView
        case .done: donePage
        case .restore: RestorePage(tint: accent, onNew: { go(.name) }, onDone: {
            Onboarding.markDone()
            onFinish()
        })
        }
    }

    /// Title and subtitle at the top of a page.
    private func header(_ symbol: String, _ title: String, _ subtitle: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 60, height: 60)
                .background(accent.gradient, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(color: accent.opacity(0.35), radius: 12, y: 6)
                .symbolEffect(.bounce, value: step)
                .staggeredAppear(0)
            Text(title)
                .font(.system(.title, design: .rounded).weight(.bold))
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.7)   // With no room for a second line (small iPhones), smaller beats cut off.
                .staggeredAppear(1)
            Text(subtitle)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .staggeredAppear(2)
        }
        .padding(.horizontal, 28)
        .padding(.top, 18)
    }

    private func continueButton(_ title: String = "Continue", enabled: Bool = true) -> some View {
        Button(action: next) { Text(title) }
            .buttonStyle(PrimaryButtonStyle(tint: accent))
            .disabled(!enabled)
            .opacity(enabled ? 1 : 0.5)
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
    }

    // Welcome

    private var welcome: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 10)
            WelcomeFigures(tint: accent)
                .frame(width: 230, height: 230)
                .staggeredAppear(0)
            VStack(spacing: 10) {
                Text("Gym Log")
                    .font(.system(size: 44, weight: .heavy, design: .rounded))
                    .staggeredAppear(1)
                Text("Your workouts, food and progress, all in one place.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .staggeredAppear(2)
            }
            .padding(.horizontal, 32)
            .padding(.top, 18)
            HStack(spacing: 8) {
                featurePill("dumbbell.fill", "Lifts", .orange)
                featurePill("chart.line.uptrend.xyaxis", "Progress", .green)
                featurePill("fork.knife", "Food", .pink)
                featurePill("drop.fill", "Water", .cyan)
            }
            .dynamicTypeSize(...DynamicTypeSize.xLarge)   // Four in a row: any bigger and one ends in dots.
            .padding(.horizontal, 16)
            .padding(.top, 22)
            .staggeredAppear(3)
            Spacer(minLength: 10)
            VStack(spacing: 10) {
                Button { go(.name) } label: { Text("Get started") }
                    .buttonStyle(PrimaryButtonStyle(tint: accent))
                Button { go(.restore) } label: { Text("I've used Gym Log before") }
                    .buttonStyle(SecondaryButtonStyle())
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
            .staggeredAppear(4)
        }
    }

    private func featurePill(_ symbol: String, _ title: String, _ tint: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.caption.weight(.bold)).foregroundStyle(tint)
            Text(title).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 9).padding(.vertical, 7)
        .background(tint.opacity(0.13), in: Capsule())
    }

    // Name

    private var namePage: some View {
        VStack(spacing: 0) {
            header("person.fill", "What should we call you?", "It shows on your Home screen and to friends you add.")
            VStack(spacing: 8) {
                TextField("Your name", text: $name)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .multilineTextAlignment(.center)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.next)
                    .focused($nameFocused)
                    .onSubmit(next)
                    .padding(.vertical, 14)
                    .padding(.horizontal, 16)
                    .background(Design.raised, in: RoundedRectangle(cornerRadius: Design.cardCorner, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: Design.cardCorner, style: .continuous)
                            .strokeBorder(nameFocused ? accent.opacity(0.7) : Color.clear, lineWidth: 2)
                    }
                    .animation(.easeOut(duration: 0.2), value: nameFocused)
                Text("You can add more people later, like a training partner.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 24)
            .padding(.top, 28)
            .staggeredAppear(3)
            Spacer()
            continueButton(enabled: !name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .task {
            // Bring the keyboard up once the page has slid in (not while it's moving).
            try? await Task.sleep(nanoseconds: 550_000_000)
            nameFocused = true
        }
    }

    // Weight and goal

    private var bodyPage: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    header("scalemass.fill", "Your weight", "Used for your progress chart, water goal and food targets.")
                    VStack(spacing: 18) {
                        Picker("Units", selection: $useKg) {
                            Text("Pounds (lb)").tag(false)
                            Text("Kilograms (kg)").tag(true)
                        }
                        .pickerStyle(.segmented)

                        VStack(spacing: 10) {
                            Text("TODAY").font(.caption.weight(.heavy)).foregroundStyle(.secondary)
                            WeightInput(value: $weight, tint: accent, coarse: true)
                                .padding(.horizontal, 16)
                        }
                        .padding(.vertical, 16)
                        .frame(maxWidth: .infinity)
                        .background(Design.raised, in: RoundedRectangle(cornerRadius: Design.cardCorner, style: .continuous))

                        VStack(spacing: 12) {
                            Text("YOUR GOAL").font(.caption.weight(.heavy)).foregroundStyle(.secondary)
                            Picker("Goal", selection: $goalKind) {
                                ForEach(GoalKind.allCases) { Text($0.rawValue).tag($0) }
                            }
                            .pickerStyle(.segmented)
                            .padding(.horizontal, 16)
                            if goalKind != .maintain {
                                WeightInput(value: Binding(get: { goal }, set: { goal = $0; pickedGoal = true }),
                                            tint: goalKind == .lose ? .green : .orange, coarse: true)
                                    .padding(.horizontal, 16)
                                    .transition(.opacity.combined(with: .scale(scale: 0.95)))
                            } else {
                                Text("Keep your weight about where it is.")
                                    .font(.subheadline).foregroundStyle(.secondary)
                                    .frame(height: 70)
                            }
                        }
                        .padding(.vertical, 16)
                        .frame(maxWidth: .infinity)
                        .background(Design.raised, in: RoundedRectangle(cornerRadius: Design.cardCorner, style: .continuous))
                        .animation(Design.spring, value: goalKind)
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 24)
                    .staggeredAppear(3)
                }
                .padding(.bottom, 16)
            }
            .scrollIndicators(.hidden)
            continueButton()
        }
        .onChange(of: goalKind) { _, _ in suggestGoal() }
        // Picking "Lose" first and then typing a lower weight left a goal above it, and food targets for gaining. (Not one
        // you set: while 180 is being typed the weight is 1 for a moment.)
        .onChange(of: weight) { _, _ in if !pickedGoal { suggestGoal() } }
    }

    /// Puts the goal a sensible distance from today's weight, unless you set one that makes sense.
    private func suggestGoal() {
        let gap = Units.toLb(Units.isKg ? 5 : 10)
        if goalKind == .lose && (!pickedGoal || goal >= weight) { goal = max(1, weight - gap) }
        if goalKind == .gain && (!pickedGoal || goal <= weight) { goal = weight + gap }
    }

    /// Both numbers set by hand and they don't go with the word: the numbers count.
    private func settleGoal() {
        guard pickedGoal, goalKind != .maintain else { return }
        goalKind = goal < weight ? .lose : goal > weight ? .gain : .maintain
    }

    // Height

    private var heightPage: some View {
        VStack(spacing: 0) {
            header("ruler.fill", "How tall are you?", "Helps Claude suggest plans and food targets that fit you.")
            VStack(spacing: 6) {
                Text(Height.format(heightIn))
                    .font(.system(size: 44, weight: .bold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText(value: heightIn))
                    .animation(.snappy, value: heightIn)
                HeightWheel(inches: $heightIn)
                    .frame(height: 170)
            }
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity)
            .background(Design.raised, in: RoundedRectangle(cornerRadius: Design.cardCorner, style: .continuous))
            .padding(.horizontal, 24)
            .padding(.top, 24)
            .staggeredAppear(3)
            Spacer()
            continueButton()
        }
    }

    // Age and sex (for calories)

    private var aboutPage: some View {
        VStack(spacing: 0) {
            header("person.text.rectangle.fill", "A bit about you", "Your age and body type change how many calories you burn.")
            VStack(spacing: 16) {
                VStack(spacing: 4) {
                    Text("AGE").font(.caption.weight(.heavy)).foregroundStyle(.secondary)
                    Picker("Age", selection: $age) {
                        ForEach(13...90, id: \.self) { Text("\($0) years").tag($0) }
                    }
                    .pickerStyle(.wheel)
                    .frame(height: 140)
                }
                .padding(.top, 14)
                .frame(maxWidth: .infinity)
                .background(Design.raised, in: RoundedRectangle(cornerRadius: Design.cardCorner, style: .continuous))

                VStack(spacing: 12) {
                    Text("SEX").font(.caption.weight(.heavy)).foregroundStyle(.secondary)
                    Picker("Sex", selection: $sex) {
                        ForEach(TargetMath.Sex.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Text("Only used to estimate calories. \"Rather not say\" uses an average.")
                        .font(.caption).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(16)
                .frame(maxWidth: .infinity)
                .background(Design.raised, in: RoundedRectangle(cornerRadius: Design.cardCorner, style: .continuous))
            }
            .padding(.horizontal, 24)
            .padding(.top, 24)
            .staggeredAppear(3)
            Spacer()
            continueButton()
        }
    }

    // Daily targets, worked out on the phone

    private var targetsPage: some View {
        let protein = TargetMath.protein(weightLb: weight, goalLb: goalLb)
        let water = TargetMath.water(weightLb: weight)
        let bmi = TargetMath.bmi(weightLb: weight, heightIn: heightIn)
        let dir = TargetMath.direction(weightLb: weight, goalLb: goalLb)
        let burn = TargetMath.restingCalories(weightLb: weight, heightIn: heightIn, age: age, sex: sex)
            * TargetMath.activityFactor(trainingDays: trainingDaysPerWeek)
        let change: String = switch dir {
        case .lose: bmi < 18.5 ? "Kept at maintenance: your weight is already in the lower range."
            : "About \(Int((burn - calories).rounded())) under what you burn, to lose about \(Units.isKg ? "0.5 kg" : "1 lb") a week."
        case .gain: "About \(Int((calories - burn).rounded())) over what you burn, for lean gains."
        case .maintain: "About what you burn, to keep your weight steady."
        }
        return VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    header("target", "Your daily targets", "Worked out from your answers, right on your phone.")
                    VStack(spacing: 10) {
                        TargetTile(symbol: "flame.fill", title: "Calories", value: calories, unit: "kcal", tint: .orange,
                                   detail: change, index: 0)
                        HStack(spacing: 10) {
                            TargetTile(symbol: "bolt.heart.fill", title: "Protein", value: protein, unit: "g", tint: .pink,
                                       detail: dir == .lose ? "Keeps your muscle" : "Builds muscle", index: 1)
                            TargetTile(symbol: "drop.fill", title: "Water", value: useKg ? water.rest * 29.5735 / 1000 : water.rest,
                                       unit: useKg ? "L" : "oz", tint: .cyan, decimals: useKg ? 1 : 0,
                                       detail: "\(waterText(water.training)) on training days", index: 2)
                        }
                        HStack(spacing: 12) {
                            IconBadge(systemName: "figure.stand", tint: .purple, size: 36)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("BMI \(String(format: "%.1f", bmi))").font(.headline.monospacedDigit())
                                Text("\(TargetMath.bmiLabel(bmi)). BMI doesn't count muscle, so lifters often read high.")
                                    .font(.caption).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(14)
                        .background(Design.raised, in: RoundedRectangle(cornerRadius: Design.cardCorner, style: .continuous))
                        .staggeredAppear(3)
                        HStack(alignment: .top, spacing: 12) {
                            IconBadge(systemName: "lightbulb.fill", tint: .yellow, size: 36)
                            Text(TargetMath.tip(dir)).font(.subheadline)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(14)
                        .background(Design.raised, in: RoundedRectangle(cornerRadius: Design.cardCorner, style: .continuous))
                        .staggeredAppear(4)
                        Text("They update as your weight changes. Set your own any time in Food → settings.")
                            .font(.caption).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.top, 4)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 22)
                }
                .padding(.bottom, 16)
            }
            .scrollIndicators(.hidden)
            continueButton()
        }
    }

    // Plan

    private var planPage: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    header("calendar.badge.checkmark", "Pick a program", "We'll recommend one from your goal and schedule. Switch any time in Profile → Training.")
                    planQuestions
                        .padding(.horizontal, 20)
                        .padding(.top, 22)
                        .staggeredAppear(3)
                    recommendationCard
                        .padding(.horizontal, 20)
                        .padding(.top, 12)
                        .staggeredAppear(4)
                    VStack(spacing: 10) {
                        ForEach(Array(PlanLibrary.all.enumerated()), id: \.element.id) { i, plan in
                            planRow(plan).staggeredAppear(5 + i)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                }
                .padding(.bottom, 16)
            }
            .scrollIndicators(.hidden)
            continueButton()
        }
        .onAppear { if !pickedPlan { planID = recommendation.plan.id } }
        .onChange(of: days) { _, _ in followRecommendation() }
        .onChange(of: experience) { _, _ in followRecommendation() }
    }

    private func followRecommendation() {
        guard !pickedPlan else { return }
        withAnimation(Design.spring) { planID = recommendation.plan.id }
    }

    private var planQuestions: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("DAYS A WEEK YOU CAN TRAIN").font(.caption.weight(.heavy)).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                ForEach(2...6, id: \.self) { n in
                    Button {
                        withAnimation(Design.spring) { days = n }
                    } label: {
                        Text("\(n)")
                            .font(.headline.monospacedDigit())
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(days == n ? accent : Design.tileFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .foregroundStyle(days == n ? Color.white : Color.primary)
                    }
                    .buttonStyle(PressableStyle(scale: 0.94))
                    .accessibilityLabel("\(n) days a week")
                    .accessibilityAddTraits(days == n ? .isSelected : [])
                }
            }
            Text("LIFTING EXPERIENCE").font(.caption.weight(.heavy)).foregroundStyle(.secondary)
            Picker("Experience", selection: $experience) {
                ForEach(TargetMath.Experience.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
        }
        .padding(16)
        .background(Design.raised, in: RoundedRectangle(cornerRadius: Design.cardCorner, style: .continuous))
        .sensoryFeedback(.selection, trigger: days)
    }

    private var recommendationCard: some View {
        let rec = recommendation
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: "sparkles")
                .font(.headline)
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(LinearGradient(colors: rec.plan.colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text("Recommended: \(rec.plan.name)").font(.subheadline.weight(.bold))
                Text(rec.why).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if pickedPlan && planID != rec.plan.id {
                    Button("Use the recommended plan") {
                        pickedPlan = false
                        withAnimation(Design.spring) { planID = rec.plan.id }
                    }
                    .font(.caption.weight(.bold))
                    .padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(rec.plan.colors[0].opacity(0.12), in: RoundedRectangle(cornerRadius: Design.cardCorner, style: .continuous))
        .animation(Design.spring, value: rec.plan.id)
    }

    private func planRow(_ plan: TrainingPlan) -> some View {
        let selected = plan.id == planID
        let recommended = plan.id == recommendation.plan.id
        return Button {
            pickedPlan = true
            withAnimation(Design.spring) { planID = plan.id }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: plan.symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 46, height: 46)
                    .background(LinearGradient(colors: plan.colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(plan.name).font(.headline).foregroundStyle(.primary)
                        if recommended {
                            Text("For you").font(.caption2.weight(.heavy))
                                .padding(.horizontal, 7).padding(.vertical, 3)
                                .background(plan.colors[0].opacity(0.16), in: Capsule())
                                .foregroundStyle(plan.colors[0])
                        }
                    }
                    Text("\(plan.perWeek) days · \(plan.weekdayText)").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    if selected {
                        Text(plan.blurb)
                            .font(.caption).foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .transition(.opacity)
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(selected ? plan.colors[0] : Color.secondary.opacity(0.4))
                    .contentTransition(.symbolEffect(.replace))
            }
            .padding(14)
            .background(Design.raised, in: RoundedRectangle(cornerRadius: Design.cardCorner, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Design.cardCorner, style: .continuous)
                    .strokeBorder(selected ? plan.colors[0].opacity(0.8) : Color.clear, lineWidth: 2)
            }
        }
        .buttonStyle(PressableStyle(scale: 0.98))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // Quick tour

    private var tourPageView: some View {
        VStack(spacing: 0) {
            Text("Quick tour")
                .font(.system(.title, design: .rounded).weight(.bold))
                .padding(.top, 18)
            TabView(selection: $tourPage) {
                ForEach(Array(TourCard.all.enumerated()), id: \.offset) { i, card in
                    TourCardView(card: card, active: tourPage == i)
                        .padding(.horizontal, 24)
                        .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            HStack(spacing: 7) {
                ForEach(TourCard.all.indices, id: \.self) { i in
                    Capsule()
                        .fill(i == tourPage ? accent : Color.secondary.opacity(0.3))
                        .frame(width: i == tourPage ? 22 : 7, height: 7)
                }
            }
            .animation(Design.spring, value: tourPage)
            .padding(.bottom, 16)
            .accessibilityHidden(true)
            continueButton(tourPage < TourCard.all.count - 1 ? "Next" : "Continue")
        }
    }

    // Done

    private var donePage: some View {
        let plan = PlanLibrary.plan(planID)
        let first = name.trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init) ?? ""
        return VStack(spacing: 0) {
            Spacer()
            DoneCheck(tint: accent)
                .frame(width: 110, height: 110)
            Text(first.isEmpty ? "You're all set" : "You're all set, \(first)")
                .font(.system(.largeTitle, design: .rounded).weight(.bold))
                .multilineTextAlignment(.center)
                .padding(.top, 20)
                .padding(.horizontal, 24)
                .staggeredAppear(1)
            Text("Your first workout is waiting on the Workout tab.")
                .font(.body).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.7)   // With no room for a second line (small iPhones), smaller beats cut off.
                .padding(.top, 8)
                .padding(.horizontal, 32)
                .staggeredAppear(2)
            VStack(spacing: 8) {
                if let plan { summaryRow(plan.symbol, "Program", plan.name, plan.colors[0]) }
                summaryRow("scalemass.fill", "Weight", "\(formatWeight(weight)) \(Units.unit)", .pink)
                summaryRow("flag.checkered", "Goal",
                           goalKind == .maintain ? "Maintain" : "\(goalKind.rawValue) to \(formatWeight(goal)) \(Units.unit)", .green)
                summaryRow("ruler.fill", "Height", Height.format(heightIn), .purple)
                summaryRow("flame.fill", "Daily food", "\(Int(calories)) kcal · \(Int(TargetMath.protein(weightLb: weight, goalLb: goalLb))) g protein", .orange)
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .staggeredAppear(3)
            Spacer()
            continueButton("Start training")
        }
    }

    private func summaryRow(_ symbol: String, _ title: String, _ value: String, _ tint: Color) -> some View {
        HStack(spacing: 12) {
            IconBadge(systemName: symbol, tint: tint, size: 30)
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Design.raised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - Pieces

/// A target with its number counting up when the page appears.
private struct TargetTile: View {
    let symbol: String
    let title: String
    let value: Double
    let unit: String
    let tint: Color
    var decimals = 0
    let detail: String
    let index: Int
    @State private var shown: Double = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                IconBadge(systemName: symbol, tint: tint, size: 30)
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(decimals == 0 ? "\(Int(shown.rounded()))" : String(format: "%.1f", shown))
                    .font(.system(size: 30, weight: .bold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText(value: shown))
                Text(unit).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            }
            Text(detail).font(.caption).foregroundStyle(.secondary)
                .lineLimit(3).minimumScaleFactor(0.85)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Design.raised, in: RoundedRectangle(cornerRadius: Design.cardCorner, style: .continuous))
        .staggeredAppear(index)
        .onAppear {
            withAnimation(.spring(response: 0.9, dampingFraction: 0.9).delay(0.15 + Double(index) * 0.1)) { shown = value }
        }
        .onChange(of: value) { _, v in withAnimation(.snappy) { shown = v } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(decimals == 0 ? String(Int(value.rounded())) : String(format: "%.1f", value)) \(unit). \(detail)")
    }
}

/// A soft glow of the accent color behind every page, drifting slowly.
private struct OnboardingBackdrop: View {
    let tint: Color
    @State private var drift = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Design.canvas
            Circle()
                .fill(tint.opacity(0.22))
                .frame(width: 380, height: 380)
                .blur(radius: 90)
                .offset(x: drift ? 120 : -100, y: drift ? -260 : -200)
            Circle()
                .fill(Color.purple.opacity(0.14))
                .frame(width: 320, height: 320)
                .blur(radius: 90)
                .offset(x: drift ? -120 : 110, y: drift ? 300 : 240)
        }
        .ignoresSafeArea()
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 9).repeatForever(autoreverses: true)) { drift = true }
        }
        .accessibilityHidden(true)
    }
}

/// The app's own exercise animations, taking turns on the welcome screen.
private struct WelcomeFigures: View {
    let tint: Color
    @State private var index = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let moves = ["barbell squat", "bench press", "pull-up", "dumbbell curl"].map(ExerciseMoves.library)

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 56, style: .continuous)
        ZStack {
            shape.fill(LinearGradient(colors: [tint.opacity(0.22), tint.opacity(0.05)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing))
            shape.strokeBorder(tint.opacity(0.18), lineWidth: 1)
            ExerciseFigure(move: Self.moves[index], interactive: false)
                .padding(26)
                .id(index)
                .transition(.opacity.combined(with: .scale(scale: 0.92)))
        }
        .shadow(color: tint.opacity(0.25), radius: 30, y: 14)
        .task {
            guard !reduceMotion else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_400_000_000)
                guard !Task.isCancelled else { break }
                withAnimation(.easeInOut(duration: 0.45)) { index = (index + 1) % Self.moves.count }
            }
        }
        .accessibilityHidden(true)
    }
}

/// A check mark that draws itself inside a ring.
private struct DoneCheck: View {
    let tint: Color
    @State private var drawn = false

    var body: some View {
        ZStack {
            Circle().fill(tint.opacity(0.14))
            Circle()
                .trim(from: 0, to: drawn ? 1 : 0)
                .stroke(tint.gradient, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(4)
            CheckShape()
                .trim(from: 0, to: drawn ? 1 : 0)
                .stroke(tint, style: StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round))
                .padding(38)
        }
        .scaleEffect(drawn ? 1 : 0.7)
        .onAppear {
            withAnimation(.spring(response: 0.7, dampingFraction: 0.7).delay(0.15)) { drawn = true }
        }
        .sensoryFeedback(.success, trigger: drawn)
        .accessibilityHidden(true)
    }
}

private struct CheckShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.midY + r.height * 0.05))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.38, y: r.maxY - r.height * 0.1))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + r.height * 0.12))
        return p
    }
}

/// Feet and inches, or centimeters, on wheels.
struct HeightWheel: View {
    @Binding var inches: Double
    @AppStorage(Units.key) private var useKg = false

    var body: some View {
        if useKg {
            Picker("Height", selection: Binding(
                get: { min(230, max(120, Int((inches * Height.cmPerInch).rounded()))) },
                set: { inches = Double($0) / Height.cmPerInch })) {
                ForEach(120...230, id: \.self) { Text("\($0) cm").tag($0) }
            }
            .pickerStyle(.wheel)
        } else {
            let total = min(95, max(48, Int(inches.rounded())))
            HStack(spacing: 0) {
                Picker("Feet", selection: Binding(get: { total / 12 }, set: { inches = Double($0 * 12 + total % 12) })) {
                    ForEach(4...7, id: \.self) { Text("\($0) ft").tag($0) }
                }
                .pickerStyle(.wheel)
                Picker("Inches", selection: Binding(get: { total % 12 }, set: { inches = Double((total / 12) * 12 + $0) })) {
                    ForEach(0...11, id: \.self) { Text("\($0) in").tag($0) }
                }
                .pickerStyle(.wheel)
            }
        }
    }
}

// MARK: - Quick tour cards

struct TourCard {
    enum Art { case lift, rest, progress, food }
    let art: Art
    let title: String
    let text: String
    let tint: Color

    static let all: [TourCard] = [
        TourCard(art: .lift, title: "Log every set",
                 text: "Open the Workout tab, tap Start, then set the weight and reps and tick each set. Tap an exercise's picture for full-screen mode with its animation.",
                 tint: .orange),
        TourCard(art: .rest, title: "Rest timer",
                 text: "A timer starts after each set and tells you what's next, even on your lock screen and Apple Watch.",
                 tint: .blue),
        TourCard(art: .progress, title: "Watch yourself get stronger",
                 text: "Progress shows every lift's chart and your records. Weights go up on their own when you hit your reps.",
                 tint: .green),
        TourCard(art: .food, title: "Food, water and friends",
                 text: "Log meals with a photo, track water from the widget, and compare workouts with friends. Your profile picture opens Settings.",
                 tint: .pink),
    ]
}

private struct TourCardView: View {
    let card: TourCard
    let active: Bool

    var body: some View {
        VStack(spacing: 22) {
            Spacer(minLength: 0)
            art
                .frame(maxWidth: .infinity)
                .frame(height: 230)
                .background(
                    LinearGradient(colors: [card.tint.opacity(0.2), card.tint.opacity(0.05)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 32, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 32, style: .continuous).strokeBorder(card.tint.opacity(0.15), lineWidth: 1)
                }
            VStack(spacing: 8) {
                Text(card.title)
                    .font(.system(.title2, design: .rounded).weight(.bold))
                    .multilineTextAlignment(.center)
                Text(card.text)
                    .font(.body).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var art: some View {
        switch card.art {
        case .lift: LiftArt(tint: card.tint, active: active)
        case .rest: RestArt(tint: card.tint, active: active)
        case .progress: ProgressArt(tint: card.tint, active: active)
        case .food: FoodArt(tint: card.tint, active: active)
        }
    }
}

/// A bench press with a set row underneath that ticks itself.
private struct LiftArt: View {
    let tint: Color
    let active: Bool
    @State private var ticked = 0

    var body: some View {
        VStack(spacing: 10) {
            ExerciseFigure(move: ExerciseMoves.library("bench press"), interactive: false)
                .frame(width: 140, height: 120)
            VStack(spacing: 6) {
                ForEach(0..<2, id: \.self) { i in
                    HStack(spacing: 10) {
                        Text("Set \(i + 1)").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                        Spacer()
                        Text(Units.isKg ? "60 kg × 8" : "135 lb × 8").font(.subheadline.weight(.semibold)).monospacedDigit()
                        Image(systemName: ticked > i ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(ticked > i ? tint : Color.secondary.opacity(0.5))
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(Design.raised, in: Capsule())
                }
            }
            .frame(width: 220)
        }
        .task(id: active) {
            ticked = 0
            guard active else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 900_000_000)
                guard !Task.isCancelled else { break }
                withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { ticked = ticked >= 2 ? 0 : ticked + 1 }
            }
        }
    }
}

/// A rest ring counting down.
private struct RestArt: View {
    let tint: Color
    let active: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !active)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 12)
            let left = 1 - t / 12
            ZStack {
                Circle().stroke(tint.opacity(0.18), lineWidth: 14)
                Circle()
                    .trim(from: 0, to: left)
                    .stroke(tint.gradient, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 2) {
                    Text(Self.clock(left * 90))
                        .font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())
                    Text("Next: Incline press").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
            }
            .frame(width: 170, height: 170)
        }
    }

    static func clock(_ seconds: Double) -> String {
        let s = Int(seconds.rounded(.up))
        return "\(s / 60):" + String(format: "%02d", s % 60)
    }
}

/// Bars that grow, with a record badge.
private struct ProgressArt: View {
    let tint: Color
    let active: Bool
    @State private var grown = false
    private let heights: [CGFloat] = [0.35, 0.45, 0.42, 0.58, 0.66, 0.74, 0.92]

    var body: some View {
        VStack(spacing: 12) {
            Label("New record", systemImage: "trophy.fill")
                .font(.caption.weight(.bold))
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Color.yellow.opacity(0.2), in: Capsule())
                .foregroundStyle(.orange)
                .opacity(grown ? 1 : 0)
                .scaleEffect(grown ? 1 : 0.6)
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(heights.indices, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(i == heights.count - 1 ? AnyShapeStyle(tint.gradient) : AnyShapeStyle(tint.opacity(0.35)))
                        .frame(width: 18, height: grown ? 130 * heights[i] : 8)
                        .animation(.spring(response: 0.6, dampingFraction: 0.75).delay(Double(i) * 0.06), value: grown)
                }
            }
            .frame(height: 130, alignment: .bottom)
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.7).delay(0.5), value: grown)
        .onChange(of: active, initial: true) { _, on in grown = on }
    }
}

/// Food, water and friends icons bouncing in turn.
private struct FoodArt: View {
    let tint: Color
    let active: Bool
    @State private var beat = 0

    var body: some View {
        HStack(spacing: 18) {
            bubble("fork.knife", .orange, 0)
            bubble("drop.fill", .cyan, 1)
            bubble("person.2.fill", .purple, 2)
        }
        .task(id: active) {
            guard active else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 700_000_000)
                guard !Task.isCancelled else { break }
                beat += 1
            }
        }
    }

    private func bubble(_ symbol: String, _ color: Color, _ i: Int) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 30, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 78, height: 78)
            .background(color.gradient, in: Circle())
            .shadow(color: color.opacity(0.35), radius: 10, y: 5)
            .scaleEffect(beat % 3 == i ? 1.12 : 1)
            .offset(y: beat % 3 == i ? -8 : 0)
            .animation(.spring(response: 0.35, dampingFraction: 0.55), value: beat)
    }
}

// MARK: - Bring back a backup

/// Skip setup: bring everything back from a backup file or the auto-backup folder.
private struct RestorePage: View {
    let tint: Color
    let onNew: () -> Void
    let onDone: () -> Void

    private enum Mode { case file, folder }

    @Environment(\.modelContext) private var context
    @State private var mode: Mode = .file
    @State private var pending: BackupFile?
    @State private var restored: String?
    @State private var error: String?
    @State private var searching = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    VStack(spacing: 12) {
                        Image(systemName: restored == nil ? "arrow.counterclockwise.icloud.fill" : "checkmark.icloud.fill")
                            .font(.system(size: 30, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 68, height: 68)
                            .background((restored == nil ? tint : Color.green).gradient,
                                        in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .contentTransition(.symbolEffect(.replace))
                            .staggeredAppear(0)
                        Text(restored == nil ? "Welcome back" : "Everything's back")
                            .font(.system(.title, design: .rounded).weight(.bold))
                            .staggeredAppear(1)
                        Text(restored ?? "Used Gym Log before? Bring back your workouts, food, friends and settings from a backup.")
                            .font(.body).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .staggeredAppear(2)
                    }
                    .padding(.horizontal, 28)
                    .padding(.top, 18)

                    if restored == nil {
                        VStack(spacing: 10) {
                            if searching {
                                HStack(spacing: 10) {
                                    ProgressView()
                                    Text("Looking for your backup…").font(.subheadline).foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(16)
                                .background(Design.raised, in: RoundedRectangle(cornerRadius: Design.cardCorner, style: .continuous))
                                .transition(.opacity)
                            } else if let file = pending {
                                pendingCard(file)
                                    .transition(.scale(scale: 0.95).combined(with: .opacity))
                            } else {
                                option("doc.fill", "Import a backup file",
                                       "GymLog-Backup.json, or a spreadsheet (CSV) you exported.") { open(.file) }
                                option("icloud.and.arrow.down.fill", "Use your auto-backup file",
                                       "Pick GymLog-Backup.json in the folder you used before. It's restored, and Gym Log keeps backing up to it.") {
                                    useAutoBackupFile()
                                }
                            }
                            if let error {
                                Label(error, systemImage: "exclamationmark.triangle.fill")
                                    .font(.footnote).foregroundStyle(.orange)
                                    .padding(.top, 4)
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 26)
                        .staggeredAppear(3)
                        .animation(Design.spring, value: pending == nil)
                    }
                }
                .padding(.bottom, 16)
            }
            .scrollIndicators(.hidden)
            VStack(spacing: 10) {
                if restored != nil {
                    Button(action: onDone) { Text("Open Gym Log") }
                        .buttonStyle(PrimaryButtonStyle(tint: tint))
                } else {
                    Button(action: onNew) { Text("Set up as new instead") }
                        .buttonStyle(SecondaryButtonStyle())
                    Button("Skip for now", action: onDone)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(height: 36)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
        }
    }

    private func option(_ symbol: String, _ title: String, _ detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                IconBadge(systemName: symbol, tint: tint, size: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline).foregroundStyle(.primary)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(.tertiary)
            }
            .padding(14)
            .background(Design.raised, in: RoundedRectangle(cornerRadius: Design.cardCorner, style: .continuous))
        }
        .buttonStyle(PressableStyle(scale: 0.98))
    }

    private func pendingCard(_ file: BackupFile) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Backup found", systemImage: "externaldrive.fill.badge.checkmark", tint: .green)
            Text("From \(file.exportedAt.formatted(date: .abbreviated, time: .shortened))")
                .font(.subheadline.weight(.semibold))
            Text(file.summary.prefix(1).uppercased() + file.summary.dropFirst())
                .font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button { withAnimation(Design.spring) { pending = nil } } label: { Text("Cancel") }
                    .buttonStyle(SecondaryButtonStyle(height: 44))
                Button { restore(file) } label: { Text("Restore") }
                    .buttonStyle(PrimaryButtonStyle(tint: .green, height: 44))
            }
        }
        .padding(16)
        .background(Design.raised, in: RoundedRectangle(cornerRadius: Design.cardCorner, style: .continuous))
    }

    private func open(_ m: Mode) {
        error = nil
        mode = m
        switch m {
        case .file:
            DocumentPicker.shared.pickBackupFile { url in
                guard let url else { return }
                readFile(.success(url))
            }
        case .folder:
            DocumentPicker.shared.pickFolder { url in
                guard let url else { return }
                readFolder(.success(url))
            }
        }
    }

    private func readFile(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let e):
            error = "Couldn't open that file: \(e.localizedDescription)"
        case .success(let url):
            withAnimation(Design.spring) { searching = true }
            Task {
                defer { withAnimation(Design.spring) { searching = false } }
                do {
                    let data = try await Backup.loadPicked(url)
                    let file: BackupFile
                    if url.pathExtension.lowercased() == "json" || data.first == UInt8(ascii: "{") {
                        file = try Backup.read(data)
                    } else {
                        file = try Backup.readCSV(String(decoding: data, as: UTF8.self), context: context)
                    }
                    withAnimation(Design.spring) { pending = file }
                } catch {
                    self.error = error.localizedDescription
                }
            }
        }
    }

    private func readFolder(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let e):
            error = "Couldn't use that folder: \(e.localizedDescription)"
        case .success(let url):
            let folder = url.lastPathComponent
            withAnimation(Design.spring) { searching = true }
            Task {
                let found = await AutoBackup.readBackup(inFolder: url)
                withAnimation(Design.spring) { searching = false }
                try? AutoBackup.setFolder(url)
                switch found {
                case .found(let data, let name):
                    if let file = try? Backup.read(data) {
                        withAnimation(Design.spring) { pending = file }
                    } else {
                        error = "\(name) in \"\(folder)\" isn't a backup Gym Log can read. Try Import a backup file instead."
                    }
                case .missing(let seen):
                    error = "No Gym Log backup in \"\(folder)\"\(seen.isEmpty ? " (it looks empty)" : "; it has \(seen.prefix(3).joined(separator: ", "))\(seen.count > 3 ? "…" : "")"). Pick the folder with GymLog-Backup.json in it, or use Import a backup file."
                case .failed(let why):
                    error = why
                }
            }
        }
    }

    /// Restore from the auto-backup file and keep backing up to it (the file itself, not a copy).
    private func useAutoBackupFile() {
        error = nil
        DocumentPicker.shared.pickBackupFileInPlace { url in
            guard let url else { return }
            try? AutoBackup.setFile(url)
            readFile(.success(url))
        }
    }

    private func restore(_ file: BackupFile) {
        do {
            let message = try Backup.bringBack(file, into: context)
            withAnimation(Design.spring) {
                pending = nil
                restored = message
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch {
            self.error = "Restore failed: \(error.localizedDescription)"
        }
    }
}
