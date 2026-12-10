import Testing
import UIKit
@testable import Macro

@MainActor struct RedesignTests {
    @Test func workoutsPersistWithoutChangingNutritionDiary() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let diary = try LocalStore(url: folder.appendingPathComponent("Macro.store"))
        try diary.setGoal(Nutrition(calories: 2200))
        let url = folder.appendingPathComponent("MacroWorkouts.store")
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        do {
            let workouts = try WorkoutStore(url: url)
            #expect(throws: (any Error).self) { try workouts.save(name: "   ", date: date, minutes: 30, editing: nil) }
            #expect(throws: (any Error).self) { try workouts.save(name: "Run", date: date, minutes: 0, editing: nil) }
            try workouts.save(name: "  Run  ", date: date, minutes: 30, editing: nil)
            try workouts.save(name: "Lift", date: date.addingTimeInterval(3600), minutes: 45, editing: nil)
            #expect(workouts.entries.map(\.name) == ["Lift", "Run"])
        }
        do {
            let workouts = try WorkoutStore(url: url)
            let entry = try #require(workouts.entries.last)
            try workouts.save(name: "Trail run", date: date.addingTimeInterval(7200), minutes: 60, editing: entry)
            #expect(workouts.entries.first?.id == entry.id)
            #expect(workouts.entries.first?.minutes == 60)
            try workouts.delete(try #require(workouts.entries.last))
        }
        let workouts = try WorkoutStore(url: url)
        #expect(workouts.entries.map(\.name) == ["Trail run"])
        #expect(diary.goal(on: DiaryCalendar.key(.now))?.calories == 2200)
        #expect(diary.logs.isEmpty)
    }

    @Test func periodsHaveCompleteCalendarDaysAndClampForwardNavigation() {
        let week = NutritionPeriod(days: 7, endingOn: "2026-03-10")
        #expect(week.keys == ["2026-03-04", "2026-03-05", "2026-03-06", "2026-03-07", "2026-03-08", "2026-03-09", "2026-03-10"])
        #expect(week.shifted(-1, today: "2026-03-10").endingOn == "2026-03-03")
        #expect(week.shifted(-1, today: "2026-03-10").shifted(1, today: "2026-03-10").keys == week.keys)
        #expect(week.shifted(1, today: "2026-03-10").endingOn == "2026-03-10")
        let month = NutritionPeriod(days: 30, endingOn: "2024-03-01")
        #expect(month.keys.count == 30)
        #expect(month.keys.first == "2024-02-01")
        #expect(month.keys.contains("2024-02-29"))
    }

    @Test func customFontsAreBundledAndResolveWithoutFallback() {
        for name in ["HankenGrotesk-Regular", "HankenGrotesk-Medium", "HankenGrotesk-SemiBold",
                     "JetBrainsMono-Regular", "JetBrainsMono-Medium", "JetBrainsMono-Bold"] {
            let font = UIFont(name: name, size: 16)
            #expect(font != nil, "Missing bundled font: \(name)")
            #expect(font?.fontName == name)
        }
    }
}
