import Foundation

enum NutritionCalculator {
    enum Activity: String, CaseIterable {
        // Preserve existing profile values without upgrading "high" to the new highest tier.
        case inactive = "low"
        case lowActive = "moderate"
        case active = "high"
        case veryActive = "veryActive"

        var title: String {
            switch self {
            case .inactive: "Inactive"
            case .lowActive: "Low active"
            case .active: "Active"
            case .veryActive: "Very active"
            }
        }

        var summary: String {
            switch self {
            case .inactive: "Mostly seated, with movement mainly from normal daily tasks."
            case .lowActive: "A seated day with substantial walking or other moderate activity most days."
            case .active: "A physically active job or substantial moderate and vigorous activity most days."
            case .veryActive: "Strenuous work or long, vigorous training on most days."
            }
        }

        var proteinPerKg: Double {
            switch self {
            case .inactive: 1.2
            case .lowActive: 1.4
            case .active, .veryActive: 1.6
            }
        }
    }

    enum EstimateError: LocalizedError {
        case unsupportedProfile, unsuitableTarget

        var errorDescription: String? {
            switch self {
            case .unsupportedProfile: "Check your age, height, and weight. Automatic estimates are for adults 19 and older."
            case .unsuitableTarget: "Macro can't suggest this target from your inputs. Choose maintenance or enter targets from your care team."
            }
        }
    }

    static func maintenanceCalories(age: Int, heightCM: Double, weightKG: Double, sex: String, activity: Activity) throws -> Double {
        guard (19...100).contains(age), (100...250).contains(heightCM), (30...350).contains(weightKG) else {
            throw EstimateError.unsupportedProfile
        }
        // National Academies, Dietary Reference Intakes for Energy (2023), Table 5-16.
        let coefficients: (base: Double, age: Double, height: Double, weight: Double)
        switch (sex, activity) {
        case ("male", .inactive): coefficients = (753.07, -10.83, 6.50, 14.10)
        case ("male", .lowActive): coefficients = (581.47, -10.83, 8.30, 14.94)
        case ("male", .active): coefficients = (1004.82, -10.83, 6.52, 15.91)
        case ("male", .veryActive): coefficients = (-517.88, -10.83, 15.61, 19.11)
        case ("female", .inactive): coefficients = (584.90, -7.01, 5.72, 11.71)
        case ("female", .lowActive): coefficients = (575.77, -7.01, 6.60, 12.14)
        case ("female", .active): coefficients = (710.25, -7.01, 6.54, 12.34)
        case ("female", .veryActive): coefficients = (511.83, -7.01, 9.07, 12.56)
        default: throw EstimateError.unsupportedProfile
        }
        return coefficients.base + coefficients.age * Double(age) + coefficients.height * heightCM + coefficients.weight * weightKG
    }

    static func goal(age: Int, heightCM: Double, weightKG: Double, sex: String, activity: Activity, goalType: String, split: MacroSplit? = nil) throws -> Nutrition {
        let maintenance = try maintenanceCalories(age: age, heightCM: heightCM, weightKG: weightKG, sex: sex, activity: activity)
        let adjustment: Double
        switch goalType {
        case "maintain": adjustment = 0
        case "lose":
            let heightM = heightCM / 100
            guard weightKG / (heightM * heightM) >= 18.5 else { throw EstimateError.unsuitableTarget }
            adjustment = -min(maintenance * 0.10, 500)
        case "gain": adjustment = min(maintenance * 0.05, 250)
        default: throw EstimateError.unsuitableTarget
        }
        let calories = ((maintenance + adjustment) / 25).rounded() * 25
        guard calories >= 1200 else { throw EstimateError.unsuitableTarget }
        // A manual split replaces the automatic one; the calorie target is the same either way.
        if let split, split.isComplete { return split.nutrition(calories: calories) }
        return macroTargets(calories: calories, weightKG: weightKG, activity: activity, goalType: goalType)
    }

    /// Energy per gram used for every macro split: 4 kcal for protein and carbs, 9 kcal for fat.
    static let proteinKcalPerGram = 4.0, fatKcalPerGram = 9.0, carbsKcalPerGram = 4.0

