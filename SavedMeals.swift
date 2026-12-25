import SwiftData
import SwiftUI
import UIKit

/// A meal you eat often, logged again with one tap.
struct SavedMeal: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var kcal: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    var favorite = false
    var uses = 0
    var lastUsed: Date?
}

enum SavedMealStore {
    private static func key(_ p: UUID) -> String { "savedMeals-\(p.uuidString)" }

    static func load(_ p: UUID) -> [SavedMeal] {
        guard let d = UserDefaults.standard.data(forKey: key(p)),
              let v = try? JSONDecoder().decode([SavedMeal].self, from: d) else { return [] }
        return v
    }

    static func save(_ meals: [SavedMeal], for p: UUID) {
        if let d = try? JSONEncoder().encode(meals) { UserDefaults.standard.set(d, forKey: key(p)) }
    }

    /// Adds (or updates, by name) a meal from something already logged.
    static func add(from e: FoodEntry, favorite: Bool = false) {
        var meals = load(e.personID)
        if let i = meals.firstIndex(where: { $0.name.caseInsensitiveCompare(e.name) == .orderedSame }) {
            meals[i].kcal = e.calories
            meals[i].protein = e.protein
            meals[i].carbs = e.carbs
            meals[i].fat = e.fat
            if favorite { meals[i].favorite = true }
        } else {
            meals.append(SavedMeal(name: e.name, kcal: e.calories, protein: e.protein, carbs: e.carbs, fat: e.fat, favorite: favorite))
        }
        save(meals, for: e.personID)
    }

    /// From a backup: adds the meals that aren't here yet, by name either. Returns how many.
    static func merge(_ incoming: [SavedMeal], for p: UUID) -> Int {
        let here = load(p)
        let names = Set(here.map { $0.name.lowercased() })
        var ids = Set(here.map(\.id))
        let new = incoming.filter { !names.contains($0.name.lowercased()) && ids.insert($0.id).inserted }
        guard !new.isEmpty else { return 0 }
        save(here + new, for: p)
        // The Food tab, if it's open.
        UserDefaults.standard.set(UserDefaults.standard.integer(forKey: nonceKey) + 1, forKey: nonceKey)
        return new.count
    }

    static let nonceKey = "savedMealsNonce"

    /// Someone was deleted.
    static func forget(_ p: UUID) { UserDefaults.standard.removeObject(forKey: key(p)) }

    /// Favorites first, then the ones you log most.
    static func quick(_ meals: [SavedMeal]) -> [SavedMeal] {
        meals.sorted {
            if $0.favorite != $1.favorite { return $0.favorite }
            if $0.uses != $1.uses { return $0.uses > $1.uses }
            return ($0.lastUsed ?? .distantPast) > ($1.lastUsed ?? .distantPast)
        }
    }
}

/// One-tap chips under "Log a meal".
struct QuickAddSection: View {
    let person: Person
    @Environment(\.modelContext) private var context
    @State private var meals: [SavedMeal] = []
    @State private var logged: String?
    @AppStorage("savedMealsNonce") private var nonce = 0

    var body: some View {
        Section {
            if meals.isEmpty {
                Text("Swipe right on a meal you've logged and tap Save to add it here for one-tap logging.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(SavedMealStore.quick(meals).prefix(10)) { m in
                            Button {
                                log(m)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 4) {
                                        if m.favorite { Image(systemName: "star.fill").font(.caption2).foregroundStyle(.yellow) }
                                        Text(m.name).font(.caption.bold()).lineLimit(1)
                                    }
                                    Text("\(Int(m.kcal)) kcal · \(Int(m.protein)) g").font(.caption2).foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .frame(maxWidth: 170, alignment: .leading)
                                .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }
                if let logged {
                    Label("Logged \(logged)", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green)
                }
            }
            NavigationLink {
                SavedMealsView(person: person)
            } label: {
                Label("Saved meals", systemImage: "star.square.on.square")
            }
        } header: {
            Text("Quick add")
        }
        .onAppear { meals = SavedMealStore.load(person.id) }
        .onChange(of: nonce) { _, _ in meals = SavedMealStore.load(person.id) }
    }

    private func log(_ m: SavedMeal) {
        context.insert(FoodEntry(personID: person.id, name: m.name, calories: m.kcal, protein: m.protein, carbs: m.carbs, fat: m.fat))
        if let i = meals.firstIndex(where: { $0.id == m.id }) {
            meals[i].uses += 1
            meals[i].lastUsed = .now
            SavedMealStore.save(meals, for: person.id)
        }
        logged = m.name
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}

struct SavedMealsView: View {
    let person: Person
    @Environment(\.modelContext) private var context
    @State private var meals: [SavedMeal] = []
    @State private var search = ""
    @State private var editing: SavedMeal?
    @State private var logged: String?
    @AppStorage("savedMealsNonce") private var nonce = 0

