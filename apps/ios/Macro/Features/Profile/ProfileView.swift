import SwiftUI
import UIKit

struct ProfileView: View {
    @Environment(LocalStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize
    var previousTab: () -> Void
    var nextTab: () -> Void
    @State private var editGoals = false
    @State private var calculator = false
    @State private var connection = false
    @State private var privacy = false
    @State private var language = false
    @State private var fillNutrients = false
    @State private var error: String?

    private var goal: Nutrition? { store.goal(on: DiaryCalendar.key(Date()))?.nutrition }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 8) {
                        MacroHeader(previousLabel: "Previous tab", nextLabel: "Next tab", previous: previousTab, next: nextTab)
                        Text("Profile").font(MacroTypography.text(30, weight: .semibold, relativeTo: .title))
                        Text("Nutritional parameters & physical metrics")
                            .font(MacroTypography.text(12, relativeTo: .caption)).foregroundStyle(MacroTheme.muted)
                            .multilineTextAlignment(.center)
                    }.padding(.bottom, 4)
                }.listRowBackground(Color.clear).listRowInsets(EdgeInsets()).listRowSeparator(.hidden)

                Section {
                    target("Calories", value: goal?.calories, unit: "kcal", icon: "TargetCalories")
                    target("Protein", value: goal?.proteinG, unit: "g", icon: "TargetProtein", multiplier: 4)
                    target("Fat", value: goal?.fatG, unit: "g", icon: "TargetFat", multiplier: 9)
                    target("Carbs", value: goal?.carbsG, unit: "g", icon: "TargetCarbs", multiplier: 4)
                } header: {
                    HStack {
                        SectionCaption(title: "Daily targets")
                        Spacer()
                        Text("On this iPhone").font(MacroTypography.text(12, relativeTo: .caption)).foregroundStyle(MacroTheme.accent)
                    }.textCase(nil)
                }
                .listRowBackground(MacroTheme.panel)
                .listRowSeparatorTint(MacroTheme.separator)

                Section {
                    Button { calculator = true } label: {
                        HStack(spacing: 8) { Image("Calculator"); Text("Calculate my goal") }
                            .frame(maxWidth: .infinity)
                    }.buttonStyle(PrimaryActionStyle()).accessibilityIdentifier("calculateGoal")
                }.listRowBackground(Color.clear).listRowInsets(EdgeInsets()).listRowSeparator(.hidden)

                Section {
                    preference("Goal", value: store.profile.goalType.capitalized)
                    preference("Current weight", value: store.profile.weightKG > 0
                               ? (store.profile.units == "imperial" ? "\((store.profile.weightKG * 2.20462).nutrientText) lb" : "\(store.profile.weightKG.nutrientText) kg")
                               : "Not set")
                    preference("Activity", value: store.profile.age > 0 ? NutritionCalculator.Activity(rawValue: store.profile.activity)?.title ?? "Not set" : "Not set")
                    unitsRow
                } header: { SectionCaption(title: "Preferences") }
                .listRowBackground(MacroTheme.panel)
                .listRowSeparatorTint(MacroTheme.separator)

                Section {
                    Button { language = true } label: { settingsRow("Language & region", asset: "Language") }
                        .accessibilityIdentifier("languageSettings")
                    Button { privacy = true } label: { settingsRow("Privacy & data", asset: "Privacy") }
                        .accessibilityIdentifier("privacySettings")
                    Button { connection = true } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "network").font(.system(size: 14)).frame(width: 16)
                            Text("API connection")
                            Spacer()
                            Image("SettingsChevron").foregroundStyle(MacroTheme.muted)
                        }.font(MacroTypography.text(14)).padding(.vertical, 10).contentShape(Rectangle())
                    }.accessibilityIdentifier("apiConnection")
                    Button { fillNutrients = true } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "leaf").font(.system(size: 14)).frame(width: 16)
                            Text("Fill in past nutrients")
                            Spacer()
                            Image("SettingsChevron").foregroundStyle(MacroTheme.muted)
                        }.font(MacroTypography.text(14)).padding(.vertical, 10).contentShape(Rectangle())
                    }.accessibilityIdentifier("fillPastNutrients")
                }.buttonStyle(.plain).listRowBackground(MacroTheme.panel).listRowSeparatorTint(MacroTheme.separator)
                if let error { Section { ErrorLabel(message: error) }.listRowBackground(MacroTheme.panel) }
            }
            .listStyle(.insetGrouped).listSectionSpacing(24)
            .contentMargins(.top, 0, for: .scrollContent)
            .scrollContentBackground(.hidden).macroPage().toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $editGoals) { GoalEditor() }
            .sheet(isPresented: $calculator) { GoalSetupView() }
            .sheet(isPresented: $connection) { ConnectionSettingsView() }
            .sheet(isPresented: $privacy) { PrivacyView() }
            .sheet(isPresented: $language) { LanguageRegionView() }
            .sheet(isPresented: $fillNutrients) { NutrientBackfillView() }
        }
    }

    private func target(_ label: String, value: Double?, unit: String, icon: String, multiplier: Double? = nil) -> some View {
        Button { editGoals = true } label: {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                HStack(spacing: 12) {
                    Image(icon).foregroundStyle(MacroTheme.accent).frame(width: 32, height: 32)
                        .background(MacroTheme.accent.opacity(0.09), in: .circle)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(label).font(MacroTypography.text(16, weight: .medium))
                        if let value, let multiplier, let calories = goal?.calories, calories > 0 {
                            Text("\((value * multiplier / calories * 100).roundedText)% OF TOTAL")
                                .font(MacroTypography.text(10, relativeTo: .caption2)).foregroundStyle(MacroTheme.muted)
                        }
                    }
                }
                Spacer(minLength: 0)
                HStack(spacing: 10) {
                    Text("\(Text(value?.roundedText ?? "Set target").font(MacroTypography.mono(18, weight: .medium)))\(Text(value == nil ? "" : " \(unit)").font(MacroTypography.text(12, relativeTo: .caption)).foregroundStyle(MacroTheme.muted))")
                    Image("Edit").foregroundStyle(MacroTheme.muted)
                }
            }.padding(.vertical, 14).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("target\(label)")
            .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
    }

    private func preference(_ label: String, value: String) -> some View {
        Button { calculator = true } label: {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                Text(label).font(MacroTypography.text(16, weight: .medium))
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Text(value).font(label == "Current weight" ? MacroTypography.mono(16, weight: .medium) : MacroTypography.text(14, weight: .medium))
                    Image("SettingsChevron").foregroundStyle(MacroTheme.muted)
                }
            }.padding(.vertical, 12).contentShape(Rectangle())
        }.buttonStyle(.plain).listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
    }

    private var unitsRow: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            Text("Units").font(MacroTypography.text(16, weight: .medium))
            Spacer(minLength: 0)
            Picker("Units", selection: Binding(get: { store.profile.units }, set: {
                let old = store.profile.units
                store.profile.units = $0
                do { try store.save() } catch { store.profile.units = old; self.error = error.localizedDescription }
            })) {
                Text("Metric").tag("metric")
                Text("Imperial").tag("imperial")
            }.pickerStyle(.segmented).frame(maxWidth: 190).accessibilityIdentifier("unitsPreference")
        }.padding(.vertical, 8).listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
    }

    private func settingsRow(_ title: String, asset: String) -> some View {
        HStack(spacing: 12) {
            Image(asset).foregroundStyle(MacroTheme.muted).frame(width: 16)
            Text(title)
            Spacer()
            Image("SettingsChevron").foregroundStyle(MacroTheme.muted)
        }.font(MacroTypography.text(14)).padding(.vertical, 10).contentShape(Rectangle())
    }
}

