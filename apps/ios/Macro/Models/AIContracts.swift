import Foundation

/// Nutrients for one food or a total, in FDA Nutrition Facts units (the key suffix
/// names the unit). Optional nutrients are nil when unknown, which is never zero.
struct Nutrition: Codable, Equatable, Sendable {
    var calories: Double = 0
    var proteinG: Double = 0
    var fatG: Double = 0
    var carbsG: Double = 0
    var sugarG: Double? = nil
    var addedSugarG: Double? = nil
    var fiberG: Double? = nil
    var saturatedFatG: Double? = nil
    var transFatG: Double? = nil
    var monounsaturatedFatG: Double? = nil
    var polyunsaturatedFatG: Double? = nil
    var cholesterolMg: Double? = nil
    var sodiumMg: Double? = nil
    var potassiumMg: Double? = nil
    var calciumMg: Double? = nil
    var ironMg: Double? = nil
    var magnesiumMg: Double? = nil
    var phosphorusMg: Double? = nil
    var zincMg: Double? = nil
    var seleniumMcg: Double? = nil
    var vitaminAMcg: Double? = nil
    var vitaminCMg: Double? = nil
    var vitaminDMcg: Double? = nil
    var vitaminEMg: Double? = nil
    var vitaminKMcg: Double? = nil
    var thiaminMg: Double? = nil
    var riboflavinMg: Double? = nil
    var niacinMg: Double? = nil
    var vitaminB6Mg: Double? = nil
    var folateMcg: Double? = nil
    var vitaminB12Mcg: Double? = nil
    var cholineMg: Double? = nil
    var caffeineMg: Double? = nil
    var alcoholG: Double? = nil

    static let zero = Nutrition()

    subscript(nutrient: OptionalNutrient) -> Double? {
        get { self[keyPath: nutrient.keyPath] }
        set { self[keyPath: nutrient.keyPath] = newValue }
    }

    private enum CoreKey: String, CodingKey { case calories, proteinG, fatG, carbsG }
    private struct OptionalKey: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(_ nutrient: OptionalNutrient) { stringValue = nutrient.rawValue }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { return nil }
    }

    init(calories: Double = 0, proteinG: Double = 0, fatG: Double = 0, carbsG: Double = 0,
         sugarG: Double? = nil, fiberG: Double? = nil, sodiumMg: Double? = nil, other: [OptionalNutrient: Double] = [:]) {
        self.calories = calories
        self.proteinG = proteinG
        self.fatG = fatG
        self.carbsG = carbsG
        for (nutrient, value) in other { self[nutrient] = value }
        self.sugarG = sugarG ?? other[.sugarG]
        self.fiberG = fiberG ?? other[.fiberG]
        self.sodiumMg = sodiumMg ?? other[.sodiumMg]
    }

    // Diaries saved before an optional nutrient existed decode it as unknown.
    init(from decoder: Decoder) throws {
        let core = try decoder.container(keyedBy: CoreKey.self)
        calories = try core.decode(Double.self, forKey: .calories)
        proteinG = try core.decode(Double.self, forKey: .proteinG)
        fatG = try core.decode(Double.self, forKey: .fatG)
        carbsG = try core.decode(Double.self, forKey: .carbsG)
        let optional = try decoder.container(keyedBy: OptionalKey.self)
        for nutrient in OptionalNutrient.allCases {
            self[nutrient] = try optional.decodeIfPresent(Double.self, forKey: OptionalKey(nutrient))
        }
    }

    // The API's schema is strict: every key is sent, unknowns as null.
    func encode(to encoder: Encoder) throws {
        var core = encoder.container(keyedBy: CoreKey.self)
        try core.encode(calories, forKey: .calories)
        try core.encode(proteinG, forKey: .proteinG)
        try core.encode(fatG, forKey: .fatG)
        try core.encode(carbsG, forKey: .carbsG)
        var optional = encoder.container(keyedBy: OptionalKey.self)
        for nutrient in OptionalNutrient.allCases {
            try optional.encode(self[nutrient], forKey: OptionalKey(nutrient))
        }
    }

    var isValid: Bool {
        [calories, proteinG, fatG, carbsG].allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 100_000 }
            && OptionalNutrient.allCases.compactMap { self[$0] }.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 100_000 }
    }

    func scaled(by scale: Double) -> Nutrition {
        var result = Nutrition(calories: calories * scale, proteinG: proteinG * scale, fatG: fatG * scale, carbsG: carbsG * scale)
        for nutrient in OptionalNutrient.allCases { result[nutrient] = self[nutrient].map { $0 * scale } }
        return result
    }

    /// Macros always add up. An optional nutrient's total is known only when every
    /// food knows it, so a partial sum is never shown as the whole.
    static func total(_ values: [Nutrition]) -> Nutrition {
        var result = Nutrition(
            calories: values.reduce(0) { $0 + $1.calories },
            proteinG: values.reduce(0) { $0 + $1.proteinG },
            fatG: values.reduce(0) { $0 + $1.fatG },
            carbsG: values.reduce(0) { $0 + $1.carbsG }
        )
        guard !values.isEmpty else { return result }
        for nutrient in OptionalNutrient.allCases where values.allSatisfy({ $0[nutrient] != nil }) {
            result[nutrient] = values.reduce(0) { $0 + ($1[nutrient] ?? 0) }
        }
        return result
    }
}

