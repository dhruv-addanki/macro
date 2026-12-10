import SwiftUI

/// Compact summary under the day's macros. Opens the full breakdown for the day.
struct NutrientsPanel: View {
    var foods: [FoodComponent]
    var open: () -> Void

    private static let highlights: [OptionalNutrient] = [.fiberG, .addedSugarG, .saturatedFatG, .sodiumMg]
    private var values: [Nutrition] { foods.map(\.nutrition) }
    private var hasAnyData: Bool { OptionalNutrient.allCases.contains { NutrientTally($0, in: values).hasData } }

    /// Targets (not limits) furthest below their Daily Value, among those with estimates.
    private var lowest: [(nutrient: OptionalNutrient, percent: Double)] {
        let percents: [(nutrient: OptionalNutrient, percent: Double)] = OptionalNutrient.allCases.filter { !$0.isLimit }.compactMap { nutrient in
            guard let percent = NutrientTally(nutrient, in: values).percentOfDailyValue(nutrient), percent < 50 else { return nil }
            return (nutrient, percent)
        }
        return Array(percents.sorted { $0.percent < $1.percent }.prefix(3))
    }

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    SectionCaption(title: "Nutrients")
                    Spacer()
                    HStack(spacing: 4) {
                        Text("All nutrients").font(MacroTypography.text(12, relativeTo: .caption))
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                    }.foregroundStyle(MacroTheme.secondary)
                }
                if hasAnyData {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)], alignment: .leading, spacing: 14) {
                        ForEach(Self.highlights, id: \.self) { nutrient in
                            NutrientMeter(nutrient: nutrient, tally: NutrientTally(nutrient, in: values), compact: true)
                        }
                    }
                    if !lowest.isEmpty {
                        Text("Low so far: \(lowest.map { "\($0.nutrient.name) \(Int($0.percent.rounded()))%" }.joined(separator: " · "))")
                            .font(MacroTypography.text(12, relativeTo: .caption)).foregroundStyle(MacroTheme.muted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    Text("These meals were logged before nutrient tracking. New meals include fiber, vitamins, minerals and more.")
                        .font(MacroTypography.text(12, relativeTo: .caption)).foregroundStyle(MacroTheme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }.padding(16).macroPanel().contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("openNutrients")
        .accessibilityHint("Shows every nutrient for this day")
    }
}

/// Every nutrient for one day, grouped, with the foods each one came from.
struct NutrientsDetailView: View {
    @Environment(LocalStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var date: String

    private var foods: [FoodComponent] { store.entries(on: date).flatMap(\.foods) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(DiaryCalendar.title(date)).font(MacroTypography.text(14)).foregroundStyle(MacroTheme.secondary)
                    if foods.isEmpty {
                        Text("No meals logged").font(MacroTypography.text(16, weight: .medium)).padding(.vertical, 24)
                    } else {
                        ForEach(NutrientGroup.allCases, id: \.self) { group in
                            VStack(alignment: .leading, spacing: 4) {
                                SectionCaption(title: group.rawValue).padding(.horizontal, 4).padding(.bottom, 6)
                                VStack(spacing: 0) {
                                    ForEach(group.nutrients, id: \.self) { nutrient in
                                        NutrientSourcesRow(nutrient: nutrient, foods: foods)
                                        if nutrient != group.nutrients.last { Rectangle().fill(MacroTheme.separator).frame(height: 1) }
                                    }
                                }.padding(.horizontal, 14).macroPanel()
                            }
                        }
                        NutrientFootnote()
                    }
                }.padding(.horizontal, 20).padding(.bottom, 28)
            }
            .macroPage()
            .navigationTitle("Nutrients")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

/// Daily averages over a Progress period.
struct NutrientAveragesPanel: View {
    @Environment(LocalStore.self) private var store
    var dayKeys: [String]