private struct LanguageRegionView: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Language", value: Locale.current.localizedString(forLanguageCode: Locale.preferredLanguages.first ?? "en") ?? "English")
                    LabeledContent("Region", value: Locale.current.region.flatMap { Locale.current.localizedString(forRegionCode: $0.identifier) } ?? "System")
                    Button("Open Settings", systemImage: "arrow.up.forward.app") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                }.listRowBackground(MacroTheme.panel)
            }.macroForm().navigationTitle("Language & region").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }.preferredColorScheme(.dark)
    }
}

struct GoalEditor: View {
    @Environment(LocalStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var calories: Double = 0
    @State private var protein: Double = 0
    @State private var fat: Double = 0
    @State private var carbs: Double = 0
    @State private var balanced = false
    @State private var date = Date()
    @State private var error: String?

    private var suggested: Nutrition {
        NutritionCalculator.macroTargets(calories: calories, weightKG: store.profile.weightKG,
            activity: NutritionCalculator.Activity(rawValue: store.profile.activity) ?? .inactive)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Daily target") {
                    number("Calories", value: $calories).accessibilityIdentifier("goalCalories")
                    DatePicker("Starts", selection: $date, displayedComponents: .date)
                    Toggle("Calculate macros from calories", isOn: $balanced)
                }.listRowBackground(MacroTheme.panel)
                Section("Macro targets") {
                    if balanced {
                        LabeledContent("Protein", value: "\(suggested.proteinG.roundedText) g")
                        LabeledContent("Fat", value: "\(suggested.fatG.roundedText) g")
                        LabeledContent("Carbs", value: "\(suggested.carbsG.roundedText) g")
                    } else {
                        number("Protein (g)", value: $protein)
                        number("Fat (g)", value: $fat)
                        number("Carbs (g)", value: $carbs)
                        LabeledContent("Macro energy", value: "\((protein * 4 + fat * 9 + carbs * 4).roundedText) kcal")
                    }
                }.listRowBackground(MacroTheme.panel)
                if let error { Section { ErrorLabel(message: error) }.listRowBackground(MacroTheme.panel) }
            }
            .macroForm()
            .navigationTitle("Daily targets").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", systemImage: "checkmark") {
                        do {
                            let value = balanced ? suggested : Nutrition(calories: calories, proteinG: protein, fatG: fat, carbsG: carbs)
                            try store.setGoal(value, date: DiaryCalendar.key(date))
                            dismiss()
                        } catch { self.error = error.localizedDescription }
                    }.accessibilityIdentifier("saveGoals")
                }
            }
            .onAppear {
                if let goal = store.goal(on: DiaryCalendar.key(Date())) {
                    calories = goal.calories; protein = goal.proteinG; fat = goal.fatG; carbs = goal.carbsG
                } else { balanced = true }
            }
        }.preferredColorScheme(.dark).tint(MacroTheme.accent)
    }

    private func number(_ title: String, value: Binding<Double>) -> some View {
        HStack { Text(title); Spacer(); DecimalInput(title: title, value: value).frame(width: 120) }
    }
}