    /// The automatic split. Protein comes first from body weight (g/kg by activity, plus 0.4 g/kg
    /// while losing weight to help keep muscle), fat takes 30% of calories, and carbs get the rest.
    static func macroTargets(calories: Double, weightKG: Double, activity: Activity, goalType: String = "maintain") -> Nutrition {
        // Keep the requested energy intact. Use gram-per-kg protein where available,
        // then balance fat and carbs within the adult macronutrient reference ranges.
        let usableCalories = calories.isFinite && calories > 0 ? calories : 0
        let proteinPerKg = activity.proteinPerKg + (goalType == "lose" ? 0.4 : 0)
        let preferredProteinEnergy = (30...350).contains(weightKG) ? weightKG * proteinPerKg * proteinKcalPerGram : usableCalories * 0.20
        let proteinEnergy = min(max(preferredProteinEnergy, usableCalories * 0.10), usableCalories * 0.35)
        let fatEnergy = min(usableCalories * 0.30, usableCalories * 0.55 - proteinEnergy)
        let carbsEnergy = usableCalories - proteinEnergy - fatEnergy
        return Nutrition(calories: usableCalories, proteinG: proteinEnergy / proteinKcalPerGram,
                         fatG: fatEnergy / fatKcalPerGram, carbsG: carbsEnergy / carbsKcalPerGram)
    }
}

/// A macro split in whole percents of daily calories. Grams follow from the calorie target,
/// so changing calories keeps the same split.
struct MacroSplit: Equatable, Sendable {
    var protein: Int
    var fat: Int
    var carbs: Int

    /// Default for manual mode: 20% protein, 25% fat, 55% carbs.
    static let standard = MacroSplit(protein: 20, fat: 25, carbs: 55)

    init(protein: Int, fat: Int, carbs: Int) {
        self.protein = protein; self.fat = fat; self.carbs = carbs
    }

    /// The nearest whole-percent split for existing gram targets, measured against the energy the
    /// macros supply. Carbs absorb rounding so the result always adds up to 100.
    init?(of nutrition: Nutrition) {
        let protein = nutrition.proteinG * NutritionCalculator.proteinKcalPerGram
        let fat = nutrition.fatG * NutritionCalculator.fatKcalPerGram
        let carbs = nutrition.carbsG * NutritionCalculator.carbsKcalPerGram
        let total = protein + fat + carbs
        guard total.isFinite, total > 0, protein >= 0, fat >= 0, carbs >= 0 else { return nil }
        let proteinPercent = Int((protein / total * 100).rounded())
        let fatPercent = min(Int((fat / total * 100).rounded()), 100 - proteinPercent)
        self.init(protein: proteinPercent, fat: fatPercent, carbs: 100 - proteinPercent - fatPercent)
    }

    var total: Int { protein + fat + carbs }

    /// True when every share is between 0 and 100 and together they make exactly 100%.
    var isComplete: Bool { total == 100 && [protein, fat, carbs].allSatisfy { (0...100).contains($0) } }

    func nutrition(calories: Double) -> Nutrition {
        let usableCalories = calories.isFinite && calories > 0 ? calories : 0
        return Nutrition(
            calories: usableCalories,
            proteinG: usableCalories * Double(protein) / 100 / NutritionCalculator.proteinKcalPerGram,
            fatG: usableCalories * Double(fat) / 100 / NutritionCalculator.fatKcalPerGram,
            carbsG: usableCalories * Double(carbs) / 100 / NutritionCalculator.carbsKcalPerGram)
    }
}

extension UserProfile {
    var usesManualSplit: Bool { macroMode == "manual" }

    /// The saved manual split, or the 20/25/55 default if none has been saved.
    var manualSplit: MacroSplit {
        get {
            let saved = MacroSplit(protein: proteinPercent, fat: fatPercent, carbs: carbsPercent)
            return saved.isComplete ? saved : .standard
        }
        set { proteinPercent = newValue.protein; fatPercent = newValue.fat; carbsPercent = newValue.carbs }
    }
}
