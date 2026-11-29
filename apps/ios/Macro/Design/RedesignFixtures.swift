#if DEBUG
import Foundation

// These fixtures are available only with the isolated, in-memory UI test store.
enum RedesignFixtures {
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
                                           foods: [FoodComponent(name: "Meals", portion: "1 day", nutrition: nutrition, source: "user_reported")], assumptions: []))
        }
        let breakfast = [
            food("Chai tea with milk and sugar", "4-ounce cup", 45, 1, 1, 8, ingredients: ["Chai tea", "Milk", "Sugar"]),
            food("Costco butter croissant", "1 croissant", 300, 4, 17, 32, ingredients: ["Croissant", "Butter"]),
            food("Wegmans organic pepper jack cheese", "2 slices (about 1.5 ounces total)", 150, 10, 12, 1),
            food("Hummus", "4 tablespoons", 200, 5, 10, 23),
            food("Sweets", "1 small serving", 160, 8.2, 4.2, 29)
        ]
        try store.addManual(ProposedLog(date: today, title: "Chai, croissant, cheese, hummus and sweets", foods: breakfast, assumptions: []))
        try store.addManual(ProposedLog(date: today, title: "Flat white and shortbread cookies",
                                       foods: [food("Flat white and shortbread cookies", "1 coffee and 2 cookies", 204, 5.2, 11.5, 21)], assumptions: []))
        try store.addManual(ProposedLog(date: today, title: "Original Sun Chips",
                                       foods: [food("Original Sun Chips", "1 bag", 140, 2, 6, 19)], assumptions: []))
        try store.addManual(ProposedLog(date: today, title: "Paneer, rice and dal",
                                       foods: [food("Paneer, rice and dal", "1 dinner", 1485, 29.6, 73.3, 181)], assumptions: []))
        store.undoAction = nil
    }

    private static func food(_ name: String, _ portion: String, _ calories: Double, _ protein: Double,
                             _ fat: Double, _ carbs: Double, ingredients: [String] = []) -> FoodComponent {
        FoodComponent(name: name, portion: portion,
                      nutrition: Nutrition(calories: calories, proteinG: protein, fatG: fat, carbsG: carbs), ingredients: ingredients, source: "user_reported")
    }

    static let waveform: [Double] = [0.04, 0.04, 0.05, 0.06, 0.08, 0.12, 0.08, 0.06, 0.10, 0.18, 0.32, 0.55, 0.78, 0.62, 0.88, 0.72, 0.44, 0.24, 0.10, 0.06, 0.05, 0.04, 0.05, 0.04, 0.04, 0.04, 0.04, 0.04, 0.04, 0.04, 0.04, 0.04]
}
#endif
