import SwiftUI
import UIKit

@main
struct MacroApp: App {
    @State private var store: LocalStore?
    @State private var configuration = AppConfiguration()
    @State private var logging: LoggingController?
    @State private var backfill: NutrientBackfill?
    @State private var insights: NutritionInsights?
    @State private var startupError: String?

    init() {
        let segments = UISegmentedControl.appearance()
        segments.selectedSegmentTintColor = UIColor(MacroTheme.panel)
        segments.setTitleTextAttributes([.font: UIFont(name: "HankenGrotesk-Regular", size: 12) ?? UIFont.systemFont(ofSize: 12),
                                         .foregroundColor: UIColor(MacroTheme.secondary)], for: .normal)
        segments.setTitleTextAttributes([.font: UIFont(name: "HankenGrotesk-Medium", size: 12) ?? UIFont.systemFont(ofSize: 12),
                                         .foregroundColor: UIColor(MacroTheme.primary)], for: .selected)
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let store, let logging, let backfill, let insights {
                    AppRootView()
                        .environment(store)
                        .environment(configuration)
                        .environment(logging)
                        .environment(backfill)
                        .environment(insights)
                } else if let startupError {
                    VStack(spacing: 20) {
                        Image(systemName: "externaldrive.badge.exclamationmark").font(.largeTitle)
                        Text("Your diary could not open").font(.title2)
                        Text(startupError).font(.callout)
                        Button("Retry", systemImage: "arrow.clockwise") { start() }
                    }
                    .padding(24).macroPage()
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).macroPage()
                }
            }
            .preferredColorScheme(.dark)
            .tint(MacroTheme.accent)
            .font(MacroTypography.text(16))
            .task {
                if store == nil { start() }
                #if DEBUG
                if let logging {
                    do { try await RedesignFixtures.populateComposer(logging) }
                    catch { logging.errorMessage = error.localizedDescription }
                }
                #endif
            }
        }
    }

    @MainActor private func start() {
        do {
            let testing = ProcessInfo.processInfo.arguments.contains("--uitesting")
            #if DEBUG && targetEnvironment(simulator)
            let widgetPreviewFile = RedesignFixtures.enabled && ProcessInfo.processInfo.arguments.contains("--widget-preview")
                ? WidgetNutritionSnapshot.containerFile() : nil
            #else
            let widgetPreviewFile: URL? = nil
            #endif
            let store = try LocalStore(inMemory: testing, widgetSnapshotFile: widgetPreviewFile)
            #if DEBUG
            // Explicit developer transfer into this device's diary; no personal data is bundled.
            let arguments = ProcessInfo.processInfo.arguments
            let refreshingHistory = arguments.contains("--refresh-imported-history")
            if !testing && (arguments.contains("--import-history") || refreshingHistory) {
                let documents = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask,
                                                           appropriateFor: nil, create: true)
                let input = documents.appendingPathComponent("MacroHistoryImport.json")
                let updatedEntries = try store.importHistory(Data(contentsOf: input), refreshExisting: refreshingHistory)
                let updatedGoals = refreshingHistory
                    ? try store.applyCurrentGoal(to: store.logs.filter { log in
                        log.assumptions.contains(where: { $0.hasPrefix("Imported from Personal Health Tracker — Diet & Workouts") })
                    }.map(\.dateKey))
                    : 0
                let export = try store.exportData()
                try Data(contentsOf: export).write(to: documents.appendingPathComponent("MacroHistoryImportReceipt.json"),
                                                   options: [.atomic, .completeFileProtection])
                print("Macro history import completed: \(updatedEntries) entries processed, \(updatedGoals) goals applied; \(store.logs.count) total entries.")
            }
            #endif
            var ai: any MealAI = AIClient()
            #if DEBUG
            if testing && !ProcessInfo.processInfo.arguments.contains("--live-ai") {
                configuration.url = "http://127.0.0.1:4001"
                configuration.token = "ui-testing-token-not-for-production"
                ai = UITestAI()
            }
            #endif
            if testing {
                try store.setGoal(Nutrition(calories: 2200, proteinG: 138, fatG: 73, carbsG: 248))
            }
            #if DEBUG
            try RedesignFixtures.populate(store)
            #endif
            self.store = store
            logging = LoggingController(store: store, configuration: configuration, ai: ai)
            backfill = NutrientBackfill(store: store, configuration: configuration, ai: ai)
            insights = NutritionInsights(store: store, configuration: configuration, ai: ai, defaults: testing ? nil : .standard)
            #if DEBUG
            if RedesignFixtures.enabled && ProcessInfo.processInfo.arguments.contains("--redesign-voice") {
                logging?.begin(date: DiaryCalendar.key(Date()), record: false)
            }
            #endif
            startupError = nil
        } catch { startupError = error.localizedDescription }
    }
}
