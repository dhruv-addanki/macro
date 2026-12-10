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

    enum CodingKeys: String, CodingKey {
        case requestID, text, selectedDate, captureDate, capturedAt, timeZone, target, recentLogs, previousQuestion, history, images, editContext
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
