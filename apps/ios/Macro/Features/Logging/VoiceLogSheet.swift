import SwiftUI

struct VoiceLogSheet: View {
    @Binding var detent: PresentationDetent
    @Environment(LoggingController.self) private var logging
    @Environment(LocalStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var typing = false
    @FocusState private var editorFocused: Bool

    private var previewRecording: Bool {
        #if DEBUG
        RedesignFixtures.enabled && ProcessInfo.processInfo.arguments.contains("--redesign-voice")
        #else
        false
        #endif
    }
    private var recording: Bool { logging.audio.isRecording || previewRecording }
    private var waveformLevels: [Double] {
        #if DEBUG
        if previewRecording { return RedesignFixtures.waveform }
        #endif
        return logging.audio.levels
    }

    var body: some View {
        @Bindable var logging = logging
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    if let draft = logging.draft {
                        Text(DiaryCalendar.title(draft.selectedDate))
                            .font(MacroTypography.text(16, weight: .medium)).foregroundStyle(MacroTheme.muted)
                    }
                    if let target = logging.draft?.targetID.flatMap(store.log) {
                        Text("Correcting \(target.title)").font(MacroTypography.text(14, weight: .medium))
                    }
                    if logging.busy {
                        VStack(spacing: 16) {
                            SwiftUI.ProgressView().controlSize(.large).tint(MacroTheme.accent)
                            Text(logging.phase).font(MacroTypography.text(18, weight: .medium))
                        }.frame(maxWidth: .infinity).padding(.vertical, 24)
                            .accessibilityIdentifier("loggingProgress")
                    } else if recording {
                        VStack(spacing: 12) {
                            HStack(spacing: 8) {
                                Circle().fill(MacroTheme.accent).frame(width: 10, height: 10)
                                Text("Recording · \(Text(previewRecording ? "0:12" : "\(Int(logging.audio.duration) / 60):\(String(format: "%02d", Int(logging.audio.duration) % 60))").font(MacroTypography.mono(16, weight: .medium)))")
                                    .font(MacroTypography.text(16, weight: .medium))
                            }.foregroundStyle(MacroTheme.accent).padding(.horizontal, 15).padding(.vertical, 8)
                                .macroGlass(radius: 24)
                            HStack(spacing: 6) {
                                Image("Microphone").foregroundStyle(MacroTheme.accent)
                                Text(previewRecording ? "iPhone Microphone" : logging.audio.inputName)
                            }.font(MacroTypography.text(12, relativeTo: .caption)).foregroundStyle(MacroTheme.secondary)
                                .accessibilityIdentifier("recordingInput")
                        }
                        waveform.padding(.top, 8)
                    }
                    if typing || !logging.text.isEmpty || (!recording && logging.draft?.recordingPath == nil) {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionCaption(title: "Meal description")
                            TextEditor(text: $logging.text)
                                .font(MacroTypography.text(17)).scrollContentBackground(.hidden)
                                .frame(height: 160).padding(12).macroPanel()
                                .focused($editorFocused)
                                .accessibilityLabel("Meal description").accessibilityIdentifier("mealDescription")
                                .disabled(logging.busy)
                        }
                    }
                    if let message = logging.errorMessage {
                        ErrorLabel(message: message)
                        if logging.draft?.targetID != nil {
                            Button("Use latest meal", systemImage: "arrow.clockwise") { logging.refreshCorrection() }
                                .font(MacroTypography.text(14)).frame(minHeight: 44)
                        }
                    }
                    if let message = logging.audio.errorMessage { ErrorLabel(message: message) }
                    if logging.draft?.recordingPath != nil && !recording && logging.text.isEmpty && !logging.busy {
                        Label("Recording ready", systemImage: "waveform").font(MacroTypography.text(14)).foregroundStyle(MacroTheme.secondary)
                    }
                }.padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 16)
                    .frame(maxWidth: .infinity)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !logging.busy { controls.padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 12) }
            }
            .background(MacroTheme.background.opacity(0.83))
            .foregroundStyle(MacroTheme.primary)
            .font(MacroTypography.text(16))
            .tint(MacroTheme.accent)
            .navigationTitle(logging.draft?.targetID == nil ? "Log meal" : "Correct meal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(logging.draft?.targetID == nil ? "Log meal" : "Correct meal").font(MacroTypography.text(16, weight: .semibold))
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button { logging.cancel() } label: { Image("Close") }.accessibilityLabel("Cancel")
                }
                ToolbarItem(placement: .keyboard) {
                    Button("Done", systemImage: "keyboard.chevron.compact.down") { editorFocused = false }
                }
            }
            .onAppear { typing = !recording && logging.draft?.recordingPath == nil }
            .onChange(of: recording) { _, value in if value { typing = false; editorFocused = false } }
            .onChange(of: editorFocused) { _, focused in
                if focused { detent = .large }
            }
        }
    }

    private var waveform: some View {
        HStack(spacing: 3.5) {
            ForEach(Array(waveformLevels.enumerated()), id: \.offset) { _, level in
                Capsule().fill(level > 0.06 ? MacroTheme.accent : MacroTheme.muted.opacity(0.4))
                    .frame(maxWidth: 6).frame(height: max(4, min(56, level * 56)))
            }
        }.frame(maxWidth: .infinity).frame(height: 96).padding(.horizontal, 16).macroPanel()
            .accessibilityHidden(true)
    }

    private var controls: some View {
        VStack(spacing: 16) {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 16))
            layout {
                Button {
                    logging.stopRecording(); typing = true; editorFocused = true
                } label: { Image("Keyboard").frame(width: 56, height: 56).contentShape(Circle()) }
                    .buttonStyle(.plain).macroGlass(radius: 28).accessibilityLabel("Type meal")
                Button {
                    editorFocused = false
                    logging.send()
                } label: {
                    Label(recording ? "Stop and send" : "Log meal", systemImage: recording ? "stop.fill" : "arrow.up")
                        .frame(maxWidth: .infinity).padding(.horizontal, 12)
                }.buttonStyle(PrimaryActionStyle()).accessibilityIdentifier("sendMeal")
                if !recording {
                    Button { editorFocused = false; typing = false; logging.startRecording() } label: {
                        Image(systemName: "mic").frame(width: 56, height: 56).contentShape(Circle())
                    }.buttonStyle(.plain).macroGlass(radius: 28).accessibilityLabel("Record meal").accessibilityIdentifier("recordMeal")
                }
            }
            Button { editorFocused = false; logging.keepDraft() } label: {
                HStack(spacing: 8) { Image("Draft"); Text("Keep draft") }.frame(minHeight: 44)
            }.buttonStyle(.plain).font(MacroTypography.text(16, weight: .medium)).foregroundStyle(MacroTheme.muted)
        }
    }
}