    private var shown: [SavedMeal] {
        let all = SavedMealStore.quick(meals)
        guard !search.isEmpty else { return all }
        return all.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        List {
            if let logged {
                Label("Logged \(logged)", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            }
            if meals.isEmpty {
                Text("No saved meals yet. Tap + to add one, or swipe right on a logged meal and tap Save.")
                    .foregroundStyle(.secondary)
            }
            ForEach(shown) { m in
                HStack {
                    Button {
                        toggleFavorite(m)
                    } label: {
                        Image(systemName: m.favorite ? "star.fill" : "star").foregroundStyle(m.favorite ? Color.yellow : Color.secondary)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(m.favorite ? "Take \(m.name) out of your favorites" : "Make \(m.name) a favorite")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(m.name).font(.subheadline.bold())
                        Text("\(Int(m.kcal)) kcal · P \(Int(m.protein)) · C \(Int(m.carbs)) · F \(Int(m.fat))\(m.uses > 0 ? " · logged \(m.uses)×" : "")")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Log") { log(m) }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .accessibilityLabel("Log \(m.name)")
                }
                .swipeActions {
                    Button("Delete", role: .destructive) { delete(m) }
                    Button("Edit") { editing = m }.tint(.blue)
                }
            }
        }
        .searchable(text: $search, prompt: "Search saved meals")
        .navigationTitle("Saved meals")
        .themedBackground()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    editing = SavedMeal(name: "", kcal: 0, protein: 0, carbs: 0, fat: 0)
                } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Add a meal")
            }
        }
        .sheet(item: $editing) { m in
            SavedMealEditor(meal: m) { updated in
                if let i = meals.firstIndex(where: { $0.id == updated.id }) { meals[i] = updated } else { meals.append(updated) }
                persist()
            }
        }
        .onAppear { meals = SavedMealStore.load(person.id) }
    }

    private func persist() {
        SavedMealStore.save(meals, for: person.id)
        nonce += 1
    }

    private func toggleFavorite(_ m: SavedMeal) {
        guard let i = meals.firstIndex(where: { $0.id == m.id }) else { return }
        meals[i].favorite.toggle()
        persist()
    }

    private func delete(_ m: SavedMeal) {
        meals.removeAll { $0.id == m.id }
        persist()
    }

    private func log(_ m: SavedMeal) {
        context.insert(FoodEntry(personID: person.id, name: m.name, calories: m.kcal, protein: m.protein, carbs: m.carbs, fat: m.fat))
        if let i = meals.firstIndex(where: { $0.id == m.id }) {
            meals[i].uses += 1
            meals[i].lastUsed = .now
            persist()
        }
        logged = m.name
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}

struct SavedMealEditor: View {
    @State private var meal: SavedMeal
    // Typed as text: a number field only hands over its number once you leave it, so the last one typed before
    // tapping Save would be lost.
    @State private var kcal: String
    @State private var protein: String
    @State private var carbs: String
    @State private var fat: String
    let onSave: (SavedMeal) -> Void
    @Environment(\.dismiss) private var dismiss

    init(meal: SavedMeal, onSave: @escaping (SavedMeal) -> Void) {
        func text(_ v: Double) -> String { v > 0 ? "\(Int(v.rounded()))" : "" }
        _meal = State(initialValue: meal)
        _kcal = State(initialValue: text(meal.kcal))
        _protein = State(initialValue: text(meal.protein))
        _carbs = State(initialValue: text(meal.carbs))
        _fat = State(initialValue: text(meal.fat))
        self.onSave = onSave
    }

    /// The meal with what's typed. A number that wasn't touched keeps its decimals.
    private var edited: SavedMeal {
        func number(_ text: String, _ old: Double) -> Double {
            let v = max(0, Typed.number(text) ?? 0)
            return v == old.rounded() ? old : v
        }
        var m = meal
        m.name = m.name.trimmingCharacters(in: .whitespaces)
        m.kcal = number(kcal, meal.kcal)
        m.protein = number(protein, meal.protein)
        m.carbs = number(carbs, meal.carbs)
        m.fat = number(fat, meal.fat)
        return m
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name (e.g. Chicken & rice)", text: $meal.name)
                number("Calories", $kcal, "kcal")
                number("Protein", $protein, "g")
                number("Carbs", $carbs, "g")
                number("Fat", $fat, "g")
                Toggle("Favorite", isOn: $meal.favorite)
            }
            .navigationTitle(meal.name.isEmpty ? "New meal" : meal.name)
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.immediately)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(edited)
                        dismiss()
                    }
                    .disabled(meal.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func number(_ label: String, _ value: Binding<String>, _ unit: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            TextField("0", text: value)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 90)
            Text(unit).foregroundStyle(.secondary)
        }
    }
}
