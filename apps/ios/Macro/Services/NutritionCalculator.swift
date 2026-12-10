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

    static func goal(age: Int, heightCM: Double, weightKG: Double, sex: String, activity: Activity, goalType: String) throws -> Nutrition {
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
        return macroTargets(calories: calories, weightKG: weightKG, activity: activity)
    }

    static func macroTargets(calories: Double, weightKG: Double, activity: Activity) -> Nutrition {
        // Keep the requested energy intact. Use gram-per-kg protein where available,
        // then balance fat and carbs within the adult macronutrient reference ranges.
        let usableCalories = calories.isFinite && calories > 0 ? calories : 0
        let preferredProteinEnergy = (30...350).contains(weightKG) ? weightKG * activity.proteinPerKg * 4 : usableCalories * 0.20
        let proteinEnergy = min(max(preferredProteinEnergy, usableCalories * 0.10), usableCalories * 0.35)
        let fatEnergy = min(usableCalories * 0.30, usableCalories * 0.55 - proteinEnergy)
        let carbsEnergy = usableCalories - proteinEnergy - fatEnergy
        return Nutrition(calories: usableCalories, proteinG: proteinEnergy / 4, fatG: fatEnergy / 9, carbsG: carbsEnergy / 4)
    }
}
