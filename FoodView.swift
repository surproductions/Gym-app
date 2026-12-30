import Charts
import SwiftUI
import SwiftData
import PhotosUI
import UIKit
import VisionKit

/// Food tab: today's calories and protein against your targets, with meals logged by photo.
struct FoodView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Person.createdAt) private var people: [Person]
    @Query(sort: \FoodEntry.date, order: .reverse) private var foods: [FoodEntry]
    @Query(sort: \BodyWeight.date) private var bodyWeights: [BodyWeight]
    @Query(sort: \WaterEntry.date) private var allWater: [WaterEntry]
    @Query private var sessions: [Session]
    @AppStorage("activePersonID") private var activePersonID = ""
    @State private var showLog = false
    @State private var showSettings = false
    @State private var showScanner = false
    @State private var health = HealthStore.shared
    @AppStorage(HealthSettings.onKey) private var healthOn = false
    @AppStorage(HealthSettings.eatBackKey) private var eatBack = false
    @AppStorage("savedMealsNonce") private var savedMealsNonce = 0
    @AppStorage(SectionPrefs.key) private var sectionPrefs = ""

    private func on(_ s: AppSection) -> Bool { SectionPrefs.isOn(s, in: sectionPrefs) }

    private var person: Person? {
        people.first { $0.id.uuidString == activePersonID } ?? people.first
    }

    private var mine: [FoodEntry] {
        guard let p = person else { return [] }
        return foods.of(p)
    }

    /// Today's entries, newest first. Foods are sorted newest first, so this stops at the first one from before
    /// today instead of reading the whole history (the Food tab asks for this several times per redraw).
    private var today: [FoodEntry] {
        guard let p = person else { return [] }
        let cal = Calendar.current
        let start = cal.startOfDay(for: .now)
        let end = cal.day(1, from: start)
        var out: [FoodEntry] = []
        for e in foods {
            if e.date < start { break }
            if e.date < end && e.personID == p.id { out.append(e) }
        }
        return out
    }

    private var latestBodyWeight: Double? {
        guard let p = person else { return nil }
        return bodyWeights.last { $0.personID == p.id }?.weight
    }

    private var isGaining: Bool {
        guard let goal = person?.goalWeight else { return false }
        return goal > (latestBodyWeight ?? goal) + 1
    }

    var calorieTarget: Double {
        let base = person?.calorieTarget ?? FoodTargets.suggestedCalories(person: person, bodyWeight: latestBodyWeight, goal: person?.goalWeight)
        return base + (healthOn && eatBack ? health.activeKcalToday.rounded() : 0)
    }
    var proteinTarget: Double { person?.proteinTarget ?? FoodTargets.suggestedProtein(person: person, goal: person?.goalWeight, bodyWeight: latestBodyWeight) }

    var body: some View {
        let _ = DayClock.shared.day   // redraws on a new day
        NavigationStack {
            List {
                if people.count > 1 {
                    Section { PersonPicker() }
                }

                if let p = person {
                    let myWater = allWater.of(p)
                    let mySessions = sessions.of(p)
                    if on(.foodGoals) {
                        Section {
                            GoalsCard(person: p, water: myWater, foods: mine, sessions: mySessions, bodyWeight: latestBodyWeight,
                                      calorieTarget: calorieTarget, proteinTarget: proteinTarget)
                        }
                    }
                    if on(.foodWater) {
                        Section { WaterCard(person: p, water: myWater, bodyWeight: latestBodyWeight) }
                    }
                }

                if on(.foodCalories) {
                    Section { todayCard }
                }

                if let p = person, on(.foodBalance) {
                    Section { CalorieBalanceLoader(person: p, plain: true).id(p.id) }
                }

                if on(.foodActivity) {
                    ActivitySection(bodyWeight: latestBodyWeight)
                }

                if let p = person, isGaining {
                    let kcalLeft = calorieTarget - today.reduce(0) { $0 + $1.calories }
                    let proteinLeft = proteinTarget - today.reduce(0) { $0 + $1.protein }
                    if kcalLeft > 150 {
                        BulkHelperSection(person: p, kcalLeft: kcalLeft, proteinLeft: proteinLeft)
                    }
                }

                Section {
                    // The title stays exactly centered (the camera icon is balanced on the other side).
                    Button {
                        showLog = true
                    } label: {
                        CenteredLabel("Log a meal", systemImage: "camera.fill")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                if let p = person, on(.foodQuickAdd) {
                    QuickAddSection(person: p).id(p.id)
                }

                Section("Today") {
                    if today.isEmpty {
                        HStack(spacing: 14) {
                            IconBadge(systemName: "fork.knife", tint: .orange, size: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Nothing logged yet").font(.subheadline.weight(.semibold))
                                Text("Snap a photo or two of your next meal to get an estimate.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                    ForEach(today) { e in
                        MealRow(entry: e)
                            .swipeActions(edge: .leading) {
                                Button {
                                    SavedMealStore.add(from: e)
                                    savedMealsNonce += 1
                                } label: {
                                    Label("Save", systemImage: "star")
                                }
                                .tint(.yellow)
                            }
                    }
                    .onDelete { idx in idx.map { today[$0] }.forEach { context.delete($0) } }
                }

                if !pastDays.isEmpty, on(.foodWeekChart) {
                    Section("Last 7 days") { weekChart }
                }
            }
            .cleanSections()
            .navigationTitle("Food & Water")
            .themedBackground()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Food settings")
                }
                ToolbarItem(placement: .topBarTrailing) { ProfileButton() }
            }
            .sheet(isPresented: $showLog) {
                if let p = person { MealLogSheet(person: p) }
            }
            .sheet(isPresented: $showSettings) {
                if let p = person {
                    FoodSettingsSheet(person: p, suggestedWaterOz: Goals.waterGoal(person: nil, bodyWeight: latestBodyWeight),
                                      suggestedCalories: FoodTargets.suggestedCalories(person: p, bodyWeight: latestBodyWeight, goal: p.goalWeight),
                                      suggestedProtein: FoodTargets.suggestedProtein(person: p, goal: p.goalWeight, bodyWeight: latestBodyWeight))
                }
            }
        }
    }

    /// Today at a glance: a calorie ring with what's left, and protein, carbs and fat beside it.
    private var todayCard: some View {
        let kcal = today.reduce(0) { $0 + $1.calories }
        let protein = today.reduce(0) { $0 + $1.protein }
        let carbs = today.reduce(0) { $0 + $1.carbs }
        let fat = today.reduce(0) { $0 + $1.fat }
        let left = calorieTarget - kcal
        let burned = healthOn ? health.activeKcalToday.rounded() : nil
        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 18) {
                ZStack {
                    ScoreRing(progress: kcal / max(1, calorieTarget), tint: left >= 0 ? .orange : .red, lineWidth: 13)
                    VStack(spacing: 0) {
                        Text("\(Int(abs(left)).formatted())")
                            .font(.system(size: 30, weight: .bold, design: .rounded).monospacedDigit())
                            .contentTransition(.numericText(value: left))
                            .animation(.snappy, value: left)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        Text(left >= 0 ? "KCAL LEFT" : "KCAL OVER")
                            .font(.caption2.weight(.heavy))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 16)
                }
                .frame(width: 132, height: 132)
                .staggeredAppear(0)

                VStack(alignment: .leading, spacing: 10) {
                    calorieStat("Eaten", kcal, systemImage: "fork.knife", color: .orange)
                    if let burned { calorieStat("Burned", burned, systemImage: "flame.fill", color: .pink) }
                    calorieStat("Goal", calorieTarget, systemImage: "target", color: .secondary)
                }
                .staggeredAppear(1)
            }
            HStack(spacing: 12) {
                macroLine("Protein", "\(Int(protein))/\(Int(proteinTarget)) g",
                          progress: protein / max(1, proteinTarget), color: .red, index: 2)
                // Carbs and fat: the bar shows their share of today's calories.
                macroLine("Carbs", "\(Int(carbs)) g", progress: kcal > 0 ? carbs * 4 / kcal : 0, color: .blue, index: 3)
                macroLine("Fat", "\(Int(fat)) g", progress: kcal > 0 ? fat * 9 / kcal : 0, color: .yellow, index: 4)
            }
            // When burned calories are added, say so, so the goal never looks different from the one you set.
            if healthOn && eatBack && health.activeKcalToday.rounded() > 0 {
                let base = calorieTarget - health.activeKcalToday.rounded()
                Label {
                    Text("Goal \(Int(base)) + \(Int(health.activeKcalToday.rounded())) burned today")
                        + Text(" · turn off in Activity below").foregroundColor(.secondary)
                } icon: {
                    Image(systemName: "flame.fill").foregroundStyle(.orange)
                }
                .font(.caption)
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    private func calorieStat(_ label: String, _ value: Double, systemImage: String, color: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage).font(.caption.weight(.bold)).foregroundStyle(color).frame(width: 16)
            Text(label).font(.subheadline).foregroundStyle(.secondary)
            Spacer(minLength: 6)
            Text("\(Int(value).formatted())")
                .font(.headline.monospacedDigit())
                .contentTransition(.numericText(value: value))
                .animation(.snappy, value: value)
        }
    }

    private func macroLine(_ label: String, _ value: String, progress: Double, color: Color, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Circle().fill(color).frame(width: 7, height: 7)
                Text(label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            Text(value)
                .font(.subheadline.weight(.bold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            ProgressCapsule(value: progress, tint: color, height: 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .staggeredAppear(index)
    }

    /// Calories for the last 7 days against the target line.
    private var weekChart: some View {
        let days = pastDays
        let losing = Goals.isLosing(goal: person?.goalWeight, bodyWeight: latestBodyWeight)
        let onTarget = days.filter { Goals.caloriesMet($0.kcal, target: calorieTarget, losing: losing) }.count
        let count = Double(max(1, days.count))
        let avgKcal = Int(days.reduce(0.0) { $0 + $1.kcal } / count)
        let avgProtein = Int(days.reduce(0.0) { $0 + $1.protein } / count)
        return VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Calories", systemImage: "chart.bar.fill", tint: .green,
                       trailing: "\(onTarget) of \(days.count) days on target")
            Chart {
                ForEach(days, id: \.day) { d in
                    BarMark(x: .value("Day", d.day, unit: .day), y: .value("kcal", d.kcal), width: .ratio(0.55))
                        .foregroundStyle(Goals.caloriesMet(d.kcal, target: calorieTarget, losing: losing) ? Color.green : Color.orange)
                        .cornerRadius(6)
                }
                RuleMark(y: .value("Target", calorieTarget))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .foregroundStyle(Color.secondary)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisValueLabel(format: .dateTime.weekday(.narrow))
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                    AxisGridLine().foregroundStyle(Color.secondary.opacity(0.2))
                    AxisValueLabel()
                }
            }
            .frame(height: 150)
            Text("Average \(avgKcal) kcal · \(avgProtein) g protein a day")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 8)
    }

    private var pastDays: [(day: Date, kcal: Double, protein: Double)] {
        let cal = Calendar.current
        let start = cal.day(-7, from: .now)
        let older = mine.filter { !cal.isDateInToday($0.date) && $0.date >= start }
        let grouped = Dictionary(grouping: older) { cal.startOfDay(for: $0.date) }
        return grouped.map { (day: $0.key, kcal: $0.value.reduce(0) { $0 + $1.calories },
                              protein: $0.value.reduce(0) { $0 + $1.protein }) }
            .sorted { $0.day > $1.day }
    }
}

enum FoodTargets {
    /// Rough surplus for slow lean gain: about 17 kcal per lb of body weight (≈ 2,300 at 137 lb), at least 2,500.
    /// Gaining: about 17 kcal per lb (at least 2,500). Losing: about 12 kcal per lb (at least 1,600). Maintaining: 15.
    /// When setup gave height and age, the calculated target (TargetMath) is used instead.
    static func suggestedCalories(person: Person? = nil, bodyWeight: Double?, goal: Double?) -> Double {
        if let c = person?.calculatedCalories(bodyWeight: bodyWeight) { return c }
        let bw = bodyWeight ?? 140
        let perLb: Double
        if let goal, goal < bw - 1 { perLb = 12 } else if let goal, goal > bw + 1 { perLb = 17 } else { perLb = 15 }
        let raw = (bw * perLb / 50).rounded() * 50
        return perLb == 17 ? max(2500, raw) : max(1600, raw)
    }

    static func suggestedProtein(person: Person? = nil, goal: Double?, bodyWeight: Double?) -> Double {
        if let person, person.height != nil, let bw = bodyWeight { return TargetMath.protein(weightLb: bw, goalLb: goal) }
        return ((goal ?? bodyWeight ?? 150) * 0.8 / 5).rounded() * 5
    }
}

struct MealRow: View {
    let entry: FoodEntry

    var body: some View {
        HStack(spacing: 12) {
            if let data = entry.photo, let img = UIImage(data: data) {
                Image(uiImage: img).resizable().scaledToFill()
                    .frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                Image(systemName: "fork.knife").frame(width: 48, height: 48)
                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text("\(entry.date.formatted(date: .omitted, time: .shortened)) · P \(Int(entry.protein)) g · C \(Int(entry.carbs)) g · F \(Int(entry.fat)) g")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(Int(entry.calories))").font(.headline.monospacedDigit())
            + Text(" kcal").font(.caption).foregroundColor(.secondary)
        }
    }
}

// MARK: - Logging a meal

/// A photo of the meal being logged.
struct MealPhoto: Identifiable {
    /// More would only make the estimate slower.
    static let most = 6
    let id = UUID()
    let image: UIImage
}

struct MealLogSheet: View {
    let person: Person
    @State var photos: [MealPhoto] = []
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var picked: [PhotosPickerItem] = []
    @State private var addingPhotos = false
    @State private var showCamera = false
    @State private var showBarcode = false
    @State private var lookingUp = false
    @State private var details = ""
    @State private var estimating = false
    @State private var error: String?
    @State private var mealName = ""
    @State private var items: [FoodItem] = []
    @State private var notes = ""
    // manual entry
    @State private var manual = false
    @State private var mKcal = ""
    @State private var mProtein = ""
    @State private var mCarbs = ""
    @State private var mFat = ""

    private var hasKey: Bool { Keychain.claudeKey != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if !photos.isEmpty { MealPhotoStrip(photos: $photos) }
                    HStack {
                        if UIImagePickerController.isSourceTypeAvailable(.camera) {
                            Button {
                                showCamera = true
                            } label: {
                                Label("Take photo", systemImage: "camera")
                            }
                            .buttonStyle(ChipButtonStyle())
                        }
                        PhotosPicker(selection: $picked, maxSelectionCount: max(1, MealPhoto.most - photos.count),
                                     selectionBehavior: .ordered, matching: .images) {
                            Label(addingPhotos ? "Adding…" : "Add photos", systemImage: "photo.on.rectangle")
                        }
                        .buttonStyle(ChipButtonStyle())
                    }
                    .disabled(addingPhotos || photos.count >= MealPhoto.most)
                    if BarcodeScanner.isAvailable {
                        Button {
                            showBarcode = true
                        } label: {
                            HStack {
                                if lookingUp { ProgressView().padding(.trailing, 4) }
                                Label(lookingUp ? "Looking it up…" : "Scan a barcode", systemImage: "barcode.viewfinder")
                            }
                        }
                        .buttonStyle(ChipButtonStyle())
                        .disabled(lookingUp)
                    }
                } footer: {
                    Text("Scan packaged food for exact label numbers, or add up to \(MealPhoto.most) photos so Claude can judge portion sizes: each dish, or the same one from another side.")
                }

                Section("What's in it?") {
                    TextField("e.g. chicken thigh, 2 cups white rice, broccoli, teriyaki sauce", text: $details, axis: .vertical)
                        .lineLimit(2...5)
                }

                if !manual {
                    Section {
                        Button {
                            Task { await estimate() }
                        } label: {
                            HStack {
                                if estimating { ProgressView().padding(.trailing, 6) }
                                Text(estimating ? "Estimating…" : (items.allSatisfy(\.isScanned) ? "Estimate with Claude" : "Estimate again"))
                                    .bold()
                            }
                            .frame(maxWidth: .infinity)
                            // The line under it goes all the way across instead of starting at the centered text.
                            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                        }
                        .disabled(estimating || addingPhotos || (photos.isEmpty && details.trimmingCharacters(in: .whitespaces).isEmpty))
                        if !hasKey {
                            Text("Add your Claude API key in Profile → Settings to use photo estimates.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if let error {
                            Text(error).font(.caption).foregroundStyle(.red)
                        }
                    }
                } else if let error {
                    // A photo or barcode can fail here too.
                    Section { Text(error).font(.caption).foregroundStyle(.red) }
                }

                if !items.isEmpty && !manual { resultSections }

                Section {
                    Toggle(isOn: $manual) { MenuLabel("Enter numbers myself", icon: "square.and.pencil", tint: .blue) }
                    if manual {
                        TextField("Meal name", text: $mealName)
                        numberField("Calories", $mKcal)
                        numberField("Protein (g)", $mProtein)
                        numberField("Carbs (g)", $mCarbs)
                        numberField("Fat (g)", $mFat)
                    }
                }
            }
            .menuPage("Log a meal")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).bold().disabled(!canSave)
                }
            }
            .fullScreenCover(isPresented: $showBarcode) {
                BarcodeScanner(isPresented: $showBarcode) { code in
                    Task { await lookUp(code) }
                }
                .ignoresSafeArea()
            }
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker(isPresented: $showCamera) { add($0) }.ignoresSafeArea()
            }
            .onChange(of: picked) { _, items in
                guard !items.isEmpty else { return }
                // Empty again, so the next pick adds to these instead of starting over.
                picked = []
                Task { await load(items) }
            }
        }
    }

    @ViewBuilder
    private var resultSections: some View {
        Section {
            TextField("Meal name", text: $mealName)
            ForEach($items) { $item in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(item.name).font(.subheadline.weight(.semibold))
                        Spacer()
                        Text("\(Int(item.calories)) kcal").font(.subheadline.monospacedDigit())
                    }
                    HStack {
                        Stepper(value: $item.grams, in: 5...2000, step: item.grams >= 100 ? 25 : 5) {
                            Text("\(Int(item.grams)) g").font(.caption.monospacedDigit())
                        }
                    }
                    Text("P \(fmt(item.protein)) g · C \(fmt(item.carbs)) g · F \(fmt(item.fat)) g · \(item.source)")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .onDelete { items.remove(atOffsets: $0) }
        } header: {
            Text("Estimate")
        } footer: {
            Text((notes.isEmpty ? "" : notes + " ") + "Adjust the grams if a portion looks off. Estimates can be 20–30% off.")
        }

        Section {
            totalsRow
        }
    }

    private var totalsRow: some View {
        let kcal = items.reduce(0) { $0 + $1.calories }
        let p = items.reduce(0) { $0 + $1.protein }
        let c = items.reduce(0) { $0 + $1.carbs }
        let f = items.reduce(0) { $0 + $1.fat }
        return HStack {
            Text("Total").bold()
            Spacer()
            Text("\(Int(kcal)) kcal · P \(Int(p)) · C \(Int(c)) · F \(Int(f))")
                .font(.subheadline.bold().monospacedDigit())
        }
    }

    private func numberField(_ label: String, _ value: Binding<String>) -> some View {
        HStack {
            Text(label)
            Spacer()
            TextField("0", text: value).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 100)
        }
    }

    private func fmt(_ v: Double) -> String { v >= 10 ? "\(Int(v.rounded()))" : String(format: "%.1f", v) }

    private func lookUp(_ code: String) async {
        lookingUp = true
        error = nil
        defer { lookingUp = false }
        do {
            let item = try await NutritionService.lookupBarcode(code)
            manual = false
            items.append(item)
            if mealName.isEmpty { mealName = item.name }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func add(_ image: UIImage) {
        guard photos.count < MealPhoto.most else { return }
        let small = NutritionService.resized(image, maxSide: NutritionService.photoSide)
        withAnimation(Design.spring) { photos.append(MealPhoto(image: small)) }
    }

    /// Adds the photos picked, in the order they were picked. One that can't be read doesn't stop the others.
    private func load(_ items: [PhotosPickerItem]) async {
        addingPhotos = true
        error = nil
        defer { addingPhotos = false }
        var missed = 0
        for item in items {
            let data = try? await item.loadTransferable(type: Data.self)
            // Made smaller right away and off the main thread: six full-size photos would take a lot of memory.
            let image = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                guard let data, let full = UIImage(data: data) else { return nil }
                return NutritionService.resized(full, maxSide: NutritionService.photoSide)
            }.value
            if let image { add(image) } else { missed += 1 }
        }
        if missed > 0 { error = missed == 1 ? "One photo couldn't be opened." : "\(missed) photos couldn't be opened." }
    }

    private var canSave: Bool {
        manual ? typed(mKcal) != nil : !items.isEmpty
    }

    private func typed(_ text: String) -> Double? { Typed.number(text).map { max(0, $0) } }

    private func estimate() async {
        estimating = true
        error = nil
        defer { estimating = false }
        do {
            // What was scanned has exact numbers, so it stays, and Claude only looks at the rest.
            let scanned = items.filter(\.isScanned)
            let e = try await NutritionService.estimate(images: photos.map(\.image), description: details,
                                                        scanned: scanned.map(\.name))
            // Taken again: another barcode can have been scanned, or one removed, in the meantime.
            items = items.filter(\.isScanned) + e.items
            notes = e.notes
            if mealName.isEmpty || scanned.contains(where: { $0.name == mealName }) { mealName = e.name }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func save() {
        // The first photo stands for the meal in the list.
        let thumb = photos.first.flatMap { NutritionService.resized($0.image, maxSide: 400).jpegData(compressionQuality: 0.6) }
        let entry: FoodEntry
        if manual {
            entry = FoodEntry(personID: person.id, name: mealName.isEmpty ? "Meal" : mealName,
                              calories: typed(mKcal) ?? 0, protein: typed(mProtein) ?? 0,
                              carbs: typed(mCarbs) ?? 0, fat: typed(mFat) ?? 0, photo: thumb)
        } else {
            let json = (try? JSONEncoder().encode(items)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
            entry = FoodEntry(personID: person.id, name: mealName.isEmpty ? "Meal" : mealName,
                              calories: items.reduce(0) { $0 + $1.calories },
                              protein: items.reduce(0) { $0 + $1.protein },
                              carbs: items.reduce(0) { $0 + $1.carbs },
                              fat: items.reduce(0) { $0 + $1.fat },
                              itemsJSON: json, photo: thumb)
        }
        context.insert(entry)
        dismiss()
    }
}

/// The meal's photos side by side, each with a button to take it out again. A single one is shown larger.
struct MealPhotoStrip: View {
    @Binding var photos: [MealPhoto]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if photos.count == 1, let only = photos.first {
                photo(only, 1)
                    .frame(maxWidth: .infinity)
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(Array(photos.enumerated()), id: \.element.id) { index, p in photo(p, index + 1) }
                    }
                }
                .scrollIndicators(.hidden)
                Text("\(photos.count) of \(MealPhoto.most) photos").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func photo(_ p: MealPhoto, _ number: Int) -> some View {
        let single = photos.count == 1
        return Group {
            if single {
                Image(uiImage: p.image).resizable().scaledToFit().frame(maxHeight: 220)
            } else {
                Image(uiImage: p.image).resizable().scaledToFill().frame(width: 120, height: 120)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityLabel(single ? "Photo of the meal" : "Photo \(number) of the meal")
        .overlay(alignment: .topTrailing) {
            Button {
                withAnimation(Design.spring) { photos.removeAll { $0.id == p.id } }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title2)
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .black.opacity(0.55))
                    .padding(6)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(single ? "Remove photo" : "Remove photo \(number)")
        }
    }
}

/// Wraps the system camera.
struct CameraPicker: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
    let onPhoto: (UIImage) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.onPhoto(image) }
            parent.isPresented = false
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.isPresented = false }
    }
}

