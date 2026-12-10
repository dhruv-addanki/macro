import CryptoKit
import Foundation
import Observation

/// One food sent to POST /v1/nutrients/insight. Matches NutritionInsightRequestSchema
/// in packages/shared/src/schemas/nutritionInsight.ts.
struct InsightFood: Codable, Equatable, Sendable {
    var mealTitle: String
    var name: String
    var portion: String
    var nutrition: Nutrition
}

struct InsightTarget: Codable, Equatable, Sendable {
    var calories: Double
    var proteinG: Double
    var fatG: Double
    var carbsG: Double
}

struct NutritionInsightRequest: Codable, Equatable, Sendable {
    static let maxFoods = 60

    var requestID: String
    var date: String
    var inProgress: Bool
    var target: InsightTarget?
    var foods: [InsightFood]

    private enum CodingKeys: String, CodingKey { case requestID, date, inProgress, target, foods }

    init(requestID: String = "", date: String, inProgress: Bool, target: InsightTarget?, foods: [InsightFood]) {
        self.requestID = requestID
        self.date = date
        self.inProgress = inProgress
        self.target = target
        self.foods = foods
    }

    // The API's schema is strict: target is always sent, as null when there is none.
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(requestID, forKey: .requestID)
        try container.encode(date, forKey: .date)
        try container.encode(inProgress, forKey: .inProgress)
        try container.encode(target, forKey: .target)
        try container.encode(foods, forKey: .foods)
    }

    /// Identifies what was logged that day, so an insight is reused until a meal changes.
    var fingerprint: String {
        var content = self
        content.requestID = ""
        content.inProgress = false
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = (try? encoder.encode(content)) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// The same content gets the same request ID, so a retry is answered from the API's cache.
    static func requestID(for fingerprint: String) -> String {
        var hex = Array(fingerprint.prefix(32))
        hex[12] = "4"
        hex[16] = ["8", "9", "a", "b"][Int(String(hex[16]), radix: 16).map { $0 & 3 } ?? 0]
        let text = String(hex)
        let parts = [text.prefix(8), text.dropFirst(8).prefix(4), text.dropFirst(12).prefix(4), text.dropFirst(16).prefix(4), text.dropFirst(20)]
        return parts.joined(separator: "-")
    }
}

struct NutritionInsightResponse: Codable, Equatable, Sendable {
    var insight: String
    var tone: String

    var note: NutritionNote { NutritionNote(text: insight, tone: tone == "good" ? .good : .watch) }
}

/// The AI-written line on the Home Nutrients card. It is fetched once per version of a
/// day's meals, after a log changes, and kept on the phone. Until it arrives, or if the
/// call fails, the card shows the rule-based note instead.
@MainActor @Observable
final class NutritionInsights {
    /// Older days get an AI line only once they already have one; the rest keep the
    /// rule-based note, so scrolling back through history doesn't spend AI calls.
    nonisolated static let automaticDays = 7
    nonisolated static let defaultsKey = "nutritionInsights.v1"

    private struct Cached: Codable, Equatable {
        var fingerprint: String
        var response: NutritionInsightResponse
    }

    let store: LocalStore
    let configuration: AppConfiguration
    private let ai: any MealAI
    private let defaults: UserDefaults?
    private var cache: [String: Cached] = [:]
    private var inFlight: Set<String> = []

    /// defaults nil keeps insights in memory only.
    init(store: LocalStore, configuration: AppConfiguration, ai: any MealAI = AIClient(), defaults: UserDefaults? = .standard) {
        self.store = store
        self.configuration = configuration
        self.ai = ai
        self.defaults = defaults
        if let data = defaults?.data(forKey: Self.defaultsKey),
           let saved = try? JSONDecoder().decode([String: Cached].self, from: data) {
            cache = saved
        }
    }

    func request(for date: String, today: String = DiaryCalendar.key(Date())) -> NutritionInsightRequest? {
        let foods = store.entries(on: date).flatMap { meal in
            meal.foods.map { InsightFood(mealTitle: meal.title, name: $0.name, portion: $0.portion, nutrition: $0.nutrition) }
        }
        guard !foods.isEmpty else { return nil }
        let target = store.goal(on: date).map { InsightTarget(calories: $0.calories, proteinG: $0.proteinG, fatG: $0.fatG, carbsG: $0.carbsG) }
        return NutritionInsightRequest(date: date, inProgress: date >= today, target: target, foods: Array(foods.prefix(NutritionInsightRequest.maxFoods)))
    }

    /// The AI line for what is logged on that day now, or nil when there isn't one yet.
    func note(for date: String) -> NutritionNote? {
        guard let cached = cache[date], let request = request(for: date), cached.fingerprint == request.fingerprint else { return nil }
        return cached.response.note
    }

    /// Asks for a new line when the day's meals changed since the last one.
    func refreshIfNeeded(date: String, today: String = DiaryCalendar.key(Date()), delay: Duration = .seconds(1)) async {
        guard var request = request(for: date, today: today) else { return }
        let fingerprint = request.fingerprint
        guard cache[date]?.fingerprint != fingerprint, !inFlight.contains(fingerprint) else { return }
        guard cache[date] != nil || date >= DiaryCalendar.shifted(today, days: -Self.automaticDays) else { return }
        guard let configuration = try? configuration.snapshot() else { return }
        // Quick edits in a row ask once: a newer change cancels this wait.
        try? await Task.sleep(for: delay)
        guard !Task.isCancelled else { return }
        request.requestID = NutritionInsightRequest.requestID(for: fingerprint)
        inFlight.insert(fingerprint)
        defer { inFlight.remove(fingerprint) }
        guard let response = try? await ai.nutritionInsight(request, configuration: configuration) else { return }
        let text = response.insight.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        cache[date] = Cached(fingerprint: fingerprint, response: NutritionInsightResponse(insight: text, tone: response.tone))
        persist()
    }

    func clear() {
        cache = [:]
        defaults?.removeObject(forKey: Self.defaultsKey)
    }

    private func persist() {
        guard let defaults, let data = try? JSONEncoder().encode(cache) else { return }
        defaults.set(data, forKey: Self.defaultsKey)
    }
}
