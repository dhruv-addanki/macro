import Foundation
import Observation
import UIKit

/// One food sent to POST /v1/foods/nutrients. Matches NutrientBackfillRequestSchema
/// in packages/shared/src/schemas/nutrientBackfill.ts.
struct BackfillFood: Codable, Equatable, Sendable {
    var mealTitle: String
    var name: String
    var portion: String
    var ingredients: [String]
    var nutrition: Nutrition
}

struct NutrientBackfillRequest: Codable, Sendable {
    var requestID: String
    var foods: [BackfillFood]
}

/// The API's answer: only optional nutrients, one entry per food sent, nil when unknown.
struct NutrientBackfillResponse: Decodable, Sendable {
    var foods: [[String: Double?]]

    var estimates: [[OptionalNutrient: Double]] {
        foods.map { food in
            var values: [OptionalNutrient: Double] = [:]
            for nutrient in OptionalNutrient.allCases { if let value = food[nutrient.rawValue] ?? nil { values[nutrient] = value } }
            return values
        }
    }
}

/// A food in the diary that predates the optional nutrients: every one of them is unknown.
struct BackfillTarget: Equatable, Sendable {
    var mealID: UUID
    var index: Int
    var mealTitle: String
    var food: FoodComponent

    var request: BackfillFood {
        BackfillFood(mealTitle: mealTitle, name: food.name, portion: food.portion, ingredients: food.ingredients, nutrition: food.nutrition)
    }

    /// Foods logged after nutrients existed may leave a few unknown on purpose; only
    /// foods with none at all are old entries. That also makes a rerun skip filled foods.
    static func needsNutrients(_ food: FoodComponent) -> Bool {
        OptionalNutrient.allCases.allSatisfy { food.nutrition[$0] == nil }
    }
}

/// Fills in the newer nutrients for foods logged before they existed, ten foods per
/// API call, saving after every call so it can stop at any point and pick up later.
/// Calories, macros and everything else about a food stay exactly as logged.
@MainActor @Observable
final class NutrientBackfill {
    nonisolated static let batchSize = 10

    enum State: Equatable { case idle, running, finished, failed(String) }

    let store: LocalStore
    let configuration: AppConfiguration
    private let ai: any MealAI
    private var task: Task<Void, Never>?
    private(set) var state: State = .idle
    private(set) var total = 0
    private(set) var processed = 0
    private(set) var filled = 0

    init(store: LocalStore, configuration: AppConfiguration, ai: any MealAI = AIClient()) {
        self.store = store
        self.configuration = configuration
        self.ai = ai
    }

    var remaining: Int { store.foodsMissingNutrients().count }

    func start() {
        guard state != .running else { return }
        let pending = store.foodsMissingNutrients()
        total = pending.count
        processed = 0
        filled = 0
        guard !pending.isEmpty else { state = .finished; return }
        let configuration: ProxyConfiguration
        do { configuration = try self.configuration.snapshot() } catch { state = .failed(error.localizedDescription); return }
        state = .running
        UIApplication.shared.isIdleTimerDisabled = true
        task = Task { [weak self] in
            await self?.run(pending, configuration: configuration)
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    func stop() {
        task?.cancel()
    }

    private func run(_ pending: [BackfillTarget], configuration: ProxyConfiguration) async {
        var queue = pending[...]
        while !queue.isEmpty {
            if Task.isCancelled { state = .idle; return }
            let batch = Array(queue.prefix(Self.batchSize))
            queue = queue.dropFirst(batch.count)
            let request = NutrientBackfillRequest(requestID: UUID().uuidString, foods: batch.map(\.request))
            do {
                let estimates = try await ai.fillNutrients(request, configuration: configuration)
                guard estimates.count == batch.count else { throw DiaryError.invalidFood }
                filled += try store.fillNutrients(Array(zip(batch, estimates)))
                processed += batch.count
            } catch is CancellationError {
                state = .idle
                return
            } catch {
                // Saved batches stay saved; starting again continues with what is left.
                state = Task.isCancelled ? .idle : .failed(error.localizedDescription)
                return
            }
        }
        state = .finished
    }
}