// MARK: - Food settings

struct FoodSettingsSheet: View {
    @Bindable var person: Person
    let suggestedWaterOz: Double
    let suggestedCalories: Double
    let suggestedProtein: Double

    @Environment(\.dismiss) private var dismiss
    @AppStorage(NutritionSettings.usdaOnKey) private var useUSDA = true
    @AppStorage(NutritionSettings.usdaKeyKey) private var usdaKey = ""
    @State private var hasKey = false
    @State private var calories = ""
    @State private var protein = ""
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    numberRow("Calories", $calories, "kcal", placeholder: suggestedCalories, icon: "flame.fill", tint: .orange)
                    numberRow("Protein", $protein, "g", placeholder: suggestedProtein, icon: "fork.knife", tint: .pink)
                } header: {
                    Text(person.whose("daily targets"))
                } footer: {
                    Text("Leave blank to use the suggested target, from your weight, goal and training days. If the scale isn’t moving the right way after 2 weeks, adjust by about 250 kcal.")
                }

                WaterSettingsSection(person: person, suggestedOz: suggestedWaterOz)

                Section {
                    NavigationLink {
                        SettingsPage("Claude AI") { ClaudeKeySection() }
                            .onDisappear { hasKey = Keychain.claudeKey != nil }
                    } label: {
                        HStack {
                            MenuLabel("Claude AI", "Estimates meals from photos", icon: "sparkles", tint: Design.claude)
                            Spacer(minLength: 8)
                            Text(hasKey ? "Key saved" : "Not set").foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Toggle(isOn: $useUSDA) {
                        MenuLabel("Check numbers against USDA", "The official US food database", icon: "checkmark.seal.fill", tint: .green)
                    }
                    if useUSDA {
                        HStack(spacing: 12) {
                            IconBadge(systemName: "key.fill", tint: .gray, size: 30)
                            TextField("USDA API key (optional)", text: $usdaKey)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                    }
                } header: {
                    Text("Meal estimates")
                } footer: {
                    Text("USDA works without a key, for about 30 lookups an hour. A free key from api.data.gov removes the limit.")
                }

                HealthSettingsSection()
            }
            .menuPage("Food settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .onAppear {
                hasKey = Keychain.claudeKey != nil
                // Once: coming back from the Claude page mustn't undo what was typed.
                guard !loaded else { return }
                calories = person.calorieTarget.map { "\(Int($0))" } ?? ""
                protein = person.proteinTarget.map { "\(Int($0))" } ?? ""
                loaded = true
            }
        }
        // However it's closed, like everything else on this page.
        .onDisappear {
            guard loaded else { return }
            // Blank or 0 goes back to the suggested target.
            let kcal = Typed.number(calories).flatMap { $0 > 0 ? $0 : nil }, grams = Typed.number(protein).flatMap { $0 > 0 ? $0 : nil }
            if kcal != person.calorieTarget { person.calorieTarget = kcal }
            if grams != person.proteinTarget { person.proteinTarget = grams }
        }
    }

    private func numberRow(_ label: String, _ value: Binding<String>, _ unit: String, placeholder: Double, icon: String,
                           tint: Color) -> some View {
        HStack {
            MenuLabel(label, icon: icon, tint: tint)
            Spacer(minLength: 8)
            TextField("\(Int(placeholder))", text: value)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 90)
                .accessibilityLabel(label)
            Text(unit).foregroundStyle(.secondary)
        }
    }
}

/// Live barcode scanner (VisionKit). Calls back once with the first code it reads.
struct BarcodeScanner: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
    let onCode: (String) -> Void

    @MainActor static var isAvailable: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

    func makeUIViewController(context: Context) -> UINavigationController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce, .code128])],
            qualityLevel: .balanced, isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        scanner.navigationItem.title = "Scan a barcode"
        scanner.navigationItem.leftBarButtonItem = UIBarButtonItem(
            systemItem: .cancel, primaryAction: UIAction { _ in context.coordinator.close() })
        let nav = UINavigationController(rootViewController: scanner)
        try? scanner.startScanning()
        return nav
    }

    func updateUIViewController(_ uiViewController: UINavigationController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let parent: BarcodeScanner
        private var done = false
        init(_ parent: BarcodeScanner) { self.parent = parent }

        func close() { parent.isPresented = false }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem],
                         allItems: [RecognizedItem]) {
            guard !done else { return }
            for item in addedItems {
                if case .barcode(let code) = item, let value = code.payloadStringValue {
                    done = true
                    dataScanner.stopScanning()
                    parent.onCode(value)
                    parent.isPresented = false
                    return
                }
            }
        }
    }
}
