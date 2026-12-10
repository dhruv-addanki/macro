import Foundation
import Observation
import SwiftData

@Model final class WorkoutEntry {
    @Attribute(.unique) var id = UUID()
    var name: String
    var date: Date
    var minutes: Int

    init(name: String, date: Date, minutes: Int) {
        self.name = name
        self.date = date
        self.minutes = minutes
    }
}

@MainActor @Observable final class WorkoutStore {
    static let durationRange = 1...1440
    private let container: ModelContainer
    private var context: ModelContext { container.mainContext }
    private(set) var entries: [WorkoutEntry]

    init(inMemory: Bool = false, url: URL? = nil) throws {
        let schema = Schema([WorkoutEntry.self])
        // Keep the workout database in the original private app container, not the widget group.
        let configuration = if let url {
            ModelConfiguration("MacroWorkouts", schema: schema, url: url, cloudKitDatabase: .none)
        } else {
            ModelConfiguration("MacroWorkouts", schema: schema, isStoredInMemoryOnly: inMemory, groupContainer: .none, cloudKitDatabase: .none)
        }
        container = try ModelContainer(for: schema, configurations: [configuration])
        container.mainContext.autosaveEnabled = false
        entries = try container.mainContext.fetch(FetchDescriptor(sortBy: [SortDescriptor(\WorkoutEntry.date, order: .reverse)]))
    }

    func save(name: String, date: Date, minutes: Int, editing entry: WorkoutEntry?) throws {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...120).contains(title.count), Self.durationRange.contains(minutes), date <= .now else {
            throw AIError.message("Enter a workout name, a past or current date, and a duration from 1 to 1,440 minutes.")
        }
        if let entry {
            entry.name = title
            entry.date = date
            entry.minutes = minutes
        } else {
            context.insert(WorkoutEntry(name: title, date: date, minutes: minutes))
        }
        try saveChanges()
    }

    func delete(_ entry: WorkoutEntry) throws {
        context.delete(entry)
        try saveChanges()
    }

    private func saveChanges() throws {
        do {
            let snapshot = try context.fetch(FetchDescriptor(sortBy: [SortDescriptor(\WorkoutEntry.date, order: .reverse)]))
            try context.save()
            entries = snapshot
        } catch {
            context.rollback()
            throw error
        }
    }
}
