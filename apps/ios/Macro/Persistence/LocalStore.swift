import Foundation
import Observation
import OSLog
import SwiftData
import WidgetKit

struct LogSnapshot: Codable {
    var id: UUID
    var submissionID: UUID
    var proposed: ProposedLog
    var transcript: String
    var consumedAt: Date
    var timeZone: String
    var revision: Int
}

struct DiaryUndo {
    var label: String
    var before: [LogSnapshot]
    var after: [UUID: Int]
    var deletedIDs: Set<UUID>
}

@MainActor @Observable
final class LocalStore {
    private static let widgetLogger = Logger(subsystem: "Macro", category: "Widget")
    let container: ModelContainer
    let photoStore: MealPhotoStore
    private let widgetSnapshotFile: URL?
    private var context: ModelContext { container.mainContext }
    private(set) var logs: [MealLog] = []
    private(set) var goals: [NutritionGoal] = []
    private(set) var drafts: [PendingSubmission] = []
    private(set) var profile: UserProfile
    var undoAction: DiaryUndo?

    init(inMemory: Bool = false, url: URL? = nil, widgetSnapshotFile: URL? = nil) throws {
        self.widgetSnapshotFile = widgetSnapshotFile ?? (inMemory || url != nil ? nil : WidgetNutritionSnapshot.containerFile())
        if let url {
            photoStore = MealPhotoStore(root: url.deletingLastPathComponent().appendingPathComponent("MealPhotos"))
        } else if inMemory {
            photoStore = MealPhotoStore(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        } else {
            photoStore = MealPhotoStore()
        }
        let schema = Schema(versionedSchema: MacroSchemaV1.self)
        let configuration: ModelConfiguration
        if let url {
            configuration = ModelConfiguration("Macro", schema: schema, url: url, cloudKitDatabase: .none)
        } else {
            // The app group is only for the aggregate widget snapshot, not the diary database.
            configuration = ModelConfiguration("Macro", schema: schema, isStoredInMemoryOnly: inMemory, groupContainer: .none, cloudKitDatabase: .none)
        }
        container = try ModelContainer(for: schema, configurations: [configuration])
        container.mainContext.autosaveEnabled = false
        let profiles = try container.mainContext.fetch(FetchDescriptor<UserProfile>())
        profile = profiles.first ?? UserProfile()
        if profiles.isEmpty { container.mainContext.insert(profile); try container.mainContext.save() }
        try refresh()
        for draft in drafts where ["recording", "transcribing", "estimating", "saving"].contains(draft.state) {
            draft.state = "failed"
            draft.errorMessage = "This submission was interrupted. Retry it or continue editing."
        }
        try context.save()
        try refresh()
    }

    func refresh() throws {
        logs = try context.fetch(FetchDescriptor<MealLog>()).sorted {
            if $0.consumedAt != $1.consumedAt { return $0.consumedAt < $1.consumedAt }
            if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
            return $0.id.uuidString < $1.id.uuidString
        }
        for log in logs {
            let foods = try JSONDecoder().decode([FoodComponent].self, from: log.foodsData)
            let assumptions = try JSONDecoder().decode([String].self, from: log.assumptionsData)
            try ProposedLog(date: log.dateKey, title: log.title, foods: foods, assumptions: assumptions).validate()
        }
        goals = try context.fetch(FetchDescriptor<NutritionGoal>()).sorted {
            if $0.effectiveFrom != $1.effectiveFrom { return $0.effectiveFrom < $1.effectiveFrom }
            return $0.createdAt < $1.createdAt
        }
        drafts = try context.fetch(FetchDescriptor<PendingSubmission>()).filter { !["completed", "canceled"].contains($0.state) }.sorted { $0.createdAt > $1.createdAt }
        publishWidgetSnapshot()
    }

    /// Writes today's and tomorrow's totals for the Home Screen widget and asks WidgetKit to redraw.
    /// A diary change reloads only when the totals changed. `forceReload` (app opening or closing)
    /// always reloads, so a reload that WidgetKit dropped or deferred, for example one requested
    /// while a log finished in the background, can't leave the widget stale until the next change.
    func publishWidgetSnapshot(now: Date = .now, forceReload: Bool = false) {
        guard let file = widgetSnapshotFile else { return }
        let calendar = WidgetNutritionSnapshot.calendar()
        let nextDay = WidgetNutritionSnapshot.nextDay(after: now, in: calendar)
        let days = [now, nextDay].reduce(into: [String: WidgetNutrition]()) { days, date in
            let key = WidgetNutritionSnapshot.dayKey(date, in: calendar)
            let totals = totals(on: key)
            let goal = goal(on: key)?.nutrition
            days[key] = WidgetNutrition(calories: totals.calories, proteinG: totals.proteinG, carbsG: totals.carbsG,
                                        fatG: totals.fatG, calorieGoal: goal?.calories, proteinGoalG: goal?.proteinG,
                                        carbsGoalG: goal?.carbsG, fatGoalG: goal?.fatG)
        }
        do {
            let changed = try WidgetNutritionSnapshot(days: days).writeIfChanged(to: file)
            if changed || forceReload, file == WidgetNutritionSnapshot.containerFile() {
                WidgetCenter.shared.reloadTimelines(ofKind: WidgetNutritionSnapshot.kind)
            }
        } catch {
            Self.widgetLogger.error("Could not publish widget totals: \(error.localizedDescription, privacy: .private)")
        }
    }

    func entries(on date: String) -> [MealLog] { logs.filter { $0.dateKey == date } }
    func totals(on date: String) -> Nutrition { .total(entries(on: date).map(\.nutrition)) }
    func goal(on date: String) -> NutritionGoal? { goals.last { $0.effectiveFrom <= date } }
    func log(_ id: UUID) -> MealLog? { logs.first { $0.id == id } }

    func beginSubmission(date: String, target: MealLog? = nil, foodIndex: Int? = nil) throws -> PendingSubmission {
        if let foodIndex, !(target?.foods.indices.contains(foodIndex) ?? false) { throw DiaryError.missingTarget }
        let draft = PendingSubmission(date: date, target: target, foodIndex: foodIndex)
        context.insert(draft)
        try save()
        return draft
    }

    func save() throws {
        do { try context.save(); try refresh() } catch { context.rollback(); try? refresh(); throw error }
    }

    func cancel(_ draft: PendingSubmission) throws {
        let path = draft.recordingPath
        draft.state = "canceled"
        draft.recordingPath = nil
        draft.requestData = nil
        draft.responseData = nil
        try save()
        if let path { try? FileManager.default.removeItem(atPath: path) }
        photoStore.removeAll(for: draft.id)
    }

    @discardableResult
    func commit(_ result: InterpretResult, submission: PendingSubmission) throws -> [UUID] {
        try result.validate()
        if submission.state == "completed" { return [] }
        guard submission.state != "canceled" else { throw DiaryError.canceled }
        guard ["create", "update", "batch"].contains(result.action) else { throw DiaryError.invalidFood }
        let batch = result.action == "batch" ? try prepareBatchEdits(result, submission: submission) : []
        var before: [LogSnapshot] = []
        var changed: [MealLog] = []
        var deleted = Set<UUID>()
        do {
            if result.action == "create" || result.action == "batch" {
                guard submission.targetID == nil else { throw DiaryError.missingTarget }
                for proposed in result.logs {
                    let log = try MealLog(submissionID: submission.id, proposed: proposed, transcript: submission.text, capturedAt: submission.capturedAt, timeZone: submission.capturedTimeZone)
                    context.insert(log)
                    changed.append(log)
                }
                for (target, revised) in batch {
                    before.append(snapshot(target))
                    if let revised {
                        try target.replace(with: revised)
                        changed.append(target)
                    } else {
                        deleted.insert(target.id)
                        context.delete(target)
                    }
                }
            } else {
                guard let targetID = result.targetLogID.flatMap(UUID.init(uuidString:)),
                      let target = log(targetID), result.expectedRevision == target.revision,
                      submission.targetID == nil || submission.targetID == targetID,
                      submission.targetRevision == nil || submission.targetRevision == target.revision else { throw DiaryError.staleCorrection }
                if submission.targetID == nil {
                    guard let data = submission.requestData,
                          let request = try? JSONDecoder().decode(InterpretRequest.self, from: data),
                          request.recentLogs.contains(where: { $0.id == result.targetLogID && $0.revision == result.expectedRevision }) else { throw DiaryError.missingTarget }
                }
                before = [snapshot(target)]
                if let foodIndex = submission.targetFoodIndex {
                    try target.replace(with: Self.replacingFood(at: foodIndex, in: target.proposal, with: result.logs[0]))
                } else {
                    try target.replace(with: result.logs[0])
                }
                changed = [target]
            }
            submission.responseData = try JSONEncoder().encode(result)
            submission.state = "completed"
            submission.errorMessage = nil
            submission.requestData = nil
            try context.save()
        } catch {
            context.rollback()
            try? refresh()
            throw error
        }
        var summary: [String] = []
        if !result.logs.isEmpty && result.action != "update" { summary.append("\(result.logs.count) added") }
        if before.count > deleted.count { summary.append("\(before.count - deleted.count) updated") }
        if !deleted.isEmpty { summary.append("\(deleted.count) removed") }
        let label = if result.action != "batch" || (result.logs.count == 1 && batch.isEmpty) {
            result.action == "update" ? (submission.targetFoodIndex == nil ? "Meal updated" : "Food updated") : "Meal logged"
        } else { summary.joined(separator: " · ") }
        undoAction = DiaryUndo(label: label, before: before, after: Dictionary(uniqueKeysWithValues: changed.map { ($0.id, $0.revision) }), deletedIDs: deleted)
        let ids = changed.map(\.id)
        try refresh()
        photoStore.removeAll(for: submission.id)
        if let path = submission.recordingPath { try? FileManager.default.removeItem(atPath: path); submission.recordingPath = nil; try? save() }
        return ids
    }

    /// Splices a food edit into the meal: every other food, the date and earlier notes stay as logged.
    static func replacingFood(at index: Int, in original: ProposedLog, with revision: ProposedLog) throws -> ProposedLog {
        guard original.foods.indices.contains(index), !revision.foods.isEmpty,
              original.foods.count - 1 + revision.foods.count <= 40 else { throw DiaryError.staleCorrection }
        var revised = original
        revised.foods.replaceSubrange(index...index, with: revision.foods)
        let title = revision.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty { revised.title = String(title.prefix(200)) }
        for note in revision.assumptions where !revised.assumptions.contains(note) { revised.assumptions.append(note) }
        revised.assumptions = Array(revised.assumptions.suffix(20))
        try revised.validate()
        return revised
    }

    private func prepareBatchEdits(_ result: InterpretResult, submission: PendingSubmission) throws -> [(MealLog, ProposedLog?)] {
        guard result.schemaVersion == 2, submission.targetID == nil, let edits = result.edits,
              let data = submission.requestData,
              let request = try? JSONDecoder().decode(InterpretRequest.self, from: data),
              let editContext = request.editContext, request.text == submission.text else { throw DiaryError.invalidFood }
        let targets = Set(edits.map(\.mealID))
        guard editContext.groups.allSatisfy({ group in
            !group.truncated && group.matches.count == 1 && group.matches.allSatisfy { targets.contains($0.id) }
        }), edits.isEmpty || editContext.phase == .resolved else { throw DiaryError.missingTarget }
        let offered = editContext.groups.flatMap(\.matches)
        return try edits.map { edit in
            guard let candidate = offered.first(where: { $0.id == edit.mealID && $0.revision == edit.revision }),
                  let meal = log(edit.mealID), meal.revision == candidate.revision,
                  DiaryEditCandidate(meal, foods: meal.foods) == candidate else { throw DiaryError.staleCorrection }
            return (meal, try edit.apply(to: meal.proposal))
        }
    }

    /// Foods with no optional nutrients at all, newest meals first.
    func foodsMissingNutrients() -> [BackfillTarget] {
        logs.reversed().flatMap { log in
            log.foods.enumerated().compactMap { index, food in
                BackfillTarget.needsNutrients(food) ? BackfillTarget(mealID: log.id, index: index, mealTitle: log.title, food: food) : nil
            }
        }
    }

    /// Writes estimated nutrients into foods that do not know them yet. Calories, macros,
    /// names and portions stay as logged, and a nutrient a food already knows is never
    /// replaced. A food that changed since it was read is skipped. The revision is left
    /// alone so an open correction or undo still applies. Returns how many foods changed.
    @discardableResult
    func fillNutrients(_ estimates: [(BackfillTarget, [OptionalNutrient: Double])]) throws -> Int {
        var updated: [UUID: [FoodComponent]] = [:]
        var changed = 0
        for (target, values) in estimates {
            guard let meal = log(target.mealID) else { continue }
            var foods = updated[meal.id] ?? meal.foods
            guard foods.indices.contains(target.index), foods[target.index] == target.food else { continue }
            var nutrition = foods[target.index].nutrition
            for (nutrient, value) in values where nutrition[nutrient] == nil && value.isFinite && value >= 0 && value <= 100_000 {
                nutrition[nutrient] = value
            }
            guard nutrition != foods[target.index].nutrition else { continue }
            foods[target.index].nutrition = nutrition
            updated[meal.id] = foods
            changed += 1
        }
        guard !updated.isEmpty else { return 0 }
        do {
            for (id, foods) in updated {
                guard let meal = log(id) else { continue }
                try ProposedLog(date: meal.dateKey, title: meal.title, foods: foods, assumptions: meal.assumptions).validate()
                meal.foodsData = try JSONEncoder().encode(foods)
            }
            try context.save()
        } catch {
            context.rollback()
            try? refresh()
            throw error
        }
        try refresh()
        return changed
    }

    func addManual(_ proposed: ProposedLog) throws {
        try proposed.validate()
        let draft = try beginSubmission(date: proposed.date)
        draft.text = proposed.title
        _ = try commit(InterpretResult(action: "create", logs: [proposed]), submission: draft)
    }

    func edit(_ meal: MealLog, proposed: ProposedLog) throws {
        let before = snapshot(meal)
        do { try meal.replace(with: proposed); try context.save() } catch { context.rollback(); try? refresh(); throw error }
        undoAction = DiaryUndo(label: "Meal updated", before: [before], after: [meal.id: meal.revision], deletedIDs: [])
        try refresh()
    }

    func delete(_ meal: MealLog) throws {
        let before = snapshot(meal)
        let id = meal.id
        context.delete(meal)
        try save()
        undoAction = DiaryUndo(label: "Meal deleted", before: [before], after: [:], deletedIDs: [id])
    }

    func undo() throws {
        guard let action = undoAction else { return }
        for (id, revision) in action.after where log(id)?.revision != revision { throw DiaryError.noUndo }
        for id in action.deletedIDs where log(id) != nil { throw DiaryError.noUndo }
        do {
            for (id, _) in action.after where !action.before.contains(where: { $0.id == id }) {
                if let meal = log(id) { context.delete(meal) }
            }
            for before in action.before {
                if let meal = log(before.id) {
                    try meal.replace(with: before.proposed)
                    meal.transcript = before.transcript
                    meal.consumedAt = before.consumedAt
                } else {
                    let meal = try MealLog(id: before.id, submissionID: before.submissionID, proposed: before.proposed, transcript: before.transcript, capturedAt: before.consumedAt, timeZone: before.timeZone)
                    meal.revision = before.revision + 1
                    context.insert(meal)
                }
            }
            try context.save()
        } catch { context.rollback(); try? refresh(); throw error }
        undoAction = nil
        try refresh()
    }

    func setGoal(_ nutrition: Nutrition, date: String = DiaryCalendar.key(Date())) throws {
        guard nutrition.isValid, nutrition.calories > 0, DiaryCalendar.date(date) != nil else { throw DiaryError.invalidGoal }
        let existing = goals.filter { $0.effectiveFrom == date }
        existing.forEach { context.delete($0) }
        context.insert(NutritionGoal(effectiveFrom: date, nutrition: nutrition))
        try save()
    }

    /// Makes one target cover every diary day, past and future: replaces the whole target
    /// history with a single entry starting on the earliest logged (or targeted) day.
    func setGoalForAllDays(_ nutrition: Nutrition, today: String = DiaryCalendar.key(Date())) throws {
        guard nutrition.isValid, nutrition.calories > 0, DiaryCalendar.date(today) != nil else { throw DiaryError.invalidGoal }
        let start = ([today] + logs.map(\.dateKey) + goals.map(\.effectiveFrom)).min() ?? today
        goals.forEach { context.delete($0) }
        context.insert(NutritionGoal(effectiveFrom: start, nutrition: nutrition))
        try save()
    }

    func exportData() throws -> URL {
        struct Backup: Encodable {
            var schemaVersion = 1
            var exportedAt = Date()
            var meals: [LogSnapshot]
            var goals: [GoalBackup]
            var profile: ProfileBackup
        }
        struct GoalBackup: Encodable { var effectiveFrom: String; var nutrition: Nutrition }
        struct ProfileBackup: Encodable {
            var age: Int; var heightCM: Double; var weightKG: Double
            var formulaSex: String; var activity: String; var goalType: String; var units: String
            var macroMode: String; var proteinPercent: Int; var fatPercent: Int; var carbsPercent: Int
        }
        let backup = Backup(meals: logs.map(snapshot), goals: goals.map { GoalBackup(effectiveFrom: $0.effectiveFrom, nutrition: $0.nutrition) }, profile: ProfileBackup(age: profile.age, heightCM: profile.heightCM, weightKG: profile.weightKG, formulaSex: profile.formulaSex, activity: profile.activity, goalType: profile.goalType, units: profile.units, macroMode: profile.macroMode, proteinPercent: profile.proteinPercent, fatPercent: profile.fatPercent, carbsPercent: profile.carbsPercent))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Macro-\(DiaryCalendar.key(Date())).json")
        try encoder.encode(backup).write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }

    /// Imports meal snapshots only. Existing meals, goals, profile, and drafts are preserved.
    @discardableResult
    func importHistory(_ data: Data, refreshExisting: Bool = false) throws -> Int {
        struct History: Decodable { var schemaVersion: Int; var meals: [LogSnapshot] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let history = try decoder.decode(History.self, from: data)
        guard history.schemaVersion == 1, history.meals.count <= 10_000,
              Set(history.meals.map(\.id)).count == history.meals.count else { throw DiaryError.invalidFood }
        // Validate the entire batch before any inserts, including entries already imported.
        for meal in history.meals {
            try meal.proposed.validate()
            guard TimeZone(identifier: meal.timeZone) != nil, meal.revision >= 0,
                  meal.consumedAt.timeIntervalSince1970.isFinite else { throw DiaryError.invalidFood }
        }
        let existingByID = Dictionary(uniqueKeysWithValues: logs.map { ($0.id, $0) })
        let incoming = history.meals.filter { existingByID[$0.id] == nil }
        let existingHistory = history.meals.compactMap { meal -> (MealLog, LogSnapshot)? in
            guard let existing = existingByID[meal.id] else { return nil }
            return (existing, meal)
        }
        if refreshExisting {
            let sourceMarker = "Imported from Personal Health Tracker — Diet & Workouts"
            guard existingHistory.count == history.meals.filter({ existingByID[$0.id] != nil }).count,
                  existingHistory.allSatisfy({ $0.0.assumptions.contains(where: { $0.hasPrefix(sourceMarker) }) }) else {
                throw DiaryError.invalidFood
            }
        }
        let updates = refreshExisting ? existingHistory.filter { existing, meal in
            existing.proposal != meal.proposed || existing.transcript != meal.transcript
                || existing.consumedAt != meal.consumedAt || existing.capturedTimeZone != meal.timeZone
        } : []
        do {
            for meal in incoming {
                let log = try MealLog(id: meal.id, submissionID: meal.submissionID, proposed: meal.proposed,
                                      transcript: meal.transcript, capturedAt: meal.consumedAt, timeZone: meal.timeZone)
                log.consumedAt = meal.consumedAt
                log.revision = meal.revision
                context.insert(log)
            }
            for (existing, meal) in updates {
                try existing.replace(with: meal.proposed)
                existing.submissionID = meal.submissionID
                existing.capturedTimeZone = meal.timeZone
                existing.consumedAt = meal.consumedAt
                existing.transcript = meal.transcript
            }
            try context.save()
        } catch {
            context.rollback()
            try? refresh()
            throw error
        }
        try refresh()
        if !incoming.isEmpty || !updates.isEmpty { undoAction = nil }
        return incoming.count + updates.count
    }

    /// Copies today's effective target back to selected diary dates in one save.
    @discardableResult
    func applyCurrentGoal(to dates: [String]) throws -> Int {
        guard let currentGoal = goal(on: DiaryCalendar.key(Date())) else { throw DiaryError.invalidGoal }
        guard dates.allSatisfy({ DiaryCalendar.date($0) != nil }) else { throw DiaryError.invalidGoal }
        let targetDates = Set(dates).subtracting([currentGoal.effectiveFrom])
        let changedDates = targetDates.filter { goal(on: $0)?.nutrition != currentGoal.nutrition }
        guard !changedDates.isEmpty else { return 0 }
        do {
            for date in changedDates {
                goals.filter { $0.effectiveFrom == date }.forEach { context.delete($0) }
                context.insert(NutritionGoal(effectiveFrom: date, nutrition: currentGoal.nutrition))
            }
            try context.save()
        } catch {
            context.rollback()
            try? refresh()
            throw error
        }
        try refresh()
        return changedDates.count
    }

    func clearData() throws {
        var recordingPaths: [String] = []
        var submissionIDs: [UUID] = []
        for record in logs { context.delete(record) }
        for record in goals { context.delete(record) }
        for record in try context.fetch(FetchDescriptor<PendingSubmission>()) {
            submissionIDs.append(record.id)
            if let path = record.recordingPath { recordingPaths.append(path) }
            context.delete(record)
        }
        try save()
        for path in recordingPaths { try? FileManager.default.removeItem(atPath: path) }
        for id in submissionIDs { photoStore.removeAll(for: id) }
        undoAction = nil
    }

    private func snapshot(_ log: MealLog) -> LogSnapshot {
        LogSnapshot(id: log.id, submissionID: log.submissionID, proposed: log.proposal, transcript: log.transcript, consumedAt: log.consumedAt, timeZone: log.capturedTimeZone, revision: log.revision)
    }
}