/// Must match OPTIONAL_NUTRIENTS in packages/shared/src/schemas/voiceLogging.ts.
enum OptionalNutrient: String, CaseIterable, Codable, Sendable {
    case sugarG, addedSugarG, fiberG, saturatedFatG, transFatG, monounsaturatedFatG, polyunsaturatedFatG, cholesterolMg, sodiumMg, potassiumMg, calciumMg, ironMg, magnesiumMg, phosphorusMg, zincMg, seleniumMcg, vitaminAMcg, vitaminCMg, vitaminDMcg, vitaminEMg, vitaminKMcg, thiaminMg, riboflavinMg, niacinMg, vitaminB6Mg, folateMcg, vitaminB12Mcg, cholineMg, caffeineMg, alcoholG

    var keyPath: WritableKeyPath<Nutrition, Double?> {
        switch self {
        case .sugarG: \.sugarG
        case .addedSugarG: \.addedSugarG
        case .fiberG: \.fiberG
        case .saturatedFatG: \.saturatedFatG
        case .transFatG: \.transFatG
        case .monounsaturatedFatG: \.monounsaturatedFatG
        case .polyunsaturatedFatG: \.polyunsaturatedFatG
        case .cholesterolMg: \.cholesterolMg
        case .sodiumMg: \.sodiumMg
        case .potassiumMg: \.potassiumMg
        case .calciumMg: \.calciumMg
        case .ironMg: \.ironMg
        case .magnesiumMg: \.magnesiumMg
        case .phosphorusMg: \.phosphorusMg
        case .zincMg: \.zincMg
        case .seleniumMcg: \.seleniumMcg
        case .vitaminAMcg: \.vitaminAMcg
        case .vitaminCMg: \.vitaminCMg
        case .vitaminDMcg: \.vitaminDMcg
        case .vitaminEMg: \.vitaminEMg
        case .vitaminKMcg: \.vitaminKMcg
        case .thiaminMg: \.thiaminMg
        case .riboflavinMg: \.riboflavinMg
        case .niacinMg: \.niacinMg
        case .vitaminB6Mg: \.vitaminB6Mg
        case .folateMcg: \.folateMcg
        case .vitaminB12Mcg: \.vitaminB12Mcg
        case .cholineMg: \.cholineMg
        case .caffeineMg: \.caffeineMg
        case .alcoholG: \.alcoholG
        }
    }
}

struct FoodComponent: Codable, Equatable, Identifiable, Sendable {
    var name: String
    var portion: String
    var nutrition: Nutrition
    var ingredients: [String] = []
    var source: String = "estimated"
    var id: String { "\(name)|\(portion)" }
}

