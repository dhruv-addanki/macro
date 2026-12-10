import Foundation
import Testing
@testable import Macro

private let today = "2026-11-30"
private let monday = "2026-11-23"
private let yesterday = "2026-11-29"

private func food(_ name: String, calories: Double) -> FoodComponent {
    FoodComponent(name: name, portion: "1 serving", nutrition: Nutrition(calories: calories, proteinG: 10, fatG: 4, carbsG: 30, sodiumMg: 120))
}

private func log(_ title: String, on date: String, foods: [FoodComponent]) -> ProposedLog {
    ProposedLog(date: date, title: title, foods: foods, assumptions: [])
}

@MainActor struct DiaryBatchTests {
    @Test func editsSetAndScaleAnyStoredNutrient() throws {
        let original = FoodComponent(name: "Spinach", portion: "1 cup", nutrition: Nutrition(calories: 7, proteinG: 1, fatG: 0, carbsG: 1, other: [.ironMg: 0.8]))
        let set = try #require(try DiaryFoodChange(kind: .setNutrient, index: 0, nutrient: .potassiumMg, value: 167).apply(to: original))
        #expect(set.nutrition.potassiumMg == 167)
        #expect(set.nutrition.ironMg == 0.8)
        #expect(set.source == "user_reported")
        let scaled = try #require(try DiaryFoodChange(kind: .scale, index: 0, portion: "2 cups", scale: 2).apply(to: set))
        #expect(scaled.nutrition.potassiumMg == 334)
        #expect(scaled.nutrition.ironMg == 1.6)
        #expect(scaled.nutrition.vitaminKMcg == nil)
    }