    var body: some View {
        let days = dayKeys.map { key in store.entries(on: key).flatMap(\.foods).map(\.nutrition) }.filter { !$0.isEmpty }
        VStack(alignment: .leading, spacing: 14) {
            SectionCaption(title: "Nutrients")
            Text("Daily average, \(dayKeys.count) days").font(MacroTypography.text(22, weight: .medium, relativeTo: .title2))
            let averages = Dictionary(uniqueKeysWithValues: OptionalNutrient.allCases.map { nutrient in
                (nutrient, NutrientTally.average(days.map { NutrientTally(nutrient, in: $0) }))
            })
            if averages.values.contains(where: { $0.hasData }) {
                ForEach(NutrientGroup.allCases, id: \.self) { group in
                    let rows = group.nutrients.filter { averages[$0]?.hasData == true }
                    if !rows.isEmpty {
                        Text(group.rawValue).font(MacroTypography.text(12, weight: .medium, relativeTo: .caption)).foregroundStyle(MacroTheme.secondary).padding(.top, 4)
                        ForEach(rows, id: \.self) { nutrient in NutrientMeter(nutrient: nutrient, tally: averages[nutrient] ?? NutrientTally()) }
                    }
                }
                NutrientFootnote(averaged: true)
            } else {
                Text("No nutrient estimates in this period").font(MacroTypography.text(12, relativeTo: .caption)).foregroundStyle(MacroTheme.muted)
            }
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).macroPanel().accessibilityIdentifier("nutrientAverages")
    }
}

/// Name, amount and a bar toward the Daily Value. Limits turn amber past 100%.
struct NutrientMeter: View {
    var nutrient: OptionalNutrient
    var tally: NutrientTally
    var compact = false

    private var percent: Double? { tally.percentOfDailyValue(nutrient) }
    private var color: Color { nutrient.isLimit && (percent ?? 0) > 100 ? .orange : MacroTheme.accent }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(nutrient.name).font(MacroTypography.text(compact ? 12 : 14, weight: .medium, relativeTo: .caption))
                    .lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                Text(amountLabel).font(MacroTypography.mono(compact ? 11 : 12)).foregroundStyle(MacroTheme.primary)
                if let percent, !compact {
                    Text("\(Int(percent.rounded()))%").font(MacroTypography.mono(11)).foregroundStyle(color).frame(minWidth: 40, alignment: .trailing)
                }
            }
            if nutrient.dailyValue != nil {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(MacroTheme.track)
                        Capsule().fill(color).frame(width: geometry.size.width * min(1, max(0, (percent ?? 0) / 100)))
                    }
                }.frame(height: 4)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var amountLabel: String {
        guard tally.hasData else { return "--" }
        return "\(tally.isPartial ? "≥ " : "")\(nutrient.amountText(tally.amount)) \(nutrient.unit)"
    }

    private var accessibilityText: String {
        guard tally.hasData else { return "\(nutrient.name), no estimate" }
        var text = "\(nutrient.name), \(tally.isPartial ? "at least " : "")\(nutrient.amountText(tally.amount)) \(nutrient.unit)"
        if let percent { text += ", \(Int(percent.rounded())) percent of \(nutrient.isLimit ? "daily limit" : "daily value")" }
        return text
    }
}

/// A meter that expands to list which foods supplied the nutrient.
private struct NutrientSourcesRow: View {
    var nutrient: OptionalNutrient
    var foods: [FoodComponent]
    @State private var expanded = false

    private var tally: NutrientTally { NutrientTally(nutrient, in: foods.map(\.nutrition)) }
    private var sources: [(name: String, amount: Double)] {
        let known: [(name: String, amount: Double)] = foods.compactMap { food in
            guard let amount = food.nutrition[nutrient], amount > 0 else { return nil }
            return (food.name, amount)
        }
        return known.sorted { $0.amount > $1.amount }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                if tally.hasData { expanded.toggle() }
            } label: {
                NutrientMeter(nutrient: nutrient, tally: tally).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityHint(tally.hasData ? "Shows which foods it came from" : "")
            if expanded {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(sources.enumerated()), id: \.offset) { _, source in
                        HStack {
                            Text(source.name).lineLimit(1)
                            Spacer()
                            Text("\(nutrient.amountText(source.amount)) \(nutrient.unit)").font(MacroTypography.mono(11))
                        }
                    }
                    if sources.isEmpty { Text("None in these foods") }
                    if tally.unknownCount > 0 {
                        Text("\(tally.unknownCount) \(tally.unknownCount == 1 ? "food has" : "foods have") no estimate")
                    }
                }.font(MacroTypography.text(12, relativeTo: .caption)).foregroundStyle(MacroTheme.secondary).padding(.leading, 8)
            }
        }.padding(.vertical, 12)
    }
}

private struct NutrientFootnote: View {
    var averaged = false
    var body: some View {
        Text("""
        % uses FDA Daily Values for adults; for added sugar, saturated fat, cholesterol, sodium and caffeine it is a limit to stay under. \
        Amounts are AI estimates. ≥ means some \(averaged ? "days have" : "foods have") no estimate.
        """)
        .font(MacroTypography.text(11, relativeTo: .caption2)).foregroundStyle(MacroTheme.muted)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
