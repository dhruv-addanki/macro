#if DEBUG
import Foundation
import UIKit

// These fixtures are available only with the isolated, in-memory UI test store.
enum RedesignFixtures {
    @MainActor static func populateComposer(_ logging: LoggingController) async throws {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("--uitesting"), arguments.contains("--composer-photos"), logging.draft == nil else { return }
        logging.begin(date: DiaryCalendar.key(Date()))
        let image = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 800)).pngData { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 600, height: 800))
            "NUTRITION FACTS\n\nSynthetic test label\nPlain Greek yogurt\n\nServing size 170 g\n\nCalories 100\nProtein 17 g\nTotal fat 0 g\nCarbohydrate 8 g".draw(
                in: CGRect(x: 40, y: 40, width: 520, height: 720),
                withAttributes: [.font: UIFont.systemFont(ofSize: 32, weight: .medium), .foregroundColor: UIColor.black])
        }
        try await logging.addPhoto(image)
        if arguments.contains("--composer-text") { logging.text = "I ate two servings of the yogurt in the label." }
    }

    static var enabled: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.contains("--uitesting") && arguments.contains("--redesign-fixtures")
    }

    @MainActor static func populate(_ store: LocalStore) throws {
        guard enabled else { return }
        let today = DiaryCalendar.key(Date())
        try store.setGoal(Nutrition(calories: 3300, proteinG: 206, fatG: 110, carbsG: 371), date: DiaryCalendar.shifted(today, days: -40))
        try store.setGoal(Nutrition(calories: 3300, proteinG: 206, fatG: 110, carbsG: 371), date: today)
        store.profile.units = "imperial"
        store.profile.goalType = "gain"
        store.profile.weightKG = 164 / 2.20462
        store.profile.heightCM = 178
        store.profile.age = 28
        store.profile.activity = "high"
        try store.save()
        for (offset, nutrition) in [
            (-3, Nutrition(calories: 3850, proteinG: 125, fatG: 165, carbsG: 359)),
            (-2, Nutrition(calories: 3150, proteinG: 95, fatG: 145, carbsG: 343)),
            (-1, Nutrition(calories: 3320, proteinG: 103, fatG: 163, carbsG: 280))
        ] {
            try store.addManual(ProposedLog(date: DiaryCalendar.shifted(today, days: offset), title: "Daily food log",
                                           foods: [FoodComponent(name: "Meals", portion: "1 day", nutrition: withNutrients(nutrition, typicalDay.map { $0 * nutrition.calories / 3300 }), source: "user_reported")], assumptions: []))
        }
        let breakfast = [
            food("Chai tea with milk and sugar", "4-ounce cup", 45, 1, 1, 8, ingredients: ["Chai tea", "Milk", "Sugar"],
                 nutrients: [7, 5, 0, 0.6, 0, 0.2, 0.05, 3, 25, 90, 70, 0.1, 8, 55, 0.3, 1.5, 20, 0, 0.6, 0, 0.2, 0.02, 0.1, 0.1, 0.02, 3, 0.3, 8, 25, 0]),
            food("Costco butter croissant", "1 croissant", 300, 4, 17, 32, ingredients: ["Croissant", "Butter"],
                 nutrients: [6, 4, 1.5, 10, 0.5, 4.5, 1, 55, 350, 90, 25, 1.4, 11, 70, 0.5, 15, 170, 0.1, 0.1, 0.5, 1.2, 0.3, 0.15, 1.6, 0.04, 60, 0.1, 15, 0, 0]),
            food("Wegmans organic pepper jack cheese", "2 slices (about 1.5 ounces total)", 150, 10, 12, 1,
                 nutrients: [0, 0, 0, 7, 0.3, 3, 0.4, 35, 270, 40, 300, 0.1, 12, 200, 1.3, 6, 110, 0, 0.3, 0.3, 1, 0.01, 0.15, 0, 0.03, 4, 0.35, 6, 0, 0]),
            food("Hummus", "4 tablespoons", 200, 5, 10, 23,
                 nutrients: [0.5, 0, 4, 1.4, 0, 5.5, 2.5, 0, 430, 140, 30, 1.5, 40, 110, 1, 1.5, 1, 0, 0, 1, 3, 0.1, 0.03, 0.25, 0.25, 50, 0, 15, 0, 0]),
            food("Sweets", "1 small serving", 160, 8.2, 4.2, 29,
                 nutrients: [22, 20, 0.5, 2.5, 0.1, 1.2, 0.3, 10, 60, 80, 50, 0.6, 15, 60, 0.4, 2, 30, 0, 0.2, 0.2, 1, 0.05, 0.1, 0.3, 0.03, 10, 0.1, 10, 0, 0])
        ]
        try store.addManual(ProposedLog(date: today, title: "Chai, croissant, cheese, hummus and sweets", foods: breakfast, assumptions: []))
        try store.addManual(ProposedLog(date: today, title: "Flat white and shortbread cookies",
                                       foods: [food("Flat white and shortbread cookies", "1 coffee and 2 cookies", 204, 5.2, 11.5, 21,
                 nutrients: [9, 6, 0.5, 7, 0.2, 3, 0.6, 30, 150, 250, 180, 0.6, 25, 170, 0.8, 6, 90, 0, 1.5, 0.3, 1, 0.08, 0.3, 0.8, 0.05, 20, 0.6, 25, 130, 0])], assumptions: []))
        try store.addManual(ProposedLog(date: today, title: "Original Sun Chips",
                                       foods: [food("Original Sun Chips", "1 bag", 140, 2, 6, 19,
                 nutrients: [2, 2, 2, 0.5, 0, 3.5, 1.5, 0, 110, 80, 10, 0.4, 25, 70, 0.5, 3, 0, 0, 0, 0.6, 2, 0.05, 0.03, 0.6, 0.07, 5, 0, 5, 0, 0])], assumptions: []))
        try store.addManual(ProposedLog(date: today, title: "Paneer, rice and dal",
                                       foods: [food("Paneer, rice and dal", "1 dinner", 1485, 29.6, 73.3, 181,
                 nutrients: [8, 2, 14, 35, 1, 20, 10, 110, 1900, 1400, 750, 7, 220, 1000, 6, 35, 350, 15, 0.5, 5, 30, 0.7, 0.6, 10, 0.9, 350, 0.8, 120, 0, 0])], assumptions: []))
        store.undoAction = nil
    }

    private static func food(_ name: String, _ portion: String, _ calories: Double, _ protein: Double,
                             _ fat: Double, _ carbs: Double, ingredients: [String] = [], nutrients: [Double] = []) -> FoodComponent {
        FoodComponent(name: name, portion: portion,
                      nutrition: withNutrients(Nutrition(calories: calories, proteinG: protein, fatG: fat, carbsG: carbs), nutrients),
                      ingredients: ingredients, source: "user_reported")
    }

    /// Values in `OptionalNutrient.allCases` order.
    private static func withNutrients(_ nutrition: Nutrition, _ values: [Double]) -> Nutrition {
        var result = nutrition
        for (nutrient, value) in zip(OptionalNutrient.allCases, values) { result[nutrient] = value }
        return result
    }

    /// A plausible 3,300 kcal day, in `OptionalNutrient.allCases` order.
    private static let typicalDay: [Double] = [80, 35, 28, 45, 1, 40, 20, 300, 3600, 3000, 1000, 16, 380, 1600, 12, 90,
                                               700, 60, 4, 10, 90, 1.4, 1.8, 22, 1.8, 400, 4, 350, 150, 0]

    static let waveform: [Double] = [0.04, 0.04, 0.05, 0.06, 0.08, 0.12, 0.08, 0.06, 0.10, 0.18, 0.32, 0.55, 0.78, 0.62, 0.88, 0.72, 0.44, 0.24, 0.10, 0.06, 0.05, 0.04, 0.05, 0.04, 0.04, 0.04, 0.04, 0.04, 0.04, 0.04, 0.04, 0.04]
}
#endif
