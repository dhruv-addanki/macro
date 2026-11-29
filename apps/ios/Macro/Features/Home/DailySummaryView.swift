import SwiftUI

struct DailySummaryView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    var total: Nutrition
    var goal: Nutrition?
    var date: String
    var setGoal: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text(date == DiaryCalendar.key(Date()) ? "TODAY" : "DAILY TOTAL")
                    .font(MacroTypography.text(11, weight: .semibold, relativeTo: .caption2)).foregroundStyle(MacroTheme.accent)
                    .padding(.horizontal, 11).padding(.vertical, 4)
                    .background(MacroTheme.accent.opacity(0.1), in: .capsule)
                    .overlay(Capsule().strokeBorder(MacroTheme.accent.opacity(0.2)))
                Spacer()
                HStack(spacing: 5) {
                    Circle().fill(MacroTheme.accent).frame(width: 5, height: 5)
                    Text("On this iPhone").font(MacroTypography.text(11, relativeTo: .caption2)).foregroundStyle(MacroTheme.muted)
                }
            }.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) : AnyLayout(HStackLayout(spacing: 20))
            layout {
                ring
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(Text(total.calories.roundedText).font(MacroTypography.text(34, weight: .semibold, relativeTo: .largeTitle)))\(Text(" kcal").font(MacroTypography.text(12, relativeTo: .caption)).foregroundStyle(MacroTheme.muted))")
                        .accessibilityIdentifier("dailyCalories")
                    if let goal {
                        Text("of \(Text(goal.calories.roundedText).font(MacroTypography.mono(12))) goal")
                            .font(MacroTypography.text(12, relativeTo: .caption)).foregroundStyle(MacroTheme.secondary)
                        HStack(spacing: 6) {
                            Text(abs(goal.calories - total.calories).roundedText).font(MacroTypography.mono(12, weight: .medium)).foregroundStyle(MacroTheme.accent)
                            Text(total.calories <= goal.calories ? "kcal left" : "kcal over").font(MacroTypography.text(11, relativeTo: .caption2)).foregroundStyle(MacroTheme.muted)
                        }.padding(.horizontal, 12).padding(.vertical, 6)
                            .background(MacroTheme.panel.opacity(0.7), in: .capsule).padding(.top, 10)
                    } else {
                        Button("Set a goal", action: setGoal).font(MacroTypography.text(14)).padding(.top, 6)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            VStack(spacing: 24) {
                Rectangle().fill(MacroTheme.separator).frame(height: 1)
                let columns = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 18)) : AnyLayout(HStackLayout(spacing: 12))
                columns {
                    nutrient("Protein", value: total.proteinG, target: goal?.proteinG)
                    nutrient("Fat", value: total.fatG, target: goal?.fatG)
                    nutrient("Carbs", value: total.carbsG, target: goal?.carbsG)
                }
            }
        }.padding(20).macroGlass(radius: 28)
    }

    private var ring: some View {
        ZStack {
            Circle().stroke(MacroTheme.track, lineWidth: 7)
            Circle().trim(from: 0, to: progress(total.calories, goal?.calories))
                .stroke(AngularGradient(colors: [MacroTheme.actionStart, MacroTheme.accent], center: .center), style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .rotationEffect(.degrees(-90)).shadow(color: MacroTheme.accent.opacity(0.18), radius: 8)
            VStack(spacing: 0) {
                Text(goal == nil ? "--" : "\(Int(progress(total.calories, goal?.calories) * 100))%")
                    .font(MacroTypography.mono(22, weight: .bold))
                Text("TARGET").font(MacroTypography.text(9, relativeTo: .caption2)).foregroundStyle(MacroTheme.muted)
            }
        }.padding(11).frame(width: 112, height: 112)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge).accessibilityHidden(true)
    }

    private func nutrient(_ label: String, value: Double, target: Double?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(MacroTypography.text(12, weight: .medium, relativeTo: .caption))
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(MacroTheme.track)
                    Capsule().fill(MacroTheme.accent).frame(width: max(0, geometry.size.width) * progress(value, target))
                }
            }.frame(height: 4)
            Text("\(Text(value.roundedText).foregroundStyle(MacroTheme.primary))\(Text(target.map { " / \($0.roundedText) g" } ?? " g").foregroundStyle(MacroTheme.muted))")
                .font(MacroTypography.mono(11)).fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(label), \(value.roundedText)\(target.map { " of \($0.roundedText)" } ?? "") grams")
    }

    private func progress(_ value: Double, _ target: Double?) -> Double {
        guard let target, target > 0 else { return 0 }
        return min(1, max(0, value / target))
    }
}
