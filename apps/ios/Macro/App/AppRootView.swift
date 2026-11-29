import SwiftUI

struct AppRootView: View {
    @Environment(LocalStore.self) private var store
    @Environment(LoggingController.self) private var logging
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selection = 0
    @State private var selectedDate = DiaryCalendar.key(Date())
    @State private var previousToday = DiaryCalendar.key(Date())
    @State private var undoError: String?
    @State private var loggingDetent: PresentationDetent = .height(542)

    var body: some View {
        @Bindable var logging = logging
        TabView(selection: $selection) {
            Tab("Home", image: selection == 0 ? "NavHomeActive" : "NavHome", value: 0) {
                HomeView(selectedDate: $selectedDate, openProfile: { selection = 2 })
            }
            Tab("Progress", image: selection == 1 ? "NavProgressActive" : "NavProgress", value: 1) {
                NutritionProgressView { date in selectedDate = date; selection = 0 }
            }
            Tab("Profile", image: selection == 2 ? "NavProfileActive" : "NavProfile", value: 2) {
                ProfileView(previousTab: { selection = 1 }, nextTab: { selection = 0 })
            }
        }
        .background(EmeraldBackground())
        .tint(MacroTheme.accent)
        .toolbarColorScheme(.dark, for: .tabBar)
        .toolbarBackground(MacroTheme.panel.opacity(0.85), for: .tabBar)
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
            logging.audio.stop()
            if let draft = logging.draft, !["completed", "canceled"].contains(draft.state) {
                draft.text = logging.text
                if draft.state == "recording" { draft.state = "draft" }
                try? store.save()
            }
        }) {
            VoiceLogSheet(detent: $loggingDetent)
                .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(542), .large], selection: $loggingDetent)
                .presentationDragIndicator(.visible)
                .presentationBackground(.ultraThinMaterial)
                .presentationCornerRadius(36)
                .interactiveDismissDisabled(logging.busy || logging.audio.isRecording)
        }
        .onChange(of: logging.completedDate) { _, date in
            if let date { selectedDate = date; selection = 0 }
        }
        .onChange(of: logging.presented) { _, presented in
            if presented { loggingDetent = typeSize.isAccessibilitySize ? .large : .height(542) }
        }
        .onAppear {
            #if DEBUG
            if RedesignFixtures.enabled {
                let arguments = ProcessInfo.processInfo.arguments
                if arguments.contains("--redesign-progress") { selection = 1 }
                if arguments.contains("--redesign-profile") { selection = 2 }
            }
            #endif
        }
        .onChange(of: scenePhase) { _, phase in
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