struct ProposedLog: Codable, Equatable, Sendable {
    var date: String
    var title: String
    var foods: [FoodComponent]
    var assumptions: [String]

    var nutrition: Nutrition { .total(foods.map(\.nutrition)) }

    func validate() throws {
        guard DiaryCalendar.date(date) != nil, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              title.count <= 200, !foods.isEmpty, foods.count <= 40,
              foods.allSatisfy({ !$0.name.isEmpty && !$0.portion.isEmpty && $0.nutrition.isValid }) else {
            throw DiaryError.invalidFood
        }
    }
}

struct LogContext: Codable, Sendable {
    var id: String
    var revision: Int
    var date: String
    var title: String
    var foods: [FoodComponent]
    var assumptions: [String]
}

struct HistoricalFood: Codable, Equatable, Sendable {
    var id: String
    var date: String
    var food: FoodComponent
}

struct FoodHistory: Codable, Sendable {
    var phase: String
    var queries: [String]
    var matches: [HistoricalFood]

    static let initial = FoodHistory(phase: "initial", queries: [], matches: [])
}

struct InterpretRequest: Codable, Sendable {
    var requestID: String
    var text: String
    var selectedDate: String
    var captureDate: String
    var capturedAt: String
    var timeZone: String
    var target: LogContext?
    var recentLogs: [LogContext]
    var previousQuestion: String?
    var history: FoodHistory? = nil
    var images: [MealImageInput]? = nil
    var editContext: DiaryEditContext? = nil
    var targetFoodIndex: Int? = nil

    enum CodingKeys: String, CodingKey {
        case requestID, text, selectedDate, captureDate, capturedAt, timeZone, target, recentLogs, previousQuestion, history, images, editContext, targetFoodIndex
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(requestID, forKey: .requestID)
        try c.encode(text, forKey: .text)
        try c.encode(selectedDate, forKey: .selectedDate)
        try c.encode(captureDate, forKey: .captureDate)
        try c.encode(capturedAt, forKey: .capturedAt)
        try c.encode(timeZone, forKey: .timeZone)
        try c.encode(target, forKey: .target)
        try c.encode(recentLogs, forKey: .recentLogs)
        try c.encode(previousQuestion, forKey: .previousQuestion)
        try c.encodeIfPresent(history, forKey: .history)
        try c.encodeIfPresent(images, forKey: .images)
        try c.encodeIfPresent(editContext, forKey: .editContext)
        try c.encodeIfPresent(targetFoodIndex, forKey: .targetFoodIndex)
    }
}

struct InterpretResult: Codable, Equatable, Sendable {
    var schemaVersion: Int = 1
    var action: String
    var logs: [ProposedLog]
    var targetLogID: String?
    var expectedRevision: Int?
    var question: String?
    var historyQueries: [String]? = nil
    var editQueries: [DiaryEditQuery]? = nil
    var edits: [DiaryMealEdit]? = nil