/// Runs the one-time fill of nutrients for foods logged before they were tracked.
private struct NutrientBackfillView: View {
    @Environment(NutrientBackfill.self) private var backfill
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Foods you logged before nutrients were tracked only have calories and macros. This estimates their sugar, fiber, fats, vitamins, minerals and the rest from each food's name and portion. Calories and macros stay exactly as logged.")
                        .font(MacroTypography.text(14)).foregroundStyle(MacroTheme.secondary)
                }.listRowBackground(MacroTheme.panel)
                Section {
                    switch backfill.state {
                    case .running:
                        ProgressView(value: Double(backfill.processed), total: Double(max(backfill.total, 1))) {
                            Text("Filling in \(backfill.processed) of \(backfill.total) foods")
                        } currentValueLabel: { Text("Keep Macro open until this finishes.") }
                        Button("Pause", systemImage: "pause") { backfill.stop() }
                    case .finished:
                        LabeledContent("Foods updated", value: "\(backfill.filled)")
                        if backfill.remaining > 0 {
                            Text("\(backfill.remaining) foods could not be estimated, for example an imported day total with no foods named.")
                                .font(MacroTypography.text(12, relativeTo: .caption)).foregroundStyle(MacroTheme.muted)
                        }
                    case .idle, .failed:
                        LabeledContent("Foods missing nutrients", value: "\(backfill.remaining)")
                        if backfill.remaining > 0 {
                            Button(backfill.processed > 0 ? "Continue" : "Fill in nutrients", systemImage: "leaf") { backfill.start() }
                                .accessibilityIdentifier("startNutrientBackfill")
                        }
                    }
                }.listRowBackground(MacroTheme.panel)
                if case .failed(let message) = backfill.state {
                    Section {
                        ErrorLabel(message: message)
                        Text("Foods already filled in are saved. Continuing picks up with the rest.")
                            .font(MacroTypography.text(12, relativeTo: .caption)).foregroundStyle(MacroTheme.muted)
                    }.listRowBackground(MacroTheme.panel)
                }
            }
            .macroForm()
            .navigationTitle("Past nutrients").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }.preferredColorScheme(.dark).tint(MacroTheme.accent)
    }
}

private struct SharedFile: Identifiable { let id = UUID(); let url: URL }

struct PrivacyView: View {
    @Environment(LocalStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var exported: SharedFile?
    @State private var confirmClear = false
    @State private var error: String?
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Storage", value: "On this iPhone")
                    LabeledContent("Logged meals", value: "\(store.logs.count)")
                    LabeledContent("Cloud sync", value: "Off")
                }.listRowBackground(MacroTheme.panel)
                Section {
                    Button("Export diary", systemImage: "square.and.arrow.up") {
                        do { exported = SharedFile(url: try store.exportData()) } catch { self.error = error.localizedDescription }
                    }
                    Button("Clear diary & goals", systemImage: "trash", role: .destructive) { confirmClear = true }
                }.listRowBackground(MacroTheme.panel)
                if let error { ErrorLabel(message: error).listRowBackground(MacroTheme.panel) }
            }
            .macroForm()
            .navigationTitle("Privacy & data").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(item: $exported) { ShareSheet(url: $0.url) }
            .confirmationDialog("Delete all local meals, goals, and drafts? This cannot be undone.", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Clear all data", role: .destructive) {
                    do { try store.clearData(); dismiss() } catch { self.error = error.localizedDescription }
                }
            }
        }.preferredColorScheme(.dark).tint(MacroTheme.accent)
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    var url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [url], applicationActivities: nil) }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
