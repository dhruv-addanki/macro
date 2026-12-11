import SwiftUI

struct AppRootView: View {
    @Environment(LocalStore.self) private var store
    @Environment(LoggingController.self) private var logging
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selection: MacroTab = .home
    @State private var selectedDate = DiaryCalendar.key(Date())
    @State private var previousToday = DiaryCalendar.key(Date())
    @State private var undoError: String?
    @State private var loggingDetent: PresentationDetent = .height(542)

    var body: some View {
        @Bindable var logging = logging
        TabView(selection: $selection) {
            Tab("Home", image: "NavHome", value: MacroTab.home) {
                HomeView(selectedDate: $selectedDate, openProfile: { selection = .profile })
                    .toolbar(.hidden, for: .tabBar)
            }
            Tab("Progress", image: "NavProgress", value: MacroTab.progress) {
                NutritionProgressView { date in selectedDate = date; selection = .home }
                    .toolbar(.hidden, for: .tabBar)
            }
            Tab("Workout", systemImage: "dumbbell", value: MacroTab.workout) {
                WorkoutView(previousTab: { selection = .progress }, nextTab: { selection = .profile })
                    .toolbar(.hidden, for: .tabBar)
            }
            Tab("Profile", image: "NavProfile", value: MacroTab.profile) {
                ProfileView(previousTab: { selection = .workout }, nextTab: { selection = .home })
                    .toolbar(.hidden, for: .tabBar)
            }
        }
        .background(EmeraldBackground())
        .tint(MacroTheme.accent)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            MacroTabBar(selection: $selection) {
                logging.begin(date: selection == .home ? selectedDate : DiaryCalendar.key(Date()))
            }
        }
        .overlay(alignment: .top) {
            if let undo = store.undoAction {
                HStack {
                    Label(undo.label, systemImage: "checkmark.circle")
                    Spacer(minLength: 10)
                    Button("Undo", systemImage: "arrow.uturn.backward") {
                        do { try store.undo() } catch { undoError = error.localizedDescription }
                    }
                    .accessibilityIdentifier("undoChange")
                    Button("Dismiss", systemImage: "xmark") { store.undoAction = nil }
                        .labelStyle(.iconOnly)
                }
                .font(MacroTypography.text(14))
                .foregroundStyle(MacroTheme.primary)
                .padding(14)
                .macroGlass(radius: 18)
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .sheet(isPresented: $logging.presented, onDismiss: {
            logging.saveDraft()
        }) {
            VoiceLogSheet(detent: $loggingDetent)
                .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(542), .large], selection: $loggingDetent)
                .presentationDragIndicator(.visible)
                .presentationBackground(.ultraThinMaterial)
                .presentationCornerRadius(36)
                .interactiveDismissDisabled(logging.busy || logging.audio.isRecording || logging.importingPhotos)
        }
        .onChange(of: logging.completedDate) { _, date in
            if let date { selectedDate = date; selection = .home }
        }
        .onChange(of: logging.presented) { _, presented in
            if presented { loggingDetent = typeSize.isAccessibilitySize ? .large : .height(542) }
        }
        .onAppear {
            #if DEBUG
            if RedesignFixtures.enabled {
                let arguments = ProcessInfo.processInfo.arguments
                if arguments.contains("--redesign-progress") { selection = .progress }
                if arguments.contains("--redesign-profile") { selection = .profile }
            }
            #endif
        }
        .onChange(of: scenePhase) { _, phase in
            // Reloads requested while the app is on screen don't count against the widget's budget.
            if phase != .inactive { store.publishWidgetSnapshot(forceReload: true) }
            if phase == .active {
                let today = DiaryCalendar.key(Date())
                if selectedDate == previousToday { selectedDate = today }
                previousToday = today
            }
        }
        .alert("Could not undo", isPresented: Binding(get: { undoError != nil }, set: { if !$0 { undoError = nil } })) {
            Button("OK") { undoError = nil }
        } message: { Text(undoError ?? "") }
    }
}

private enum MacroTab: String {
    case home = "Home", progress = "Progress", workout = "Workout", profile = "Profile"

    func icon(selected: Bool) -> Image {
        switch self {
        case .home: Image(selected ? "NavHomeActive" : "NavHome")
        case .progress: Image(selected ? "NavProgressActive" : "NavProgress")
        case .workout: Image(systemName: selected ? "dumbbell.fill" : "dumbbell")
        case .profile: Image(selected ? "NavProfileActive" : "NavProfile")
        }
    }
}

private struct MacroTabBar: View {
    @Binding var selection: MacroTab
    var logMeal: () -> Void
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 4) {
            tab(.home)
            tab(.progress)
            Button(action: logMeal) {
                Image("Add").frame(width: 60, height: 60)
            }
            .buttonStyle(PrimaryActionStyle())
            .accessibilityLabel("Log meal")
            .accessibilityIdentifier("addMeal")
            tab(.workout)
            tab(.profile)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background {
            if reduceTransparency { Capsule().fill(MacroTheme.panel) }
            else { Capsule().fill(MacroTheme.background.opacity(0.3)).glassEffect(.regular.tint(MacroTheme.background.opacity(0.5)), in: .capsule) }
        }
        .overlay { Capsule().strokeBorder(.white.opacity(0.10)).allowsHitTesting(false) }
        .frame(maxWidth: 440)
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tab bar")
    }

    private func tab(_ tab: MacroTab) -> some View {
        let selected = selection == tab
        return Button { selection = tab } label: {
            VStack(spacing: 4) {
                tab.icon(selected: selected).font(.system(size: 20, weight: .medium)).frame(height: 23)
                if !typeSize.isAccessibilitySize {
                    Text(tab.rawValue).font(MacroTypography.text(11, weight: .medium, relativeTo: .caption2))
                        .lineLimit(1).minimumScaleFactor(0.75)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .contentShape(.capsule)
            .background(selected ? MacroTheme.accent.opacity(0.14) : .clear, in: .capsule)
        }
        .buttonStyle(.plain)
        .foregroundStyle(selected ? MacroTheme.accent : MacroTheme.secondary)
        .accessibilityLabel(tab.rawValue)
        .accessibilityIdentifier("tab\(tab.rawValue)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