    func validate() throws {
        if schemaVersion == 2 { try validateBatch(); return }
        guard editQueries == nil, edits == nil else { throw DiaryError.invalidFood }
        guard schemaVersion == 1 else { throw DiaryError.invalidFood }
        switch action {
        case "create":
            guard !logs.isEmpty, logs.count <= 10, targetLogID == nil, expectedRevision == nil, question == nil else { throw DiaryError.invalidFood }
        case "update":
            guard logs.count == 1, let targetLogID, UUID(uuidString: targetLogID) != nil,
                  let expectedRevision, expectedRevision >= 0, question == nil else { throw DiaryError.invalidFood }
        case "clarify":
            guard logs.isEmpty, let question, !question.isEmpty, targetLogID == nil, expectedRevision == nil else { throw DiaryError.invalidFood }
        case "lookup_history":
            guard logs.isEmpty, targetLogID == nil, expectedRevision == nil, question == nil,
                  let historyQueries, (1...5).contains(historyQueries.count),
                  historyQueries.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.count <= 200 }) else { throw DiaryError.invalidFood }
        default: throw DiaryError.invalidFood
        }
        guard action == "lookup_history" || historyQueries == nil else { throw DiaryError.invalidFood }
        try logs.forEach { try $0.validate() }
    }

    private func validateBatch() throws {
        guard targetLogID == nil, expectedRevision == nil, let edits, edits.count <= 5, logs.count <= 10,
              Set(edits.map(\.mealID)).count == edits.count else { throw DiaryError.invalidFood }
        switch action {
        case "batch":
            guard !logs.isEmpty || !edits.isEmpty, question == nil, editQueries == nil, historyQueries == nil else { throw DiaryError.invalidFood }
        case "lookup_history":
            guard logs.isEmpty, edits.isEmpty, question == nil, editQueries != nil || historyQueries != nil,
                  editQueries.map({ (1...5).contains($0.count) && $0.allSatisfy(\.isValid) }) ?? true,
                  historyQueries.map({ (1...5).contains($0.count) && $0.allSatisfy { !$0.isEmpty && $0.count <= 200 } }) ?? true else {
                throw DiaryError.invalidFood
            }
        case "clarify":
            guard logs.isEmpty, edits.isEmpty, editQueries == nil, historyQueries == nil,
                  let question, (1...500).contains(question.trimmingCharacters(in: .whitespacesAndNewlines).count) else { throw DiaryError.invalidFood }
        default: throw DiaryError.invalidFood
        }
        try logs.forEach { try $0.validate() }
    }
}

enum DiaryError: LocalizedError {
    case invalidFood, staleCorrection, canceled, noUndo, invalidGoal, missingTarget
    var errorDescription: String? {
        switch self {
        case .invalidFood: "The food data is incomplete or invalid. Your diary has not changed."
        case .staleCorrection: "This meal changed while the request was processing. Please try the correction again."
        case .canceled: "This submission was canceled."
        case .noUndo: "This change can no longer be undone because the meal was edited again."
        case .invalidGoal: "Enter valid positive calories and nonnegative macro targets."
        case .missingTarget: "The meal to correct is no longer available."
        }
    }
}

extension Double {
    var roundedText: String { formatted(.number.precision(.fractionLength(0))) }
    var nutrientText: String { formatted(.number.precision(.fractionLength(0...1))) }
}

enum NutrientGroup: String, CaseIterable, Sendable {
    case carbs = "Carbs", fats = "Fats", minerals = "Minerals", vitamins = "Vitamins", other = "Other"
    var nutrients: [OptionalNutrient] { OptionalNutrient.allCases.filter { $0.group == self } }
}

extension OptionalNutrient {
    var name: String {
        switch self {
        case .sugarG: "Sugar"
        case .addedSugarG: "Added sugar"
        case .fiberG: "Fiber"
        case .saturatedFatG: "Saturated fat"
        case .transFatG: "Trans fat"
        case .monounsaturatedFatG: "Monounsaturated fat"
        case .polyunsaturatedFatG: "Polyunsaturated fat"
        case .cholesterolMg: "Cholesterol"
        case .sodiumMg: "Sodium"
        case .potassiumMg: "Potassium"
        case .calciumMg: "Calcium"
        case .ironMg: "Iron"
        case .magnesiumMg: "Magnesium"
        case .phosphorusMg: "Phosphorus"
        case .zincMg: "Zinc"
        case .seleniumMcg: "Selenium"
        case .vitaminAMcg: "Vitamin A"
        case .vitaminCMg: "Vitamin C"
        case .vitaminDMcg: "Vitamin D"
        case .vitaminEMg: "Vitamin E"
        case .vitaminKMcg: "Vitamin K"
        case .thiaminMg: "Thiamin (B1)"
        case .riboflavinMg: "Riboflavin (B2)"
        case .niacinMg: "Niacin (B3)"
        case .vitaminB6Mg: "Vitamin B6"
        case .folateMcg: "Folate"
        case .vitaminB12Mcg: "Vitamin B12"
        case .cholineMg: "Choline"
        case .caffeineMg: "Caffeine"
        case .alcoholG: "Alcohol"
        }
    }

