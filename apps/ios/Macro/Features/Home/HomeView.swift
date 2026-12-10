import SwiftUI

struct HomeView: View {
    @Environment(LocalStore.self) private var store
    @Environment(LoggingController.self) private var logging
    @Environment(NutritionInsights.self) private var insights
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var selectedDate: String
    var openProfile: () -> Void
    @State private var editMeal: MealLog?
    @State private var manualPresented = false
    @State private var error: String?
    @State private var expandedMeals: Set<UUID> = []
    @State private var nutrientsPresented = false

    private var meals: [MealLog] { store.entries(on: selectedDate) }
    private var dayProgress: Double? {
        guard let goal = store.goal(on: selectedDate)?.nutrition, goal.calories > 0 else { return nil }
        return store.totals(on: selectedDate).calories / goal.calories
    }
    /// The AI line once it is in for the current meals, otherwise the rule-based note.
    private var nutritionNote: NutritionNote {
        insights.note(for: selectedDate) ?? .summary(for: meals.flatMap(\.foods).map(\.nutrition), dayProgress: dayProgress)
    }
    /// Changes whenever the day's meals or target change, which asks for a fresh line.
    private var insightKey: String { selectedDate + (insights.request(for: selectedDate)?.fingerprint ?? "") }
    private var allExpanded: Bool { !meals.isEmpty && meals.allSatisfy { expandedMeals.contains($0.id) } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    MacroHeader(previousLabel: "Previous day", nextLabel: "Next day", previous: { shift(-1) }, next: { shift(1) })
                    dateNavigator.padding(.top, 10).padding(.bottom, 24)
                    DailySummaryView(total: store.totals(on: selectedDate), goal: store.goal(on: selectedDate)?.nutrition,
                                     date: selectedDate, setGoal: openProfile)
                    if !meals.isEmpty {
                        NutrientsPanel(note: nutritionNote) { nutrientsPresented = true }.padding(.top, 14)
                            .task(id: insightKey) { await insights.refreshIfNeeded(date: selectedDate) }
                    }
                    if let error { ErrorLabel(message: error).padding(.top, 16) }
                    drafts
                    if meals.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "fork.knife").font(.system(size: 28, weight: .ultraLight)).foregroundStyle(MacroTheme.accent)
                            Text("No meals logged").font(MacroTypography.text(18, weight: .medium))
                            entryActions
                        }.frame(maxWidth: .infinity).padding(.vertical, 36)
                    } else {
                        HStack {
                            SectionCaption(title: "Logged meals")
                            Spacer()
                            Button {
                                withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) {
                                    expandedMeals = allExpanded ? [] : Set(meals.map(\.id))
                                }
                            } label: {
                                HStack(spacing: 3) {
                                    Text(allExpanded ? "Collapse details" : "Detailed breakdown").font(MacroTypography.text(12, relativeTo: .caption))
                                    Image("Breakdown")
                                }.frame(minHeight: 44).contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityIdentifier("toggleMealDetails")
                        }.padding(.horizontal, 4).padding(.top, 16).padding(.bottom, 4)
                        LazyVStack(spacing: 14) {
                            ForEach(meals) { meal in
                                MealLogCard(meal: meal, runningCalories: runningTotal(through: meal),
                                            expanded: Binding(get: { expandedMeals.contains(meal.id) }, set: { value in
                                                if value { expandedMeals.insert(meal.id) } else { expandedMeals.remove(meal.id) }
                                            }),
                                            edit: { logging.begin(date: meal.dateKey, target: meal, record: false) },
                                            editFood: { index in logging.begin(date: meal.dateKey, target: meal, foodIndex: index, record: false) },
                                            editManually: { editMeal = meal },
                                            delete: { do { try store.delete(meal) } catch { self.error = error.localizedDescription } })
                            }
                        }
                        entryActions.padding(.top, 20)
                    }
                }.padding(.horizontal, 20).padding(.bottom, 24)
            }
            .simultaneousGesture(DragGesture(minimumDistance: 40).onEnded { value in
                guard abs(value.translation.width) > abs(value.translation.height) * 1.5 else { return }
                shift(value.translation.width < 0 ? 1 : -1)
            })
            .macroPage().toolbar(.hidden, for: .navigationBar)
            .onAppear {
                #if DEBUG
                if RedesignFixtures.enabled && ProcessInfo.processInfo.arguments.contains("--redesign-expand"), let first = meals.first {
                    expandedMeals.insert(first.id)
                }
                #endif
            }
            .sheet(item: $editMeal) { meal in ManualMealEditor(meal: meal, date: meal.dateKey) }
            .sheet(isPresented: $manualPresented) { ManualMealEditor(meal: nil, date: selectedDate) }
            .sheet(isPresented: $nutrientsPresented) {
                NutrientsDetailView(date: selectedDate).presentationDetents([.large]).presentationBackground(.ultraThinMaterial)
            }
        }
    }

    private var dateNavigator: some View {
        VStack(spacing: 2) {
            HStack(spacing: 0) {
                Button { shift(-1) } label: { Image("ChevronLeft").frame(width: 44, height: 44).contentShape(Rectangle()) }.accessibilityLabel("Previous date")
                Text(DiaryCalendar.title(selectedDate)).font(MacroTypography.text(16, weight: .medium))
                    .accessibilityIdentifier("selectedDate").multilineTextAlignment(.center)
                Button { shift(1) } label: { Image("ChevronRight").frame(width: 44, height: 44).contentShape(Rectangle()) }.accessibilityLabel("Next date")
            }.buttonStyle(.plain)
            if selectedDate != DiaryCalendar.key(Date()) {
                Button("Today") { selectedDate = DiaryCalendar.key(Date()) }.font(MacroTypography.text(12, relativeTo: .caption)).frame(minHeight: 32)
            }
        }
    }

    private var drafts: some View {
        ForEach(store.drafts.filter { $0.selectedDate == selectedDate }) { draft in
            Button { logging.resume(draft) } label: {
                HStack(spacing: 12) {
                    Image("DraftTile").foregroundStyle(MacroTheme.accent).frame(width: 40, height: 40)
                        .background(MacroTheme.accent.opacity(0.08), in: .rect(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Unfinished meal").font(MacroTypography.text(15, weight: .medium))
                        Text(draft.text.isEmpty ? "Meal draft" : draft.text)
                            .font(MacroTypography.text(12, relativeTo: .caption)).lineLimit(2).foregroundStyle(MacroTheme.muted)
                    }
                    Spacer()
                    Image("SettingsChevron").foregroundStyle(MacroTheme.muted)
                }.padding(16).macroPanel()
            }.buttonStyle(.plain).padding(.top, 16)
        }
    }

    private var entryActions: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 24))
        return layout {
            Button("Type meal", systemImage: "keyboard") { logging.begin(date: selectedDate, record: false) }.accessibilityIdentifier("typeMeal")
            Button("Add manually", systemImage: "square.and.pencil") { manualPresented = true }.accessibilityIdentifier("addManually")
        }.font(MacroTypography.text(14)).buttonStyle(.plain).foregroundStyle(MacroTheme.secondary).frame(minHeight: 44)
    }

    private func shift(_ days: Int) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { selectedDate = DiaryCalendar.shifted(selectedDate, days: days) }
    }

    private func runningTotal(through meal: MealLog) -> Double {
        var calories: Double = 0
        for entry in meals {
            calories += entry.nutrition.calories
            if entry.id == meal.id { break }
        }
        return calories
    }
}