    @Test func compoundVoicePromptAddsEditsAndUndoesOneBatch() async throws {
        let store = try LocalStore(inMemory: true)
        let soup = food("Soup", calories: 175)
        let pasta = food("Pasta", calories: 500)
        try store.addManual(log("Pasta", on: monday, foods: [pasta]))
        try store.addManual(log("Sandwich and soup", on: yesterday, foods: [food("Sandwich", calories: 400), soup]))
        let ai = BatchTestAI()
        let logging = controller(store, ai)
        logging.begin(date: today)
        let draft = try #require(logging.draft)
        let recording = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: recording) }
        try Data([1]).write(to: recording)
        draft.recordingPath = recording.path
        logging.transcribeRecording()
        try await finish(logging)
        #expect(logging.text.contains("log a banana"))
        #expect(await ai.requests.isEmpty)
        logging.send()
        try await finish(logging)
        #expect(logging.errorMessage == nil)
        let requests = await ai.requests
        #expect(requests.count == 2)
        #expect(requests.first?.editContext?.groups.isEmpty == true)
        #expect(requests.last?.editContext?.groups.map { $0.matches.first?.date } == [yesterday, monday])
        #expect(requests.first?.requestID != requests.last?.requestID)
        #expect(store.entries(on: yesterday).first?.foods == [soup])
        let scaled = try #require(store.entries(on: monday).first?.foods.first)
        #expect(scaled.nutrition == Nutrition(calories: 250, proteinG: 5, fatG: 2, carbsG: 15, sodiumMg: 60))
        #expect(scaled.nutrition.sugarG == nil)
        #expect(store.entries(on: today).count == 1)
        #expect(store.undoAction?.label == "1 added · 2 updated")
        #expect(try store.commit(batch(logs: [log("Banana", on: today, foods: [food("Banana", calories: 105)])]), submission: draft).isEmpty)
        try store.undo()
        #expect(store.entries(on: today).isEmpty)
        #expect(store.entries(on: monday).first?.foods == [pasta])
        #expect(store.entries(on: yesterday).first?.foods.map(\.name) == ["Sandwich", "Soup"])
    }

    @Test func multipleEditsUseOriginalIndicesAndRemovingLastFoodIsUndoable() throws {
        let store = try LocalStore(inMemory: true)
        try store.addManual(log("Lunch", on: yesterday, foods: [food("Sandwich", calories: 400), food("Soup", calories: 175)]))
        try store.addManual(log("Pasta", on: monday, foods: [food("Pasta", calories: 500)]))
        let lunch = try #require(store.entries(on: yesterday).first)
        let pasta = try #require(store.entries(on: monday).first)
        let pastaID = pasta.id
        let draft = try resolvedDraft(store)
        let edits = [patch(lunch, [.init(kind: .remove, index: 0), .init(kind: .setNutrient, index: 1, nutrient: .calories, value: 100)]),
                     patch(pasta, [.init(kind: .remove, index: 0)])]
        _ = try store.commit(batch(edits: edits), submission: draft)
        #expect(store.entries(on: monday).isEmpty)
        #expect(lunch.foods.map(\.name) == ["Soup"])
        #expect(lunch.nutrition.calories == 100)
        #expect(lunch.nutrition.proteinG == 10)
        try store.undo()
        #expect(store.entries(on: monday).first?.id == pastaID)
        #expect(store.entries(on: yesterday).first?.foods.count == 2)
    }

    @Test func staleOrInvalidPatchDoesNotApplyAnyPartOfTheBatch() throws {
        let store = try LocalStore(inMemory: true)
        try store.addManual(log("Lunch", on: yesterday, foods: [food("Sandwich", calories: 400), food("Soup", calories: 175)]))
        try store.addManual(log("Pasta", on: monday, foods: [food("Pasta", calories: 500)]))
        let lunch = try #require(store.entries(on: yesterday).first)
        let pasta = try #require(store.entries(on: monday).first)
        let draft = try resolvedDraft(store)
        let new = log("Banana", on: today, foods: [food("Banana", calories: 105)])
        let edit = patch(lunch, [.init(kind: .remove, index: 0)])
        #expect(throws: DiaryError.invalidFood) {
            try store.commit(batch(logs: [new], edits: [edit, patch(pasta, [.init(kind: .remove, index: 8)])]), submission: draft)
        }
        let earlier = patch(pasta, [.init(kind: .remove, index: 0)])
        try store.edit(pasta, proposed: log("Updated pasta", on: monday, foods: [food("Pasta", calories: 450)]))
        #expect(throws: DiaryError.staleCorrection) {
            try store.commit(batch(logs: [new], edits: [edit, earlier]), submission: draft)
        }
        #expect(store.entries(on: today).isEmpty)
        #expect(lunch.foods.count == 2)
        #expect(pasta.nutrition.calories == 450)
    }

    @Test func clarificationHoldsAdditionsAndSurvivesDraftReopen() async throws {
        let store = try LocalStore(inMemory: true)
        try store.addManual(log("Sandwich", on: yesterday, foods: [food("Sandwich", calories: 400)]))
        try store.addManual(log("Sandwich", on: monday, foods: [food("Sandwich", calories: 350)]))
        let ai = BatchTestAI(clarify: true)
        let logging = controller(store, ai)
        logging.begin(date: today)
        logging.text = "Log a banana and remove my sandwich."
        logging.send()
        try await finish(logging)
        #expect(logging.question == "Which date was the sandwich?")
        #expect(!logging.canSend)
        #expect(store.logs.count == 2)
        logging.text += " Yesterday's sandwich."
        logging.keepDraft()
        let reopened = controller(store, ai)
        reopened.resume(try #require(store.drafts.first))
        #expect(reopened.question == "Which date was the sandwich?")
        #expect(reopened.canSend)
        reopened.send()
        try await finish(reopened)
        #expect(reopened.errorMessage == nil)
        #expect(store.entries(on: yesterday).isEmpty)
        #expect(store.entries(on: monday).count == 1)
        #expect(store.entries(on: today).count == 1)
        #expect(await ai.requests.last?.editContext?.question == "Which date was the sandwich?")
    }

    private func controller(_ store: LocalStore, _ ai: BatchTestAI) -> LoggingController {
        let config = AppConfiguration()
        config.url = "http://127.0.0.1:4001"
        config.token = "unit-test-token-long-enough"
        return LoggingController(store: store, configuration: config, ai: ai)
    }

    private func finish(_ logging: LoggingController) async throws {
        for _ in 0..<200 {
            if !logging.busy { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("Diary batch did not finish")
    }

    private func resolvedDraft(_ store: LocalStore) throws -> PendingSubmission {
        let draft = try store.beginSubmission(date: today)
        draft.text = "Change my sandwich and pasta, and log a banana."
        let lookup = store.diaryEditContext(for: [query("Sandwich", on: yesterday), query("Pasta", on: monday)], question: nil)
        draft.requestData = try JSONEncoder().encode(InterpretRequest(requestID: UUID().uuidString, text: draft.text,
            selectedDate: today, captureDate: today, capturedAt: "2026-11-30T12:00:00Z", timeZone: "UTC", target: nil,
            recentLogs: [], previousQuestion: nil, history: .initial, editContext: lookup))
        try store.save()
        return draft
    }

    private func patch(_ meal: MealLog, _ changes: [DiaryFoodChange]) -> DiaryMealEdit {
        DiaryMealEdit(mealID: meal.id, revision: meal.revision, deleteMeal: false, changes: changes)
    }
}

private func query(_ search: String, on date: String?) -> DiaryEditQuery {
    DiaryEditQuery(search: search, date: date, latest: false)
}

private func batch(logs: [ProposedLog] = [], edits: [DiaryMealEdit] = []) -> InterpretResult {
    InterpretResult(schemaVersion: 2, action: "batch", logs: logs, edits: edits)
}

private actor BatchTestAI: MealAI {
    nonisolated let supportsDiaryEdits = true
    let clarify: Bool
    var requests: [InterpretRequest] = []
    init(clarify: Bool = false) { self.clarify = clarify }

    func interpret(_ input: InterpretRequest, configuration: ProxyConfiguration) async throws -> InterpretResult {
        requests.append(input)
        let editContext = try #require(input.editContext)
        if editContext.phase == .initial {
            let queries = clarify ? [query("Sandwich", on: editContext.question == nil ? nil : yesterday)]
                : [query("Sandwich", on: yesterday), query("Pasta", on: monday)]
            return InterpretResult(schemaVersion: 2, action: "lookup_history", logs: [], editQueries: queries, edits: [])
        }
        if editContext.groups.contains(where: { $0.matches.count != 1 }) {
            return InterpretResult(schemaVersion: 2, action: "clarify", logs: [], question: "Which date was the sandwich?", edits: [])
        }
        let edits = editContext.groups.compactMap { group -> DiaryMealEdit? in
            guard let match = group.matches.first else { return nil }
            let change = match.date == monday ? DiaryFoodChange(kind: .scale, index: 0, portion: "half a serving", scale: 0.5)
                : DiaryFoodChange(kind: .remove, index: 0)
            return DiaryMealEdit(mealID: match.id, revision: match.revision, deleteMeal: false, changes: [change])
        }
        return batch(logs: [log("Banana", on: input.selectedDate, foods: [food("Banana", calories: 105)])], edits: edits)
    }

    func transcribe(_ file: URL, id: UUID, configuration: ProxyConfiguration) async throws -> String {
        "Please log a banana and remove yesterday's sandwich. Change Monday's pasta to half a serving."
    }
}
