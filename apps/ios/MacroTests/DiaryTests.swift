import Foundation
import AVFAudio
import Testing
@testable import Macro

@MainActor
struct DiaryTests {
    @Test func hostedConnectionsRequireHTTPS() throws {
        #expect(try AppConfiguration.validatedURL("https://example.com").scheme == "https")
        #expect(try AppConfiguration.validatedURL("http://192.168.1.2:4001").scheme == "http")
        for url in ["http://example.com", "http://10.1.1.1.example.com", "http://010.0.0.1", "http://+10.0.0.1", "https://user:password@example.com", "https://example.com?token=secret"] {
            #expect(throws: AIError.self) { try AppConfiguration.validatedURL(url) }
        }
    }

    @Test func apiCredentialUsesKeychainAndIsScopedToTheServer() throws {
        let account = "https://\(UUID().uuidString).example.com"
        defer { APICredentialStore.remove(for: account) }
        #expect(try APICredentialStore.load(for: account) == nil)
        try APICredentialStore.save("first-test-credential", for: account)
        #expect(try APICredentialStore.load(for: account) == "first-test-credential")
        #expect(try APICredentialStore.load(for: account + "/other") == nil)
        try APICredentialStore.save("replacement-test-credential", for: account)
        #expect(try APICredentialStore.load(for: account) == "replacement-test-credential")
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["MACRO_TEST_HOSTED_API"] == "1"))
    func hostedAPIConnectionFromNativeClient() async throws {
        let config = try AppConfiguration().snapshot()
        #expect(config.baseURL.scheme == "https")
        let status = try await AIClient().status(configuration: config)
        #expect(status.ok && status.openaiConfigured)
        #expect(status.service == "macro-voice")
    }

    func proposal(date: String = "2026-10-22", calories: Double = 400) -> ProposedLog {
        ProposedLog(date: date, title: "Lunch", foods: [FoodComponent(name: "Rice bowl", portion: "1 bowl", nutrition: Nutrition(calories: calories, proteinG: 20, fatG: 12, carbsG: 53))], assumptions: [])
    }

    @Test func totalsDoNotInventUnknownNutrients() {
        let total = Nutrition.total([Nutrition(calories: 100, proteinG: 10, sugarG: 2), Nutrition(calories: 200, proteinG: 15)])
        #expect(total.calories == 300)
        #expect(total.proteinG == 25)
        #expect(total.sugarG == nil)
        #expect(total.fiberG == nil)
    }

    @Test func datesRejectInvalidDaysAndPreserveCaptureTimezone() {
        #expect(DiaryCalendar.date("2026-02-30") == nil)
        #expect(DiaryCalendar.shifted("2026-03-08", days: 1) == "2026-03-09")
        let instant = ISO8601DateFormatter().date(from: "2026-10-23T02:30:00Z")!
        #expect(DiaryCalendar.key(instant, timeZone: TimeZone(identifier: "America/New_York")!) == "2026-10-22")
    }

    @Test func formulaAndManualGoalHistory() throws {
        let goal = try NutritionCalculator.goal(age: 29, heightCM: 178, weightKG: 82, sex: "male", activity: .lowActive, goalType: "maintain")
        #expect(goal.calories == 2975)
        let store = try LocalStore(inMemory: true)
        try store.setGoal(goal, date: "2026-10-22")
        let fixed = NutritionCalculator.macroTargets(calories: 3000, weightKG: 75, activity: .active)
        try store.setGoal(fixed, date: "2026-10-23")
        #expect(store.goal(on: "2026-10-22")?.calories == 2975)
        #expect(store.goal(on: "2026-10-23")?.nutrition == fixed)
        #expect(store.goal(on: "2026-10-24")?.calories == 3000)
        #expect(store.goal(on: "2026-10-21") == nil)
    }

    @Test func oneTargetCanCoverEveryPastDay() throws {
        let store = try LocalStore(inMemory: true)
        try store.setGoal(Nutrition(calories: 2200, proteinG: 138, fatG: 73, carbsG: 248), date: "2026-11-01")
        try store.setGoal(Nutrition(calories: 2600, proteinG: 150, fatG: 80, carbsG: 300), date: "2026-11-20")
        try store.setGoal(Nutrition(calories: 2800, proteinG: 160, fatG: 90, carbsG: 320), date: "2026-12-20")
        let current = MacroSplit.standard.nutrition(calories: 3000)
        try store.setGoalForAllDays(current, today: "2026-12-10")
        #expect(store.goals.count == 1)
        for day in ["2026-11-01", "2026-11-19", "2026-12-10", "2026-12-25"] {
            #expect(store.goal(on: day)?.nutrition == current)
        }
        #expect(current.calories == 3000 && current.proteinG == 150)
        #expect(throws: DiaryError.self) { try store.setGoalForAllDays(Nutrition(calories: 0)) }
    }

    @Test func maintenanceMatchesOfficialCalculatorAcrossActivityLevels() throws {
        for (sex, age, height, weight, expected) in [
            ("female", 22, 165.0, 63.0, [2112.21, 2275.37, 2412.55, 2645.44]),
            ("male", 29, 178.0, 82.0, [2752.20, 2969.88, 3155.93, 3513.65])
        ] {
            for (activity, reference) in zip(NutritionCalculator.Activity.allCases, expected) {
                let estimate = try NutritionCalculator.maintenanceCalories(age: age, heightCM: height, weightKG: weight, sex: sex, activity: activity)
                #expect(abs(estimate - reference) < 0.01)
            }
        }
        #expect(NutritionCalculator.Activity(rawValue: "high") == .active)
    }

    @Test func goalAdjustmentsAndMacroBounds() throws {
        func goal(_ mode: String) throws -> Nutrition {
            try NutritionCalculator.goal(age: 22, heightCM: 165, weightKG: 63, sex: "female", activity: .lowActive, goalType: mode)
        }
        #expect(try goal("maintain").calories == 2275)
        #expect(try goal("lose").calories == 2050)
        #expect(try goal("gain").calories == 2400)
        #expect(throws: NutritionCalculator.EstimateError.self) {
            try NutritionCalculator.goal(age: 18, heightCM: 165, weightKG: 63, sex: "female", activity: .inactive, goalType: "maintain")
        }
        #expect(throws: NutritionCalculator.EstimateError.self) {
            try NutritionCalculator.goal(age: 22, heightCM: 165, weightKG: 49, sex: "female", activity: .inactive, goalType: "lose")
        }
        #expect(throws: NutritionCalculator.EstimateError.self) {
            try NutritionCalculator.goal(age: 90, heightCM: 145, weightKG: 45, sex: "female", activity: .inactive, goalType: "lose")
        }

        let fixed = NutritionCalculator.macroTargets(calories: 3000, weightKG: 75, activity: .active)
        #expect(fixed == Nutrition(calories: 3000, proteinG: 120, fatG: 100, carbsG: 405))
        let noWeight = NutritionCalculator.macroTargets(calories: 3000, weightKG: 0, activity: .inactive)
        #expect(noWeight == Nutrition(calories: 3000, proteinG: 150, fatG: 100, carbsG: 375))
        let proteinCapped = NutritionCalculator.macroTargets(calories: 1200, weightKG: 125, activity: .active)
        #expect(abs(proteinCapped.calories - (4 * proteinCapped.proteinG + 9 * proteinCapped.fatG + 4 * proteinCapped.carbsG)) < 0.01)
        #expect(abs(proteinCapped.proteinG * 4 / 1200 - 0.35) < 0.0001)
        #expect(abs(proteinCapped.fatG * 9 / 1200 - 0.20) < 0.0001)
        #expect(abs(proteinCapped.carbsG * 4 / 1200 - 0.45) < 0.0001)
    }

    @Test func manualSplitUsesFourNineFourCaloriesPerGram() throws {
        // 3000 kcal at 20% protein, 25% fat, 55% carbs.
        let split = MacroSplit(protein: 20, fat: 25, carbs: 55)
        #expect(split == .standard)
        #expect(split.isComplete)
        let goal = split.nutrition(calories: 3000)
        #expect(goal.calories == 3000)
        #expect(abs(goal.proteinG - 150) < 0.0001)      // 600 kcal / 4
        #expect(abs(goal.fatG - 750.0 / 9) < 0.0001)    // 750 kcal / 9 = 83.3 g
        #expect(abs(goal.carbsG - 412.5) < 0.0001)      // 1650 kcal / 4
        #expect(abs(goal.proteinG * 4 + goal.fatG * 9 + goal.carbsG * 4 - 3000) < 0.0001)
        // Same split follows a new calorie target.
        #expect(abs(split.nutrition(calories: 2000).proteinG - 100) < 0.0001)
    }

    @Test func manualSplitMustTotalOneHundredPercent() {
        #expect(!MacroSplit(protein: 20, fat: 25, carbs: 50).isComplete)
        #expect(!MacroSplit(protein: 30, fat: 25, carbs: 55).isComplete)
        #expect(!MacroSplit(protein: -5, fat: 50, carbs: 55).isComplete)
        #expect(MacroSplit(protein: 0, fat: 0, carbs: 100).isComplete)
        // An incomplete saved split falls back to the 20/25/55 default.
        let profile = UserProfile()
        #expect(!profile.usesManualSplit)
        profile.manualSplit = MacroSplit(protein: 10, fat: 10, carbs: 10)
        #expect(profile.manualSplit == .standard)
        profile.manualSplit = MacroSplit(protein: 30, fat: 30, carbs: 40)
        #expect(profile.manualSplit == MacroSplit(protein: 30, fat: 30, carbs: 40))
    }

    @Test func gramTargetsConvertBackToWholePercentSplit() throws {
        let fromGrams = try #require(MacroSplit(of: Nutrition(calories: 3000, proteinG: 150, fatG: 83.3, carbsG: 412.5)))
        #expect(fromGrams == .standard)
        let auto = NutritionCalculator.macroTargets(calories: 3000, weightKG: 75, activity: .active)
        let autoSplit = try #require(MacroSplit(of: auto))
        #expect(autoSplit == MacroSplit(protein: 16, fat: 30, carbs: 54))
        #expect(autoSplit.isComplete)
        #expect(MacroSplit(of: Nutrition(calories: 100)) == nil)
    }

    @Test func autoSplitFollowsGoalAndManualSplitOverridesIt() throws {
        let maintain = NutritionCalculator.macroTargets(calories: 2500, weightKG: 80, activity: .active, goalType: "maintain")
        let lose = NutritionCalculator.macroTargets(calories: 2500, weightKG: 80, activity: .active, goalType: "lose")
        #expect(abs(maintain.proteinG - 128) < 0.0001)  // 1.6 g/kg
        #expect(abs(lose.proteinG - 160) < 0.0001)      // 2.0 g/kg while losing
        #expect(abs(lose.proteinG * 4 + lose.fatG * 9 + lose.carbsG * 4 - 2500) < 0.0001)

        let auto = try NutritionCalculator.goal(age: 29, heightCM: 178, weightKG: 82, sex: "male", activity: .lowActive, goalType: "maintain")
        let manual = try NutritionCalculator.goal(age: 29, heightCM: 178, weightKG: 82, sex: "male", activity: .lowActive, goalType: "maintain", split: .standard)
        #expect(manual.calories == auto.calories)
        #expect(manual == MacroSplit.standard.nutrition(calories: auto.calories))
        // An incomplete split is ignored rather than saving targets that miss the calorie goal.
        let ignored = try NutritionCalculator.goal(age: 29, heightCM: 178, weightKG: 82, sex: "male", activity: .lowActive, goalType: "maintain", split: MacroSplit(protein: 50, fat: 50, carbs: 50))
        #expect(ignored == auto)
    }

    @Test func repeatedSubmissionCannotDuplicateMeals() throws {
        let store = try LocalStore(inMemory: true)
        let draft = try store.beginSubmission(date: "2026-10-22")
        let response = InterpretResult(action: "create", logs: [proposal()])
        try store.commit(response, submission: draft)
        try store.commit(response, submission: draft)
        #expect(store.logs.count == 1)
        #expect(store.totals(on: "2026-10-22").calories == 400)
    }

    @Test func correctionUpdatesOriginalAndUndoRestoresIt() throws {
        let store = try LocalStore(inMemory: true)
        try store.addManual(proposal())
        let originalID = store.logs[0].id
        let draft = try store.beginSubmission(date: "2026-10-22", target: store.logs[0])
        let response = InterpretResult(action: "update", logs: [proposal(calories: 200)], targetLogID: originalID.uuidString, expectedRevision: 0)
        try store.commit(response, submission: draft)
        #expect(store.logs.count == 1)
        #expect(store.logs[0].id == originalID)
        #expect(store.logs[0].nutrition.calories == 200)
        try store.undo()
        #expect(store.logs[0].nutrition.calories == 400)
        #expect(store.logs[0].revision == 2)
    }

    @Test func staleCorrectionAndCanceledResponseCannotWrite() throws {
        let store = try LocalStore(inMemory: true)
        try store.addManual(proposal())
        let meal = store.logs[0]
        let draft = try store.beginSubmission(date: meal.dateKey, target: meal)
        try store.edit(meal, proposed: proposal(calories: 500))
        #expect(throws: DiaryError.self) {
            try store.commit(InterpretResult(action: "update", logs: [proposal(calories: 200)], targetLogID: meal.id.uuidString, expectedRevision: 0), submission: draft)
        }
        #expect(store.logs[0].nutrition.calories == 500)
        let canceled = try store.beginSubmission(date: "2026-10-22")
        try store.cancel(canceled)
        #expect(throws: DiaryError.self) { try store.commit(InterpretResult(action: "create", logs: [proposal()]), submission: canceled) }
        #expect(store.logs.count == 1)
    }

    @Test func deleteUndoAndBackdatingRecomputeTotals() throws {
        let store = try LocalStore(inMemory: true)
        try store.addManual(proposal())
        let meal = store.logs[0]
        try store.edit(meal, proposed: proposal(date: "2026-10-21", calories: 500))
        #expect(store.totals(on: "2026-10-22").calories == 0)
        #expect(store.totals(on: "2026-10-21").calories == 500)
        try store.delete(meal)
        #expect(store.logs.isEmpty)
        try store.undo()
        #expect(store.totals(on: "2026-10-21").calories == 500)
    }

    @Test func localStoreSurvivesReopen() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("diary.store")
        do {
            let store = try LocalStore(url: url)
            try store.addManual(proposal())
        }
        let reopened = try LocalStore(url: url)
        #expect(reopened.logs.count == 1)
        #expect(reopened.logs[0].nutrition.calories == 400)
    }

    private func historyData(_ meals: [LogSnapshot], version: Int = 1) throws -> Data {
        struct History: Encodable { var schemaVersion: Int; var meals: [LogSnapshot] }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(History(schemaVersion: version, meals: meals))
    }

    private func historicalMeal(date: String = "2026-10-19", calories: Double = 750) -> LogSnapshot {
        LogSnapshot(id: UUID(), submissionID: UUID(), proposed: proposal(date: date, calories: calories),
                    transcript: "Original food descriptions", consumedAt: ISO8601DateFormatter().date(from: date + "T16:00:00Z")!,
                    timeZone: "America/New_York", revision: 0)
    }

    @Test func historyImportPreservesExistingDataAndEditedImportsOnReplay() throws {
        let store = try LocalStore(inMemory: true)
        try store.addManual(proposal())
        let originalID = store.logs[0].id
        try store.setGoal(Nutrition(calories: 2100), date: "2026-10-01")
        let draftID = try store.beginSubmission(date: "2026-10-22").id
        store.profile.age = 31
        try store.save()
        let meal = historicalMeal()
        let bytes = try historyData([meal])
        #expect(try store.importHistory(bytes) == 1)
        #expect(store.logs.count == 2)
        #expect(store.log(originalID)?.nutrition.calories == 400)
        #expect(store.totals(on: "2026-10-19").calories == 750)
        #expect(store.log(meal.id)?.consumedAt == meal.consumedAt)
        #expect(store.log(meal.id)?.transcript == meal.transcript)
        #expect(store.log(meal.id)?.nutrition.sugarG == nil)
        #expect(store.profile.age == 31)
        #expect(store.drafts.contains { $0.id == draftID })
        #expect(store.goal(on: "2026-10-19")?.calories == 2100)
        try store.edit(try #require(store.log(meal.id)), proposed: proposal(date: "2026-10-19", calories: 800))
        #expect(try store.importHistory(bytes) == 0)
        #expect(store.log(meal.id)?.nutrition.calories == 800)
        #expect(store.logs.count == 2)
    }

    @Test func historyImportRejectsAnInvalidBatchWithoutPartialWrites() throws {
        let store = try LocalStore(inMemory: true)
        let valid = historicalMeal()
        var invalid = historicalMeal(date: "2026-10-20")
        invalid.proposed.foods[0].nutrition.calories = -1
        #expect(throws: DiaryError.self) { try store.importHistory(historyData([valid, invalid])) }
        #expect(store.logs.isEmpty)
        #expect(throws: DiaryError.self) { try store.importHistory(historyData([valid, valid])) }
        #expect(throws: DiaryError.self) { try store.importHistory(historyData([valid], version: 2)) }
        invalid = historicalMeal()
        invalid.timeZone = "Unknown/Zone"
        #expect(throws: DiaryError.self) { try store.importHistory(historyData([invalid])) }
        #expect(store.logs.isEmpty)
    }

    @Test func historyImportPersistsDatesAndTotalsAcrossReopen() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("history.store")
        var dstMeal = historicalMeal(date: "2026-11-01", calories: 100)
        dstMeal.consumedAt = ISO8601DateFormatter().date(from: "2026-11-01T06:30:00Z")!
        let meals = [historicalMeal(), historicalMeal(date: "2026-10-20", calories: 900), dstMeal]
        do {
            let store = try LocalStore(url: url)
            #expect(try store.importHistory(historyData(meals)) == 3)
        }
        let reopened = try LocalStore(url: url)
        #expect(reopened.logs.count == 3)
        #expect(reopened.log(dstMeal.id)?.consumedAt == dstMeal.consumedAt)
        #expect(reopened.totals(on: "2026-10-19").calories == 750)
        #expect(reopened.totals(on: "2026-10-20").calories == 900)
        #expect(try reopened.importHistory(historyData(meals)) == 0)
    }

    @Test func wireEncodingIncludesUnknownsAsNull() throws {
        let bytes = try JSONEncoder().encode(Nutrition(calories: 100))
        let object = try JSONSerialization.jsonObject(with: bytes) as! [String: Any]
        #expect(object["sugarG"] is NSNull)
        #expect(object["fiberG"] is NSNull)
        #expect(object["sodiumMg"] is NSNull)
        #expect(object["potassiumMg"] is NSNull)
        #expect(object.count == 4 + OptionalNutrient.allCases.count)
    }

    @Test func storedFoodsWithoutNewerNutrientsDecodeAsUnknown() throws {
        let old = #"{"calories":150,"proteinG":5,"fatG":3,"carbsG":27,"sugarG":1,"fiberG":4,"sodiumMg":115}"#
        let nutrition = try JSONDecoder().decode(Nutrition.self, from: Data(old.utf8))
        #expect(nutrition.fiberG == 4)
        #expect(nutrition.potassiumMg == nil)
        #expect(nutrition.vitaminDMcg == nil)
        let roundTrip = try JSONDecoder().decode(Nutrition.self, from: JSONEncoder().encode(Nutrition(calories: 1, other: [.ironMg: 2.5, .vitaminCMg: 9])))
        #expect(roundTrip.ironMg == 2.5)
        #expect(roundTrip.vitaminCMg == 9)
    }

    @Test func backfillFillsOnlyMissingNutrientsOfOldFoodsAndResumes() async throws {
        let store = try LocalStore(inMemory: true)
        let old = FoodComponent(name: "Rice bowl", portion: "1 bowl", nutrition: Nutrition(calories: 400, proteinG: 20, fatG: 12, carbsG: 53))
        let newer = FoodComponent(name: "Apple", portion: "1 medium", nutrition: Nutrition(calories: 95, proteinG: 0.5, fatG: 0.3, carbsG: 25, other: [.fiberG: 4.4]))
        try store.addManual(ProposedLog(date: "2026-10-20", title: "Lunch", foods: [old, newer], assumptions: []))
        for day in 1...11 { try store.addManual(proposal(date: "2026-09-\(String(format: "%02d", day))")) }
        let meal = try #require(store.logs.first { $0.dateKey == "2026-10-20" })
        let revision = meal.revision
        #expect(store.foodsMissingNutrients().count == 12)

        let config = AppConfiguration()
        config.url = "http://127.0.0.1:4001"
        config.token = "unit-test-token-long-enough"
        let ai = BackfillAI(failAfter: 1)
        let backfill = NutrientBackfill(store: store, configuration: config, ai: ai)
        backfill.start()
        try await finish(backfill)
        // The first batch of ten is saved even though the second call failed.
        guard case .failed = backfill.state else { Issue.record("Expected the second batch to fail"); return }
        #expect(store.foodsMissingNutrients().count == 2)

        await ai.recover()
        backfill.start()
        try await finish(backfill)
        #expect(backfill.state == .finished)
        #expect(store.foodsMissingNutrients().isEmpty)
        #expect(await ai.sent == 12)

        let filled = try #require(store.log(meal.id))
        #expect(filled.revision == revision)
        #expect(filled.foods[0].nutrition.calories == 400)
        #expect(filled.foods[0].nutrition.proteinG == 20)
        #expect(filled.foods[0].nutrition.ironMg == 2)
        #expect(filled.foods[0].nutrition.alcoholG == nil)
        #expect(filled.foods[1] == newer)

        // A finished run sends nothing again.
        backfill.start()
        #expect(backfill.state == .finished)
        #expect(await ai.sent == 12)
    }

    @Test func nutritionInsightIsFetchedOncePerVersionOfADay() async throws {
        let store = try LocalStore(inMemory: true)
        try store.addManual(proposal(date: "2026-12-10"))
        try store.addManual(proposal(date: "2026-11-01"))
        let config = AppConfiguration()
        config.url = "http://127.0.0.1:4001"
        config.token = "unit-test-token-long-enough"
        let ai = InsightAI()
        let insights = NutritionInsights(store: store, configuration: config, ai: ai, defaults: nil)
        let today = "2026-12-10"

        #expect(insights.note(for: today) == nil)
        await insights.refreshIfNeeded(date: today, today: today, delay: .zero)
        #expect(insights.note(for: today) == NutritionNote(text: "Line 1", tone: .good))
        await insights.refreshIfNeeded(date: today, today: today, delay: .zero)
        #expect(await ai.requests.count == 1)

        // A new meal makes the old line stale until the new one arrives.
        try store.addManual(proposal(date: today, calories: 300))
        #expect(insights.note(for: today) == nil)
        await insights.refreshIfNeeded(date: today, today: today, delay: .zero)
        #expect(insights.note(for: today)?.text == "Line 2")
        let sent = try #require(await ai.requests.last)
        #expect(sent.foods.count == 2 && sent.inProgress)
        #expect(UUID(uuidString: sent.requestID) != nil)
        #expect(sent.requestID == NutritionInsightRequest.requestID(for: sent.fingerprint))

        // Old days without a line keep the rule-based note and spend no call.
        await insights.refreshIfNeeded(date: "2026-11-01", today: today, delay: .zero)
        #expect(await ai.requests.count == 2)
        #expect(insights.request(for: "2026-11-30") == nil)

        // The API's schema needs target sent even when there is none.
        let body = try JSONSerialization.jsonObject(with: JSONEncoder().encode(sent)) as? [String: Any]
        #expect(body?.keys.contains("target") == true)
        insights.clear()
        #expect(insights.note(for: today) == nil)
    }

    @Test func backfillSkipsAFoodEditedWhileItWasEstimated() throws {
        let store = try LocalStore(inMemory: true)
        try store.addManual(proposal())
        let target = try #require(store.foodsMissingNutrients().first)
        let meal = try #require(store.log(target.mealID))
        try store.edit(meal, proposed: proposal(calories: 250))
        #expect(try store.fillNutrients([(target, [.ironMg: 2])]) == 0)
        #expect(store.log(target.mealID)?.foods[0].nutrition.ironMg == nil)
    }

    private func finish(_ backfill: NutrientBackfill) async throws {
        for _ in 0..<300 {
            if backfill.state != .running { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("The backfill did not finish")
    }

    @Test func nutrientTallyKeepsTheKnownPartAndAveragesDaysWithData() {
        let day = [Nutrition(calories: 100, other: [.fiberG: 6]), Nutrition(calories: 50, other: [.fiberG: 0]), Nutrition(calories: 20)]
        let tally = NutrientTally(.fiberG, in: day)
        #expect(tally.amount == 6)
        #expect(tally.unknownCount == 1)
        #expect(tally.isPartial)
        #expect(tally.percentOfDailyValue(.fiberG) == 6.0 / 28 * 100)
        #expect(!NutrientTally(.ironMg, in: day).hasData)
        #expect(NutrientTally(.ironMg, in: day).percentOfDailyValue(.ironMg) == nil)
        let average = NutrientTally.average([tally, NutrientTally(.fiberG, in: [Nutrition(other: [.fiberG: 20])]), NutrientTally(.fiberG, in: [Nutrition()])])
        #expect(average.amount == 13)
        #expect(average.unknownCount == 1)
        #expect(!NutrientTally.average([]).hasData)
    }

    @Test func nutritionNoteFlagsLimitsAndGapsFromDailyValues() {
        #expect(NutritionNote.summary(for: [Nutrition(calories: 500)]).tone == .unknown)
        let junk = NutritionNote.summary(for: [Nutrition(calories: 900, other: [.addedSugarG: 70, .saturatedFatG: 25, .fiberG: 30])])
        #expect(junk == NutritionNote(text: "Heavy on sugar and saturated fat", tone: .watch))
        var vitamins: [OptionalNutrient: Double] = [.fiberG: 30, .vitaminCMg: 10, .vitaminDMcg: 1, .vitaminAMcg: 50, .folateMcg: 30]
        #expect(NutritionNote.summary(for: [Nutrition(calories: 2500, other: vitamins)]).text == "Missing key vitamins")
        vitamins[.sodiumMg] = 3000
        #expect(NutritionNote.summary(for: [Nutrition(calories: 2500, other: vitamins)]).text == "High in sodium, missing key vitamins")
        // Early in the day the same amounts are on pace.
        let breakfast = [Nutrition(calories: 600, other: [.fiberG: 5, .vitaminCMg: 20, .vitaminDMcg: 3, .vitaminAMcg: 150])]
        #expect(NutritionNote.summary(for: breakfast, dayProgress: 0.2) == NutritionNote(text: "Looking balanced so far", tone: .good))
        #expect(NutritionNote.summary(for: breakfast, dayProgress: 1).tone == .watch)
    }

    @Test func everyNutrientHasDisplayMetadata() {
        #expect(Set(NutrientGroup.allCases.flatMap(\.nutrients)) == Set(OptionalNutrient.allCases))
        #expect(OptionalNutrient.allCases.allSatisfy { !$0.name.isEmpty && ["g", "mg", "mcg"].contains($0.unit) })
        #expect(OptionalNutrient.vitaminDMcg.unit == "mcg")
        #expect(OptionalNutrient.sodiumMg.isLimit && OptionalNutrient.sodiumMg.dailyValue == 2300)
        #expect(OptionalNutrient.ironMg.amountText(0.84) == 0.84.formatted(.number.precision(.fractionLength(0...1))))
    }

    @Test func fullNutrientTotalsAreKnownOnlyWhenEveryFoodKnowsThem() {
        let total = Nutrition.total([
            Nutrition(calories: 100, other: [.potassiumMg: 300, .ironMg: 1]),
            Nutrition(calories: 50, other: [.potassiumMg: 200])
        ])
        #expect(total.potassiumMg == 500)
        #expect(total.ironMg == nil)
        #expect(Nutrition(calories: 100, other: [.calciumMg: 40]).scaled(by: 1.5).calciumMg == 60)
    }

    @Test func exportIncludesProfileAndNoCredentials() throws {
        let store = try LocalStore(inMemory: true)
        store.profile.age = 30
        try store.addManual(proposal())
        let file = try store.exportData()
        defer { try? FileManager.default.removeItem(at: file) }
        let bytes = try Data(contentsOf: file)
        let object = try JSONSerialization.jsonObject(with: bytes) as! [String: Any]
        #expect((object["profile"] as? [String: Any])?["age"] as? Int == 30)
        #expect((object["meals"] as? [Any])?.count == 1)
        #expect(!String(decoding: bytes, as: UTF8.self).contains("proxyToken"))
    }

    @Test func canceledInFlightInterpretationCannotSave() async throws {
        let store = try LocalStore(inMemory: true)
        let configuration = AppConfiguration()
        configuration.url = "http://127.0.0.1:4001"
        configuration.token = "unit-test-token-long-enough"
        let controller = LoggingController(store: store, configuration: configuration, ai: SlowAI(log: proposal()))
        controller.begin(date: "2026-10-22", record: false)
        controller.text = "Lunch"
        controller.send()
        try await Task.sleep(for: .milliseconds(30))
        controller.cancel()
        try await Task.sleep(for: .milliseconds(180))
        #expect(store.logs.isEmpty)
        #expect(controller.draft?.state == "canceled")
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["MACRO_TEST_AUDIO"] == "1"))
    func microphoneCaptureWritesAudioFrames() async throws {
        let audio = AudioRecorder()
        defer { audio.discard() }
        try await audio.start()
        let session = AVAudioSession.sharedInstance()
        let input = session.currentRoute.inputs.map { $0.portType.rawValue }.joined(separator: ",")
        let muted = AVAudioApplication.shared.isInputMuted
        print("Audio check started: input=\(input), muted=\(muted), rate=\(session.sampleRate)")
        try await Task.sleep(for: .milliseconds(100))
        NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: session,
                                        userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.ended.rawValue])
        try await Task.sleep(for: .milliseconds(100))
        #expect(audio.isRecording, "An interruption ending must not stop a fresh recording")
        try await Task.sleep(for: .milliseconds(3800))
        let elapsed = audio.duration
        let meter = audio.levels.max() ?? 0
        audio.stop()
        let file = try AVAudioFile(forReading: #require(audio.fileURL))
        let fileDuration = Double(file.length) / file.processingFormat.sampleRate
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4096))
        var peak: Float = 0
        while file.framePosition < file.length {
            try file.read(into: buffer)
            if let channel = buffer.floatChannelData?[0] {
                for index in 0..<Int(buffer.frameLength) { peak = max(peak, abs(channel[index])) }
            }
        }
        print("Audio check finished: timer=\(elapsed), fileDuration=\(fileDuration), peak=\(peak), meter=\(meter)")
        #expect(!input.isEmpty)
        #expect(!muted)
        #expect(elapsed >= 3)
        #expect(fileDuration >= 3, "The recorder UI advanced but the file did not contain four seconds of audio")
        #expect(peak > 0, "The captured audio contains only digital silence")
    }

    @Test func waveformShowsQuietMicrophoneInput() {
        #expect(AudioRecorder.waveformLevel(for: -45) > 0.2)
        #expect(AudioRecorder.waveformLevel(for: -160) <= 0.08)
        #expect(AudioRecorder.waveformLevel(for: .nan) <= 0.08)
    }

    @Test func interruptionEndingDoesNotStopRecording() {
        let ended = Notification(name: AVAudioSession.interruptionNotification, userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.ended.rawValue])
        let began = Notification(name: AVAudioSession.interruptionNotification, userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue])
        #expect(!AudioRecorder.shouldStop(for: ended))
        #expect(AudioRecorder.shouldStop(for: began))
        #expect(!AudioRecorder.shouldStop(for: Notification(name: AVAudioSession.interruptionNotification)))
    }

    @Test func emptyAndVeryShortRecordingsDoNotReachTranscription() throws {
        let short = try audioFixture(seconds: 0.04, amplitude: 0)
        let silent = try audioFixture(seconds: 1, amplitude: 0)
        defer { try? FileManager.default.removeItem(at: short); try? FileManager.default.removeItem(at: silent) }
        #expect(throws: AIError.self) { try RecordingAnalysis.inspect(short) }
        #expect(throws: AIError.self) { try RecordingAnalysis.inspect(silent) }
    }

    @Test func quietButValidAudioIsNotRejectedAsSilence() throws {
        let file = try audioFixture(seconds: 1, amplitude: 0.001)
        defer { try? FileManager.default.removeItem(at: file) }
        let analysis = try RecordingAnalysis.inspect(file)
        #expect(analysis.duration >= 0.99)
        #expect(analysis.peak > 0.0009)
    }

    @Test func silentAudioIsRejectedBeforeAnyNetworkRequest() async throws {
        let file = try audioFixture(seconds: 1, amplitude: 0)
        defer { try? FileManager.default.removeItem(at: file) }
        do {
            _ = try await AIClient().transcribe(file, id: UUID(), configuration: ProxyConfiguration(baseURL: URL(string: "http://127.0.0.1:9")!, token: "unit-test-token"))
            Issue.record("Silent audio must not be uploaded")
        } catch {
            #expect(error.localizedDescription.contains("Nothing has been uploaded"))
        }
    }

    private func audioFixture(seconds: Double, amplitude: Float) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).caf")
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 22050, channels: 1))
        let count = AVAudioFrameCount(seconds * format.sampleRate)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count))
        buffer.frameLength = count
        let data = try #require(buffer.floatChannelData?[0])
        for index in 0..<Int(count) { data[index] = amplitude * Float(sin(Double(index) * 2 * .pi * 440 / format.sampleRate)) }
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        try file.write(from: buffer)
        return url
    }

    private func finish(_ controller: LoggingController) async throws {
        for _ in 0..<100 {
            if !controller.busy { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("The logging controller did not finish")
    }
}

private struct SlowAI: MealAI {
    let log: ProposedLog
    func interpret(_ input: InterpretRequest, configuration: ProxyConfiguration) async throws -> InterpretResult {
        try? await Task.sleep(for: .milliseconds(100))
        return InterpretResult(action: "create", logs: [log])
    }
    func transcribe(_ file: URL, id: UUID, configuration: ProxyConfiguration) async throws -> String { "Lunch" }
}

private actor InsightAI: MealAI {
    private(set) var requests: [NutritionInsightRequest] = []
    func interpret(_ input: InterpretRequest, configuration: ProxyConfiguration) async throws -> InterpretResult { throw DiaryError.invalidFood }
    func transcribe(_ file: URL, id: UUID, configuration: ProxyConfiguration) async throws -> String { "" }
    func nutritionInsight(_ input: NutritionInsightRequest, configuration: ProxyConfiguration) async throws -> NutritionInsightResponse {
        requests.append(input)
        return NutritionInsightResponse(insight: "Line \(requests.count)", tone: "good")
    }
}

private actor BackfillAI: MealAI {
    private var failAfter: Int?
    private var calls = 0
    private(set) var sent = 0
    init(failAfter: Int?) { self.failAfter = failAfter }
    func recover() { failAfter = nil }
    func interpret(_ input: InterpretRequest, configuration: ProxyConfiguration) async throws -> InterpretResult { throw DiaryError.invalidFood }
    func transcribe(_ file: URL, id: UUID, configuration: ProxyConfiguration) async throws -> String { "" }
    func fillNutrients(_ input: NutrientBackfillRequest, configuration: ProxyConfiguration) async throws -> [[OptionalNutrient: Double]] {
        calls += 1
        if let failAfter, calls > failAfter { throw AIError.message("Network down") }
        #expect(input.foods.count <= NutrientBackfill.batchSize)
        sent += input.foods.count
        return input.foods.map { _ in Dictionary(uniqueKeysWithValues: OptionalNutrient.allCases.filter { $0 != .alcoholG }.map { ($0, 2.0) }) }
    }
}
