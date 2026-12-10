import SwiftUI
import Charts

struct NutritionProgressView: View {
    @Environment(LocalStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize
    var openDay: (String) -> Void
    @State private var days = 7
    @State private var rangeEnd = DiaryCalendar.key(Date())
    @State private var selected: Date?

    private var period: NutritionPeriod { NutritionPeriod(days: days, endingOn: rangeEnd) }
    private var dayKeys: [String] { period.keys }
    private var loggedKeys: [String] { dayKeys.filter { !store.entries(on: $0).isEmpty } }
    private var chartDates: [Date] { dayKeys.compactMap { DiaryCalendar.date($0) } }
    private var isCurrent: Bool { rangeEnd == DiaryCalendar.key(Date()) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    MacroHeader(previousLabel: "Previous period", nextLabel: "Next period", nextDisabled: isCurrent,
                                previous: { changePeriod(-1) }, next: { changePeriod(1) })
                    Text("Progress").font(MacroTypography.text(30, weight: .semibold, relativeTo: .title)).padding(.bottom, 4)
                    rangeControl
                    HStack {
                        Circle().fill(MacroTheme.accent).frame(width: 6, height: 6)
                        Text("\(loggedKeys.count) of \(days) days logged").font(MacroTypography.text(12, relativeTo: .caption))
                        Spacer()
                        if !isCurrent {
                            Button("Current period") { rangeEnd = DiaryCalendar.key(Date()); selected = nil }
                                .font(MacroTypography.text(12, relativeTo: .caption))
                        }
                    }.foregroundStyle(MacroTheme.secondary).padding(.horizontal, 4).padding(.bottom, 4)
                    if let selected {
                        Button { openDay(DiaryCalendar.key(selected)) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(DiaryCalendar.title(DiaryCalendar.key(selected)))
                                    Text("\(store.totals(on: DiaryCalendar.key(selected)).calories.roundedText) kcal")
                                        .font(MacroTypography.mono(12)).foregroundStyle(MacroTheme.accent)
                                }
                                Spacer()
                                Image(systemName: "arrow.right")
                            }.font(MacroTypography.text(14)).padding(14).macroPanel()
                        }.buttonStyle(.plain).accessibilityIdentifier("openSelectedDay")
                    }
                    metric("Calories", category: "Energy balance", key: \.calories, unit: "kcal", color: MacroTheme.accent, height: 144)
                    metric("Protein", category: "Macronutrient", key: \.proteinG, unit: "g", color: Color(red: 0.50, green: 0.98, blue: 0.78))
                    metric("Fat", category: "Lipids", key: \.fatG, unit: "g", color: Color(red: 0.41, green: 0.99, blue: 0.75))
                    metric("Carbs", category: "Carbohydrates", key: \.carbsG, unit: "g", color: Color(red: 0.44, green: 0.98, blue: 0.75))
                    NutrientAveragesPanel(dayKeys: dayKeys)
                }.padding(.horizontal, 20).padding(.bottom, 28)
            }
            .macroPage().toolbar(.hidden, for: .navigationBar)
            .onChange(of: days) { _, _ in selected = nil }
            .onChange(of: rangeEnd) { _, _ in selected = nil }
        }
    }

    private var rangeControl: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Picker("Range", selection: $days) {
                Text("7 days").tag(7)
                Text("30 days").tag(30)
            }.pickerStyle(.segmented).frame(maxWidth: 180).accessibilityIdentifier("progressRange")
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                Image("Calendar")
                Text(period.label).font(MacroTypography.mono(11))
            }.foregroundStyle(MacroTheme.secondary).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("progressDates")
        }.padding(6).padding(.trailing, 8)
            .background(MacroTheme.backgroundEnd.opacity(0.7), in: .capsule)
    }

    private func changePeriod(_ direction: Int) {
        rangeEnd = period.shifted(direction, today: DiaryCalendar.key(Date())).endingOn
    }

    private func metric(_ title: String, category: String, key: KeyPath<Nutrition, Double>, unit: String,
                        color: Color, height: CGFloat = 112) -> some View {
        let average = loggedKeys.isEmpty ? nil : loggedKeys.reduce(0) { $0 + store.totals(on: $1)[keyPath: key] } / Double(loggedKeys.count)
        let goals = dayKeys.map { store.goal(on: $0)?.nutrition[keyPath: key] }
        let hasVaryingGoals = Set(goals.compactMap { $0 }).count > 1 || (goals.contains(nil) && goals.contains { $0 != nil })
        let goal = store.goal(on: rangeEnd)?.nutrition[keyPath: key]
        let maximum = max(dayKeys.map { store.totals(on: $0)[keyPath: key] }.max() ?? 0, goals.compactMap { $0 }.max() ?? 0, 1)
        let magnitude = pow(10, floor(log10(maximum)))
        let ceiling = ceil(maximum / magnitude) * magnitude
        return VStack(alignment: .leading, spacing: 16) {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
            layout {
                VStack(alignment: .leading, spacing: 3) {
                    SectionCaption(title: category)
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) { metricName(title); averageLabel(average, unit: unit, color: color) }
                        VStack(alignment: .leading, spacing: 4) { metricName(title); averageLabel(average, unit: unit, color: color) }
                    }
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 7) {
                    SectionCaption(title: "Target")
                    Text(hasVaryingGoals ? "Goals vary" : goal.map { "\($0.roundedText) \(unit) goal" } ?? "Not set")
                        .font(MacroTypography.mono(11)).foregroundStyle(MacroTheme.secondary)
                }.fixedSize(horizontal: false, vertical: true)
            }
            Chart {
                ForEach(dayKeys, id: \.self) { dayKey in
                    if let date = DiaryCalendar.date(dayKey) {
                        if !store.entries(on: dayKey).isEmpty {
                            BarMark(x: .value("Day", date, unit: .day), y: .value(title, store.totals(on: dayKey)[keyPath: key]), width: .ratio(0.65))
                                .foregroundStyle(LinearGradient(colors: [color, color.opacity(0.30)], startPoint: .top, endPoint: .bottom))
                                .cornerRadius(4)
                        }
                        if let target = store.goal(on: dayKey)?.nutrition[keyPath: key], target > 0,
                           let nextDay = DiaryCalendar.date(DiaryCalendar.shifted(dayKey, days: 1)) {
                            RuleMark(xStart: .value("Start", date), xEnd: .value("End", nextDay), y: .value("Goal", target))
                                .foregroundStyle(color.opacity(0.45)).lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                        }
                    }
                }
            }
            .frame(height: height + 24)
            .chartXScale(domain: (chartDates.first ?? Date())...(DiaryCalendar.date(DiaryCalendar.shifted(rangeEnd, days: 1)) ?? Date()))
            .chartYScale(domain: 0...ceiling)
            .chartXAxis {
                AxisMarks(values: chartDates.enumerated().filter { days == 7 || $0.offset % 7 == 0 }.map(\.element)) { _ in
                    AxisValueLabel(format: days == 7 ? .dateTime.weekday(.narrow) : .dateTime.month().day())
                        .font(MacroTypography.mono(10)).foregroundStyle(MacroTheme.muted)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: [0, ceiling / 2, ceiling]) { _ in
                    AxisGridLine().foregroundStyle(.white.opacity(0.06))
                    AxisValueLabel().font(MacroTypography.mono(10)).foregroundStyle(MacroTheme.muted)
                }
            }
            .chartXSelection(value: $selected)
            .accessibilityLabel("\(title), \(loggedKeys.count) logged days. \(average.map { "Average \($0.roundedText) \(unit)" } ?? "No data")")
            if loggedKeys.isEmpty {
                Text("No logged days").font(MacroTypography.text(12, relativeTo: .caption)).foregroundStyle(MacroTheme.muted)
            }
        }.padding(16).macroPanel().accessibilityIdentifier("chart\(title)")
    }

    private func metricName(_ title: String) -> some View {
        Text(title).font(MacroTypography.text(22, weight: .medium, relativeTo: .title2))
    }

    private func averageLabel(_ average: Double?, unit: String, color: Color) -> some View {
        Text("\(Text(average?.roundedText ?? "--").font(MacroTypography.mono(18, weight: .medium)).foregroundStyle(color))\(Text(" \(unit) avg").font(MacroTypography.text(11, relativeTo: .caption)).foregroundStyle(MacroTheme.secondary))")
    }
}

struct NutritionPeriod {
    var days: Int
    var endingOn: String

    var keys: [String] { (0..<days).reversed().map { DiaryCalendar.shifted(endingOn, days: -$0) } }
    var label: String {
        guard let first = keys.first.flatMap({ DiaryCalendar.date($0) }), let last = DiaryCalendar.date(endingOn) else { return endingOn }
        let sameMonth = Calendar.current.isDate(first, equalTo: last, toGranularity: .month)
        let end = sameMonth ? last.formatted(.dateTime.day()) : last.formatted(.dateTime.month(.abbreviated).day())
        return "\(first.formatted(.dateTime.month(.abbreviated).day())) – \(end)"
    }

    func shifted(_ direction: Int, today: String) -> NutritionPeriod {
        NutritionPeriod(days: days, endingOn: min(today, DiaryCalendar.shifted(endingOn, days: direction * days)))
    }
}
