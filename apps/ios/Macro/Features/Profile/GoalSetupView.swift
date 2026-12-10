import SwiftUI

struct GoalSetupView: View {
    @Environment(LocalStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var age = 0
    @State private var height: Double = 0
    @State private var weight: Double = 0
    @State private var sex = "male"
    @State private var activity = NutritionCalculator.Activity.inactive
    @State private var goal = "maintain"
    @State private var error: String?

    private var imperial: Bool { store.profile.units == "imperial" }
    private var heightCM: Double { imperial ? height * 2.54 : height }
    private var weightKG: Double { imperial ? weight / 2.20462 : weight }
    private var split: MacroSplit? { store.profile.usesManualSplit ? store.profile.manualSplit : nil }
    private var estimate: Nutrition? {
        try? NutritionCalculator.goal(age: age, heightCM: heightCM, weightKG: weightKG, sex: sex, activity: activity, goalType: goal, split: split)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Starting estimate") {
                    HStack { Text("Age"); Spacer(); DecimalInput(title: "Years", value: Binding(get: { Double(age) }, set: { age = Int(max(-1, min(1000, $0))) })).frame(width: 90) }
                    Picker("Equation", selection: $sex) { Text("Male").tag("male"); Text("Female").tag("female") }
                    number(imperial ? "Height (in)" : "Height (cm)", value: $height)
                    number(imperial ? "Weight (lb)" : "Weight (kg)", value: $weight)
                    Picker("Activity", selection: $activity) {
                        ForEach(NutritionCalculator.Activity.allCases, id: \.self) { level in Text(level.title).tag(level) }
                    }
                    Text(activity.summary).font(MacroTypography.text(12, relativeTo: .caption)).foregroundStyle(MacroTheme.secondary)
                    Picker("Goal", selection: $goal) {
                        Text("Lose").tag("lose"); Text("Maintain").tag("maintain"); Text("Gain").tag("gain")
                    }
                }.listRowBackground(MacroTheme.panel)
                Section {
                    if let estimate {
                        LabeledContent("Estimated target", value: "\(estimate.calories.roundedText) kcal/day")
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Estimated target")
                            .accessibilityValue("\(estimate.calories.roundedText) kcal/day")
                            .accessibilityIdentifier("estimatedCalorieGoal")
                        LabeledContent("Macros", value: "\(estimate.proteinG.roundedText) g P · \(estimate.fatG.roundedText) g F · \(estimate.carbsG.roundedText) g C")
                        Text(split.map { "Uses your manual split: \($0.protein)% protein, \($0.fat)% fat, \($0.carbs)% carbs." }
                             ?? "Auto split: protein from your weight and goal, 30% fat, carbs for the rest.")
                            .font(MacroTypography.text(12, relativeTo: .caption)).foregroundStyle(MacroTheme.secondary)
                    }
                    Button("Calculate & save", systemImage: "checkmark") { calculate() }
                        .buttonStyle(PrimaryActionStyle()).frame(maxWidth: .infinity)
                    Text("Starting estimate for adults 19 and older. Use manual targets for pregnancy, breastfeeding, or a prescribed diet.")
                        .font(MacroTypography.text(12, relativeTo: .caption)).foregroundStyle(MacroTheme.secondary)
                }.listRowBackground(MacroTheme.panel)
                if let error { Section { ErrorLabel(message: error) }.listRowBackground(MacroTheme.panel) }
            }
            .macroForm()
            .navigationTitle("Calculate goal").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly) } }
            .onAppear {
                age = store.profile.age
                height = imperial ? store.profile.heightCM / 2.54 : store.profile.heightCM
                weight = imperial ? store.profile.weightKG * 2.20462 : store.profile.weightKG
                sex = store.profile.formulaSex; goal = store.profile.goalType
                activity = age > 0 ? NutritionCalculator.Activity(rawValue: store.profile.activity) ?? .inactive : .inactive
            }
        }.preferredColorScheme(.dark).tint(MacroTheme.accent)
    }

    private func number(_ title: String, value: Binding<Double>) -> some View {
        HStack { Text(title); Spacer(); DecimalInput(title: title, value: value).frame(width: 100) }
    }

    private func calculate() {
        do {
            let nutrition = try NutritionCalculator.goal(age: age, heightCM: heightCM, weightKG: weightKG, sex: sex, activity: activity, goalType: goal, split: split)
            store.profile.age = age; store.profile.heightCM = heightCM; store.profile.weightKG = weightKG
            store.profile.formulaSex = sex; store.profile.activity = activity.rawValue; store.profile.goalType = goal
            try store.setGoal(nutrition)
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
