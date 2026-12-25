import Foundation

/// Daily targets and a program worked out on the phone from a few facts (no AI, works offline).
///
/// Calories use the Mifflin-St Jeor equation, the standard for estimating how much a body burns at rest, times an
/// activity factor from the training days, then a gentle deficit or surplus for the goal. Protein follows the goal,
/// and water is about half your body weight in ounces, plus more on training days.
enum TargetMath {
    enum Sex: String, CaseIterable, Identifiable {
        case male, female, unspecified
        var id: String { rawValue }
        var label: String {
            switch self {
            case .male: "Male"
            case .female: "Female"
            case .unspecified: "Rather not say"
            }
        }
    }

    enum Direction { case lose, maintain, gain }

    enum Experience: String, CaseIterable, Identifiable {
        case new, some, experienced
        var id: String { rawValue }
        var label: String {
            switch self {
            case .new: "New"
            case .some: "Some"
            case .experienced: "Experienced"
            }
        }
    }

    /// Body mass index from pounds and inches.
    static func bmi(weightLb: Double, heightIn: Double) -> Double {
        guard heightIn > 0 else { return 0 }
        return 703 * weightLb / (heightIn * heightIn)
    }

    static func bmiLabel(_ bmi: Double) -> String {
        switch bmi {
        case ..<18.5: "Below the healthy range"
        case ..<25: "Healthy range"
        case ..<30: "Above the healthy range"
        default: "Well above the healthy range"
        }
    }

    static func direction(weightLb: Double, goalLb: Double?) -> Direction {
        guard let goalLb else { return .maintain }
        if goalLb < weightLb - 1 { return .lose }
        if goalLb > weightLb + 1 { return .gain }
        return .maintain
    }

    /// Calories burned at rest (Mifflin-St Jeor).
    static func restingCalories(weightLb: Double, heightIn: Double, age: Int, sex: Sex) -> Double {
        let kg = weightLb / Units.lbPerKg
        let cm = heightIn * 2.54
        let base = 10 * kg + 6.25 * cm - 5 * Double(age)
        switch sex {
        case .male: return base + 5
        case .female: return base - 161
        case .unspecified: return base - 78   // halfway between
        }
    }

    /// Everyday movement plus lifting: about 1.35 with 2 training days a week, up to 1.65 with 6.
    static func activityFactor(trainingDays: Int) -> Double {
        1.2 + 0.075 * Double(min(6, max(0, trainingDays)))
    }

    /// Calories to eat each day for the goal, rounded to 50.
    static func calories(weightLb: Double, heightIn: Double, age: Int, sex: Sex, trainingDays: Int, goalLb: Double?) -> Double {
        let burn = restingCalories(weightLb: weightLb, heightIn: heightIn, age: age, sex: sex)
            * activityFactor(trainingDays: trainingDays)
        let bodyMass = bmi(weightLb: weightLb, heightIn: heightIn)
        let teen = age < 18
        var target: Double
        switch direction(weightLb: weightLb, goalLb: goalLb) {
        case .lose:
            // About 20% under (10% for teens), never more than 750 kcal, and no deficit when already light.
            target = bodyMass < 18.5 ? burn : burn - min(750, burn * (teen ? 0.1 : 0.2))
        case .gain:
            target = burn + (teen ? 200 : 300)
        case .maintain:
            target = burn
        }
        let floor: Double = sex == .male ? 1500 : 1200
        return (max(floor, target) / 50).rounded() * 50
    }

    /// Grams of protein a day: more while losing (keeps muscle), a bit less when maintaining.
    static func protein(weightLb: Double, goalLb: Double?) -> Double {
        let grams: Double
        switch direction(weightLb: weightLb, goalLb: goalLb) {
        case .lose: grams = min(weightLb, goalLb ?? weightLb) * 1.0
        case .gain: grams = weightLb * 0.9
        case .maintain: grams = weightLb * 0.8
        }
        return (min(250, max(60, grams)) / 5).rounded() * 5
    }

    /// Ounces of water on a rest day and a training day (the same as the Water card uses).
    static func water(weightLb: Double) -> (rest: Double, training: Double) {
        let base = (weightLb / 2 / 2).rounded() * 2
        return (base, base + 16)
    }

    /// The plan that fits the days you can train, your experience and your goal, with a reason.
    static func recommendedPlan(days: Int, experience: Experience, direction: Direction) -> (plan: TrainingPlan, why: String) {
        let goalText: String = switch direction {
        case .lose: "losing fat while keeping your muscle"
        case .gain: "building muscle"
        case .maintain: "getting stronger"
        }
        switch days {
        case ...2:
            return (PlanLibrary.minimal2, "Two full-body days keep every muscle growing when time is short.")
        case 3:
            return (PlanLibrary.fullBody3, "Three full-body days hit every muscle three times a week, great for \(goalText).")
        case 4:
            return (PlanLibrary.upperLower4, "Upper and lower days with rest between them: strong results for \(goalText) and easy to recover from.")
        case 5:
            if experience == .new {
                return (PlanLibrary.upperLower4, "Starting with four days lets you learn the lifts and recover. Add the fifth day once it feels easy.")
            }
            return (PlanLibrary.split5, "Five focused days give each muscle plenty of work for \(goalText).")
        default:
            if experience == .experienced {
                return (PlanLibrary.ppl6, "Push, pull and legs twice a week: the most volume, for experienced lifters \(direction == .gain ? "building muscle" : "pushing their strength").")
            }
            return (PlanLibrary.split5, "Five days is plenty while you build up. Keep the sixth for a walk or rest.")
        }
    }

    /// A tip that helps most with the goal.
    static func tip(_ direction: Direction) -> String {
        switch direction {
        case .lose: "Aim for 7,000–10,000 steps a day and log walks in the Workout tab. Eat protein at every meal to stay full."
        case .gain: "Eat a protein-rich meal or snack within a couple of hours of training, and add weight when you hit your reps."
        case .maintain: "Keep your lifts going up slowly and your weight steady. Check the Progress tab each week."
        }
    }

    /// Birth years are in this calendar, whatever the phone's own is (2569 is this year in the Thai one).
    static var currentYear: Int { Calendar(identifier: .gregorian).component(.year, from: .now) }
}

extension Person {
    /// Age from the birth year, when set (and a year that makes sense).
    var age: Int? { birthYear.map { TargetMath.currentYear - $0 }.flatMap { (5...120).contains($0) ? $0 : nil } }

    var sexChoice: TargetMath.Sex { sex.flatMap(TargetMath.Sex.init(rawValue:)) ?? .unspecified }

    /// Calories from height, age and training days when setup gave them; nil otherwise.
    func calculatedCalories(bodyWeight: Double?) -> Double? {
        guard let height, height > 0, let age, let bw = bodyWeight ?? goalWeight else { return nil }
        return TargetMath.calories(weightLb: bw, heightIn: height, age: age, sex: sexChoice,
                                   trainingDays: Goals.trainingDays.count, goalLb: goalWeight)
    }
}
