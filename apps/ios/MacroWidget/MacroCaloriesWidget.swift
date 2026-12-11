import SwiftUI
import WidgetKit

private struct MacroWidgetEntry: TimelineEntry {
    let date: Date
    let nutrition: WidgetNutrition
}

private struct MacroWidgetProvider: TimelineProvider {
    static let fallbackRefresh: TimeInterval = 30 * 60

    func placeholder(in context: Context) -> MacroWidgetEntry {
        .init(date: .now, nutrition: .example)
    }

    func getSnapshot(in context: Context, completion: @escaping (MacroWidgetEntry) -> Void) {
        let now = Date.now
        let calendar = WidgetNutritionSnapshot.calendar()
        let nutrition = context.isPreview ? .example : load().nutrition(on: now, in: calendar)
        completion(.init(date: now, nutrition: nutrition))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MacroWidgetEntry>) -> Void) {
        let now = Date.now
        let calendar = WidgetNutritionSnapshot.calendar()
        let midnight = WidgetNutritionSnapshot.nextDay(after: now, in: calendar)
        let snapshot = load()
        let entries = [now, midnight].map { MacroWidgetEntry(date: $0, nutrition: snapshot.nutrition(on: $0, in: calendar)) }
        // The app reloads this timeline after every diary change. Re-reading the shared totals
        // every half hour is a fallback, so a dropped reload corrects itself without opening the app.
        let fallback = min(now.addingTimeInterval(Self.fallbackRefresh), WidgetNutritionSnapshot.nextDay(after: midnight, in: calendar))
        completion(Timeline(entries: entries, policy: .after(fallback)))
    }

    private func load() -> WidgetNutritionSnapshot {
        WidgetNutritionSnapshot.containerFile().flatMap(WidgetNutritionSnapshot.read(from:)) ?? .init(days: [:])
    }
}

private struct MacroWidgetView: View {
    let nutrition: WidgetNutrition
    private let mint = Color(red: 0.31, green: 0.87, blue: 0.64)
    private let ink = Color(red: 0.86, green: 0.94, blue: 0.89)
    private var track: Color { ink.opacity(0.15) }

    var body: some View {
        GeometryReader { geometry in
            let ringSize = max(0, min(geometry.size.height * 0.62, geometry.size.width - 28))
            VStack(spacing: 10) {
                ring(size: ringSize)
                HStack(spacing: 4) {
                    grams("P", nutrition.proteinG, progress: nutrition.proteinProgress)
                    grams("C", nutrition.carbsG, progress: nutrition.carbsProgress)
                    grams("F", nutrition.fatG, progress: nutrition.fatProgress)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 9)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(ink)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
        .containerBackground(for: .widget) {
            LinearGradient(colors: [Color(red: 0.035, green: 0.132, blue: 0.096), Color(red: 0.012, green: 0.070, blue: 0.048)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    private func ring(size: CGFloat) -> some View {
        ZStack {
            Circle().strokeBorder(track, lineWidth: 6)
            if nutrition.progress > 0 {
                Circle().trim(from: 0, to: nutrition.progress)
                    .stroke(mint, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(3)
                    .widgetAccentable()
            }
            VStack(spacing: 0) {
                Text(number(nutrition.calories))
                    .font(.custom("HankenGrotesk-SemiBold", size: 30, relativeTo: .title))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.45)
                    .padding(.horizontal, 15)
                Text("kcal")
                    .font(.custom("HankenGrotesk-SemiBold", size: 11, relativeTo: .caption))
                    .foregroundStyle(ink.opacity(0.74))
                    .lineLimit(1)
            }
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
        }
        .frame(width: size, height: size)
    }

    private func grams(_ initial: String, _ value: Double, progress: Double) -> some View {
        let letter = Text(initial).foregroundStyle(mint)
        let separator = Text("·").foregroundStyle(ink.opacity(0.66))
        return Text("\(letter)\(separator)\(number(value))g")
            .font(.custom("JetBrainsMono-Medium", size: 11, relativeTo: .caption2))
            .lineLimit(1)
            .minimumScaleFactor(0.55)
            // Measure the text before expanding to its equal-width column.
            .padding(.bottom, 6)
            .overlay(alignment: .bottomLeading) {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(track)
                        Capsule().fill(mint)
                            .frame(width: max(0, geometry.size.width * progress))
                            .widgetAccentable()
                    }
                }
                .frame(height: 2)
            }
            .frame(maxWidth: .infinity)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0)))
    }

    private var accessibilitySummary: String {
        let calories = number(nutrition.calories)
        let energy = nutrition.calorieGoal.map { "\(calories) of \(number($0)) calories" } ?? "\(calories) calories"
        func grams(_ value: Double, goal: Double?) -> String {
            if let goal, goal > 0 { return "\(number(value)) of \(number(goal)) grams" }
            return "\(number(value)) grams"
        }
        return "Today: \(energy). Protein \(grams(nutrition.proteinG, goal: nutrition.proteinGoalG)), carbs \(grams(nutrition.carbsG, goal: nutrition.carbsGoalG)), fat \(grams(nutrition.fatG, goal: nutrition.fatGoalG))."
    }
}

@main
struct MacroCaloriesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetNutritionSnapshot.kind, provider: MacroWidgetProvider()) { entry in
            MacroWidgetView(nutrition: entry.nutrition)
        }
        .configurationDisplayName("Today's Macros")
        .description("Today's calories, protein, carbs, and fat.")
        .supportedFamilies([.systemSmall])
        .contentMarginsDisabled()
    }
}

#Preview(as: .systemSmall) {
    MacroCaloriesWidget()
} timeline: {
    MacroWidgetEntry(date: .now, nutrition: .example)
    MacroWidgetEntry(date: .now, nutrition: WidgetNutrition(calorieGoal: 2200))
}
