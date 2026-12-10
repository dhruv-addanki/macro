import Foundation

struct WidgetNutrition: Codable, Equatable, Sendable {
    var calories: Double = 0
    var proteinG: Double = 0
    var carbsG: Double = 0
    var fatG: Double = 0
    var calorieGoal: Double? = nil
    var proteinGoalG: Double? = nil
    var carbsGoalG: Double? = nil
    var fatGoalG: Double? = nil

    var progress: Double { fraction(calories, of: calorieGoal) }
    var proteinProgress: Double { fraction(proteinG, of: proteinGoalG) }
    var carbsProgress: Double { fraction(carbsG, of: carbsGoalG) }
    var fatProgress: Double { fraction(fatG, of: fatGoalG) }

    private func fraction(_ value: Double, of goal: Double?) -> Double {
        guard let goal, goal > 0 else { return 0 }
        return min(max(value / goal, 0), 1)
    }

    static let example = WidgetNutrition(calories: 1640, proteinG: 96, carbsG: 182, fatG: 58, calorieGoal: 2200,
                                         proteinGoalG: 150, carbsGoalG: 220, fatGoalG: 80)
}

struct WidgetNutritionSnapshot: Codable, Equatable, Sendable {
    static let kind = "MacroDailyNutrition"
    static let filename = "widget-nutrition.json"
    let days: [String: WidgetNutrition]

    static func calendar(timeZone: TimeZone = .current) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    static func dayKey(_ date: Date, in calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func nextDay(after date: Date, in calendar: Calendar) -> Date {
        calendar.dateInterval(of: .day, for: date)?.end ?? date.addingTimeInterval(86400)
    }

    func nutrition(on date: Date, in calendar: Calendar) -> WidgetNutrition {
        let key = Self.dayKey(date, in: calendar)
        if let current = days[key] { return current }
        // Never carry yesterday's intake into a day that the app hasn't published.
        let previous = days.keys.filter { $0 < key }.max().flatMap { days[$0] }
        return WidgetNutrition(calorieGoal: previous?.calorieGoal, proteinGoalG: previous?.proteinGoalG,
                               carbsGoalG: previous?.carbsGoalG, fatGoalG: previous?.fatGoalG)
    }

    static func containerFile(bundle: Bundle = .main) -> URL? {
        guard let group = bundle.object(forInfoDictionaryKey: "MacroWidgetGroup") as? String,
              !group.isEmpty else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent(filename)
    }

    static func read(from file: URL) -> Self? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    func writeIfChanged(to file: URL) throws -> Bool {
        guard Self.read(from: file) != self else { return false }
        try JSONEncoder().encode(self).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return true
    }
}
