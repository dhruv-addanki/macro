import Foundation
import Testing
@testable import Macro

@MainActor
struct WidgetNutritionTests {
    @Test func diaryWritesOnlyAggregateTotalsAndUpdatesAfterChanges() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent(WidgetNutritionSnapshot.filename)
        let store = try LocalStore(inMemory: true, widgetSnapshotFile: file)
        let now = Date.now
        let today = DiaryCalendar.key(now)
        let tomorrow = DiaryCalendar.shifted(today, days: 1)

        func read(_ date: String) throws -> WidgetNutrition {
            let snapshot = try #require(WidgetNutritionSnapshot.read(from: file))
            return try #require(snapshot.days[date])
        }

        try store.setGoal(Nutrition(calories: 2400, proteinG: 140, fatG: 80, carbsG: 240), date: today)
        try store.setGoal(Nutrition(calories: 2500, proteinG: 150, fatG: 80, carbsG: 275), date: tomorrow)
        let meal = ProposedLog(date: today, title: "Private meal name", foods: [
            FoodComponent(name: "Private food name", portion: "1 plate", nutrition: Nutrition(calories: 600, proteinG: 35, fatG: 20, carbsG: 60))
        ], assumptions: ["Private note"])
        try store.addManual(meal)
        var future = meal
        future.date = tomorrow
        try store.addManual(future)
        let data = try String(contentsOf: file, encoding: .utf8)
        #expect(!data.contains("Private"))
        #expect(try read(today) == WidgetNutrition(calories: 600, proteinG: 35, carbsG: 60, fatG: 20, calorieGoal: 2400,
                                                 proteinGoalG: 140, carbsGoalG: 240, fatGoalG: 80))
        #expect(try read(today).progress == 0.25)
        #expect(try read(today).proteinProgress == 0.25)
        #expect(try read(today).carbsProgress == 0.25)
        #expect(try read(today).fatProgress == 0.25)
        #expect(try read(tomorrow).calories == 600)
        #expect(try read(tomorrow).calorieGoal == 2500)
        #expect(try read(tomorrow).carbsGoalG == 275)

        try store.setGoal(Nutrition(calories: 2400, proteinG: 70, fatG: 0, carbsG: 50), date: today)
        #expect(try read(today).proteinProgress == 0.5)
        #expect(try read(today).carbsProgress == 1)
        #expect(try read(today).fatProgress == 0)

        let log = try #require(store.entries(on: today).first)
        var edited = meal
        edited.foods[0].nutrition.calories = 1200
        try store.edit(log, proposed: edited)
        #expect(try read(today).progress == 0.5)
        try store.delete(log)
        #expect(try read(today).calories == 0)
        try store.undo()
        #expect(try read(today).calories == 1200)
        try store.clearData()
        #expect(try read(today) == WidgetNutrition())
        #expect(try read(tomorrow) == WidgetNutrition())
    }

    @Test func rollsAtLocalMidnightWithoutCarryingIntakeAcrossDays() throws {
        let zone = try #require(TimeZone(identifier: "America/New_York"))
        let calendar = WidgetNutritionSnapshot.calendar(timeZone: zone)
        let evening = try #require(ISO8601DateFormatter().date(from: "2026-03-08T03:00:00Z"))
        let midnight = WidgetNutritionSnapshot.nextDay(after: evening, in: calendar)
        #expect(WidgetNutritionSnapshot.dayKey(evening, in: calendar) == DiaryCalendar.key(evening, timeZone: zone))
        #expect(WidgetNutritionSnapshot.dayKey(midnight, in: calendar) == "2026-03-08")
        let nextMidnight = WidgetNutritionSnapshot.nextDay(after: midnight, in: calendar)
        #expect(nextMidnight.timeIntervalSince(midnight) == 23 * 60 * 60)

        let snapshot = WidgetNutritionSnapshot(days: [
            "2026-03-07": .init(calories: 3000, calorieGoal: 2200),
            "2026-03-08": .init(calories: 400, calorieGoal: 2300, proteinGoalG: 140, carbsGoalG: 240, fatGoalG: 80)
        ])
        #expect(snapshot.nutrition(on: evening, in: calendar).progress == 1)
        #expect(snapshot.nutrition(on: midnight, in: calendar).calories == 400)
        #expect(snapshot.nutrition(on: nextMidnight, in: calendar) == WidgetNutrition(calorieGoal: 2300, proteinGoalG: 140,
                                                                                   carbsGoalG: 240, fatGoalG: 80))
        #expect(WidgetNutrition(calories: 400).progress == 0)
    }

    @Test func olderSnapshotsKeepCaloriesAndShowEmptyMacroTracks() throws {
        let data = Data("""
        {"calories":600,"proteinG":35,"carbsG":60,"fatG":20,"calorieGoal":2400}
        """.utf8)
        let old = try JSONDecoder().decode(WidgetNutrition.self, from: data)
        #expect(old.progress == 0.25)
        #expect(old.proteinProgress == 0 && old.carbsProgress == 0 && old.fatProgress == 0)
    }
}
