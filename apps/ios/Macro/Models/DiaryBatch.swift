import Foundation

struct DiaryEditQuery: Codable, Equatable, Sendable {
    let search: String?
    let date: String?
    let latest: Bool

    var isValid: Bool {
        (search != nil || date != nil || latest)
            && (search.map { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.count <= 200 } ?? true)
            && (date.map { DiaryCalendar.date($0) != nil } ?? true)
    }

    enum CodingKeys: String, CodingKey { case search, date, latest }
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(search, forKey: .search)
        try container.encode(date, forKey: .date)
        try container.encode(latest, forKey: .latest)
    }
}

struct DiaryEditCandidate: Codable, Equatable, Sendable {
    struct Food: Codable, Equatable, Sendable {
        let name: String
        let portion: String
        let calories: Double
    }
    let id: UUID
    let revision: Int
    let date: String
    let title: String
    let foods: [Food]

    init(_ meal: MealLog, foods: [FoodComponent]) {
        id = meal.id
        revision = meal.revision
        date = meal.dateKey
        title = String(meal.title.prefix(160))
        self.foods = foods.map { Food(name: String($0.name.prefix(120)), portion: String($0.portion.prefix(120)), calories: $0.nutrition.calories) }
    }
}

struct DiaryEditContext: Codable, Equatable, Sendable {
    struct Group: Codable, Equatable, Sendable {
        let query: DiaryEditQuery
        let matches: [DiaryEditCandidate]
        let truncated: Bool
    }
    enum Phase: String, Codable, Sendable { case initial, resolved }
    var phase: Phase = .initial
    var groups: [Group] = []
    var question: String? = nil
}

struct DiaryMealEdit: Codable, Equatable, Sendable {
    let mealID: UUID
    let revision: Int
    let deleteMeal: Bool
    let changes: [DiaryFoodChange]

    func apply(to original: ProposedLog) throws -> ProposedLog? {
        guard revision >= 0, changes.count <= 40, deleteMeal == changes.isEmpty else { throw DiaryError.invalidFood }
        if deleteMeal { return nil }
        var indexed = original.foods.map(Optional.some)
        var seen = Set<Int>()
        for change in changes {
            if change.kind == .append {
                indexed.append(try change.apply(to: nil))
            } else {
                // Indices refer to the original snapshot, even after a removal.
                guard let index = change.index, original.foods.indices.contains(index), seen.insert(index).inserted else {
                    throw DiaryError.invalidFood
                }
                indexed[index] = try change.apply(to: original.foods[index])
            }
        }
        var revised = original
        revised.foods = indexed.compactMap { $0 }
        if revised.foods.isEmpty { return nil }
        try revised.validate()
        return revised
    }
}

struct DiaryFoodChange: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case remove, scale, setNutrient = "set_nutrient", replace, append }
    enum Nutrient: String, Codable, Sendable { case calories, proteinG, fatG, carbsG, sugarG, addedSugarG, fiberG, saturatedFatG, transFatG, monounsaturatedFatG, polyunsaturatedFatG, cholesterolMg, sodiumMg, potassiumMg, calciumMg, ironMg, magnesiumMg, phosphorusMg, zincMg, seleniumMcg, vitaminAMcg, vitaminCMg, vitaminDMcg, vitaminEMg, vitaminKMcg, thiaminMg, riboflavinMg, niacinMg, vitaminB6Mg, folateMcg, vitaminB12Mcg, cholineMg, caffeineMg, alcoholG }
    let kind: Kind
    var index: Int? = nil
    var portion: String? = nil
    var scale: Double? = nil
    var nutrient: Nutrient? = nil
    var value: Double? = nil
    var food: FoodComponent? = nil

    func apply(to original: FoodComponent?) throws -> FoodComponent? {
        guard (kind == .append) == (index == nil), (kind == .append) == (original == nil),
              kind == .scale || (portion == nil && scale == nil),
              kind == .setNutrient || (nutrient == nil && value == nil),
              (kind == .append || kind == .replace) == (food != nil) else { throw DiaryError.invalidFood }
        switch kind {
        case .remove: return nil
        case .replace, .append:
            guard let food, ["estimated", "user_reported"].contains(food.source),
                  (1...200).contains(food.name.trimmingCharacters(in: .whitespacesAndNewlines).count),
                  (1...200).contains(food.portion.trimmingCharacters(in: .whitespacesAndNewlines).count),
                  food.ingredients.count <= 30, food.ingredients.allSatisfy({ (1...200).contains($0.count) }),
                  food.nutrition.isValid else { throw DiaryError.invalidFood }
            return food
        case .scale:
            guard var original, let scale, scale.isFinite, scale > 0, scale <= 1000, let portion,
                  (1...200).contains(portion.trimmingCharacters(in: .whitespacesAndNewlines).count) else { throw DiaryError.invalidFood }
            original.portion = portion
            original.nutrition = original.nutrition.scaled(by: scale)
            guard original.nutrition.isValid else { throw DiaryError.invalidFood }
            return original
        case .setNutrient:
            guard var original, let nutrient, let value, value.isFinite, (0...100_000).contains(value) else { throw DiaryError.invalidFood }
            switch nutrient {
            case .calories: original.nutrition.calories = value
            case .proteinG: original.nutrition.proteinG = value
            case .fatG: original.nutrition.fatG = value
            case .carbsG: original.nutrition.carbsG = value
            default:
                guard let optional = OptionalNutrient(rawValue: nutrient.rawValue) else { throw DiaryError.invalidFood }
                original.nutrition[optional] = value
            }
            original.source = "user_reported"
            return original
        }
    }
}
