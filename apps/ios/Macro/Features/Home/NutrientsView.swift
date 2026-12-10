import SwiftUI

/// A thin card under the day's macros: one line on how the day's nutrition looks.
/// At accessibility text sizes the note wraps instead, so it isn't cut down to a few words.
/// Tapping opens the full breakdown for the day.
struct NutrientsPanel: View {
    var note: NutritionNote
    var open: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    /// How far the dot's center sits above the first line's baseline: about half the x-height.
    @ScaledMetric(relativeTo: .subheadline) private var dotLift: CGFloat = 4

    var body: some View {
        // A tap gesture, not a Button: a Button also fires when a swipe to the next day
        // starts and ends on the card, which opened the next day's nutrients.
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionCaption(title: "Nutrients")
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(MacroTheme.secondary)
            }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                GlowDot(color: note.tone.color)
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + dotLift }
                Text(note.text).font(MacroTypography.text(14, weight: .medium, relativeTo: .subheadline))
                    .foregroundStyle(MacroTheme.primary)
                    .lineLimit(typeSize.isAccessibilitySize ? 3 : 1).truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("nutritionNote")
            }
        }.padding(.horizontal, 16).padding(.vertical, 14).macroPanel().contentShape(Rectangle())
        .onTapGesture(perform: open)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Nutrients: \(note.text)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, open)
        .accessibilityIdentifier("openNutrients")
        .accessibilityHint("Shows every nutrient for this day")
    }
}

/// A one-line read on a day's nutrients from %DV rules, with no AI call. Home shows it
/// until the AI-written line for the day arrives, or when that call fails.
/// Limits (added sugar, saturated fat, sodium, cholesterol, caffeine) count once they pass
/// 100% of the Daily Value. Targets (vitamins, minerals, fiber) count as low under half
/// of what the day should have by now, scaled by the share of calories eaten so far,
/// so a light breakfast isn't called out for missing everything.
struct NutritionNote: Equatable, Sendable {
    enum Tone: Equatable, Sendable {
        /// Nothing flagged: green.
        case good
        /// Something over a limit or low: amber.
        case watch
        /// No nutrient estimates: grey.
        case unknown

        var color: Color {
            switch self {
            case .good: MacroTheme.accent
            case .watch: .orange
            case .unknown: MacroTheme.muted
            }
        }
    }

    var text: String
    var tone: Tone

    static func summary(for values: [Nutrition], dayProgress: Double? = nil) -> NutritionNote {
        func tally(_ nutrient: OptionalNutrient) -> NutrientTally { NutrientTally(nutrient, in: values) }
        guard OptionalNutrient.allCases.contains(where: { tally($0).hasData }) else {
            return NutritionNote(text: "Logged before nutrient tracking", tone: .unknown)
        }
        func over(_ nutrient: OptionalNutrient) -> Bool { (tally(nutrient).percentOfDailyValue(nutrient) ?? 0) > 100 }
        let expected = 50 * min(1, max(0.25, dayProgress ?? 1))
        /// nil when there is no estimate.
        func low(_ nutrient: OptionalNutrient) -> Bool? { tally(nutrient).percentOfDailyValue(nutrient).map { $0 < expected } }
        func mostlyLow(_ group: NutrientGroup) -> Bool {
            let checks = group.nutrients.filter { !$0.isLimit }.compactMap(low)
            return checks.count >= 3 && checks.filter { $0 }.count * 2 > checks.count
        }

        var issues: [String] = []
        switch (over(.addedSugarG), over(.saturatedFatG)) {
        case (true, true): issues.append("Heavy on sugar and saturated fat")
        case (true, false): issues.append("Heavy on added sugar")
        case (false, true): issues.append("Heavy on saturated fat")
        case (false, false): break
        }
        if over(.sodiumMg) { issues.append("High in sodium") }
        if mostlyLow(.vitamins) { issues.append("Missing key vitamins") }
        if low(.fiberG) == true { issues.append("Low on fiber") }
        if mostlyLow(.minerals) { issues.append("Low on minerals") }
        if over(.cholesterolMg) { issues.append("High in cholesterol") }
        if over(.caffeineMg) { issues.append("Lots of caffeine") }

        guard let first = issues.first else {
            return NutritionNote(text: (dayProgress ?? 1) >= 0.75 ? "Well balanced day" : "Looking balanced so far", tone: .good)
        }
        let text = issues.count > 1 ? "\(first), \(issues[1].prefix(1).lowercased())\(issues[1].dropFirst())" : first
        return NutritionNote(text: text, tone: .watch)
    }
}

private struct GlowDot: View {
    var color: Color
    var body: some View {
        Circle().fill(color).frame(width: 8, height: 8)
            .shadow(color: color.opacity(0.9), radius: 3)
            .shadow(color: color.opacity(0.55), radius: 8)
            .accessibilityHidden(true)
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
                        VStack(spacing: 12) {
                            Image(systemName: "fork.knife").font(.system(size: 28, weight: .ultraLight)).foregroundStyle(MacroTheme.accent)
                            Text("No meals logged").font(MacroTypography.text(18, weight: .medium))
                            Text("Nutrients show up here once you log a meal for this day.")
                                .font(MacroTypography.text(13, relativeTo: .footnote)).foregroundStyle(MacroTheme.muted)
                                .multilineTextAlignment(.center)
                        }.frame(maxWidth: .infinity).padding(.vertical, 48)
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
                }
                // Fill the sheet's width even when the content is short, so an empty day
                // isn't a narrow column with the sheet's grey material showing either side.
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20).padding(.bottom, 28)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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