    var unit: String {
        if rawValue.hasSuffix("Mcg") { return "mcg" }
        if rawValue.hasSuffix("Mg") { return "mg" }
        return "g"
    }

    var group: NutrientGroup {
        switch self {
        case .sugarG, .addedSugarG, .fiberG: .carbs
        case .saturatedFatG, .transFatG, .monounsaturatedFatG, .polyunsaturatedFatG, .cholesterolMg: .fats
        case .sodiumMg, .potassiumMg, .calciumMg, .ironMg, .magnesiumMg, .phosphorusMg, .zincMg, .seleniumMcg: .minerals
        case .vitaminAMcg, .vitaminCMg, .vitaminDMcg, .vitaminEMg, .vitaminKMcg, .thiaminMg, .riboflavinMg,
             .niacinMg, .vitaminB6Mg, .folateMcg, .vitaminB12Mcg, .cholineMg: .vitamins
        case .caffeineMg, .alcoholG: .other
        }
    }

    /// FDA Daily Values for adults and children 4+ (21 CFR 101.9), in this nutrient's
    /// unit. Caffeine uses FDA's 400 mg guidance for healthy adults. nil: no reference.
    var dailyValue: Double? {
        switch self {
        case .addedSugarG: 50
        case .fiberG: 28
        case .saturatedFatG: 20
        case .cholesterolMg: 300
        case .sodiumMg: 2300
        case .potassiumMg: 4700
        case .calciumMg: 1300
        case .ironMg: 18
        case .magnesiumMg: 420
        case .phosphorusMg: 1250
        case .zincMg: 11
        case .seleniumMcg: 55
        case .vitaminAMcg: 900
        case .vitaminCMg: 90
        case .vitaminDMcg: 20
        case .vitaminEMg: 15
        case .vitaminKMcg: 120
        case .thiaminMg: 1.2
        case .riboflavinMg: 1.3
        case .niacinMg: 16
        case .vitaminB6Mg: 1.7
        case .folateMcg: 400
        case .vitaminB12Mcg: 2.4
        case .cholineMg: 550
        case .caffeineMg: 400
        case .sugarG, .transFatG, .monounsaturatedFatG, .polyunsaturatedFatG, .alcoholG: nil
        }
    }

    /// The Daily Value is a ceiling to stay under rather than a target to reach.
    var isLimit: Bool { [.addedSugarG, .saturatedFatG, .cholesterolMg, .sodiumMg, .caffeineMg].contains(self) }

    func amountText(_ value: Double) -> String {
        value < 10 ? value.formatted(.number.precision(.fractionLength(0...1))) : value.roundedText
    }
}

/// One nutrient summed over foods. Unlike `Nutrition.total`, this keeps the known
/// part of a partial sum, so a day with an older meal still shows what is known.
struct NutrientTally: Equatable, Sendable {
    var amount: Double = 0
    /// Foods (or, for an average, days) with no estimate for this nutrient.
    var unknownCount = 0
    var hasData = false

    init(amount: Double = 0, unknownCount: Int = 0, hasData: Bool = false) {
        self.amount = amount
        self.unknownCount = unknownCount
        self.hasData = hasData
    }

    init(_ nutrient: OptionalNutrient, in values: [Nutrition]) {
        for value in values {
            if let known = value[nutrient] { amount += known; hasData = true } else { unknownCount += 1 }
        }
    }

    var isPartial: Bool { hasData && unknownCount > 0 }

    func percentOfDailyValue(_ nutrient: OptionalNutrient) -> Double? {
        guard hasData, let dailyValue = nutrient.dailyValue, dailyValue > 0 else { return nil }
        return amount / dailyValue * 100
    }

    /// Mean over the days that have any data. unknownCount counts partial days.
    static func average(_ days: [NutrientTally]) -> NutrientTally {
        let known = days.filter(\.hasData)
        guard !known.isEmpty else { return NutrientTally() }
        return NutrientTally(amount: known.reduce(0) { $0 + $1.amount } / Double(known.count),
                             unknownCount: known.filter(\.isPartial).count, hasData: true)
    }
}
