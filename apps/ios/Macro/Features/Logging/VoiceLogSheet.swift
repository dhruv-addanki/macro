import SwiftUI
import PhotosUI
import AVFoundation
import UIKit

struct VoiceLogSheet: View {
    @Binding var detent: PresentationDetent
    @Environment(LoggingController.self) private var logging
    @Environment(LocalStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var libraryPresented = false
    @State private var cameraPresented = false
    @State private var cameraDenied = false
    @State private var selectedPhotos: [PhotosPickerItem] = []
    @FocusState private var editorFocused: Bool

    private var previewRecording: Bool {
        #if DEBUG
        RedesignFixtures.enabled && ProcessInfo.processInfo.arguments.contains("--redesign-voice")
        #else
        false
        #endif
    }
    private var recording: Bool { logging.audio.isRecording || previewRecording }
    private var captureDisabled: Bool { logging.busy || logging.importingPhotos || recording }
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
                VStack(spacing: 20) {
                    if let draft = logging.draft {
                        Text(DiaryCalendar.title(draft.selectedDate))
                            .font(MacroTypography.text(14, weight: .medium)).foregroundStyle(MacroTheme.muted)
                    }
                    if let target = logging.draft?.targetID.flatMap(store.log) {
                        editingTarget(target)
                    }
                    contextActions
                    if !logging.photos.isEmpty { photoStrip }
                    if recording { recordingStatus; waveform }
                    if logging.busy || logging.importingPhotos {
                        HStack(spacing: 12) {
                            SwiftUI.ProgressView().tint(MacroTheme.accent)
                            Text(logging.importingPhotos ? "Preparing photos" : logging.phase)
                        }.font(MacroTypography.text(14)).frame(maxWidth: .infinity)
                            .accessibilityIdentifier("loggingProgress")
                    }
                    if let question = logging.question {
                        Label(question, systemImage: "questionmark.bubble")
                            .font(MacroTypography.text(15, weight: .medium)).frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14).macroPanel().accessibilityIdentifier("mealClarification")
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        SectionCaption(title: "Meal context")
                        TextEditor(text: $logging.text)
                            .font(MacroTypography.text(17)).scrollContentBackground(.hidden)
                            .frame(height: 128).padding(12).macroPanel()
                            .focused($editorFocused)
                            .accessibilityLabel("Meal description").accessibilityIdentifier("mealDescription")
                            .disabled(captureDisabled)
                    }
                    if logging.hasPendingRecording && !recording && !logging.busy {
                        HStack(spacing: 20) {
                            Button("Transcribe recording", systemImage: "waveform") { logging.transcribeRecording() }
                                .accessibilityIdentifier("transcribeRecording")
                            Button("Discard", systemImage: "trash", role: .destructive) { logging.discardRecording() }
                                .accessibilityIdentifier("discardRecording")
                        }.font(MacroTypography.text(14)).frame(minHeight: 44)
                    }
                    if let message = logging.errorMessage {
                        ErrorLabel(message: message)
                        if logging.draft?.targetID != nil {
                            Button("Use latest meal", systemImage: "arrow.clockwise") { logging.refreshCorrection() }
                                .font(MacroTypography.text(14)).frame(minHeight: 44).disabled(logging.busy)
                        }
                    }
                    if let message = logging.audio.errorMessage { ErrorLabel(message: message) }
                }.padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 16)
                    .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) { sendControls }
            .background(MacroTheme.background.opacity(0.9))
            .foregroundStyle(MacroTheme.primary).font(MacroTypography.text(16)).tint(MacroTheme.accent)
            .navigationTitle(sheetTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(sheetTitle)
                        .font(MacroTypography.text(16, weight: .semibold))
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button { logging.cancel() } label: { Image("Close") }.accessibilityLabel("Cancel")
                }
                ToolbarItem(placement: .keyboard) {
                    Button("Done", systemImage: "keyboard.chevron.compact.down") { editorFocused = false }
                }
            }
            .photosPicker(isPresented: $libraryPresented, selection: $selectedPhotos,
                          maxSelectionCount: max(1, MealPhotoStore.limit - logging.photos.count),
                          selectionBehavior: .ordered, matching: .images)
            .task(id: selectedPhotos) { await importSelectedPhotos() }
            .fullScreenCover(isPresented: $cameraPresented) {
                PhotoCaptureView(captured: { data in
                    cameraPresented = false
                    Task { await importCameraPhoto(data) }
                }, canceled: { cameraPresented = false }, failed: { message in
                    cameraPresented = false
                    logging.errorMessage = message
                }).ignoresSafeArea()
            }
            .alert("Camera access is off", isPresented: $cameraDenied) {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Allow camera access in Settings, or choose a photo from your library.") }
            .onChange(of: editorFocused) { _, focused in if focused { detent = .large } }
            .onChange(of: logging.question, initial: true) { _, question in if question != nil { detent = .large } }
            .onChange(of: logging.photos.count, initial: true) { _, count in if count > 0 { detent = .large } }
            .onChange(of: logging.audio.isRecording) { wasRecording, isRecording in
                if isRecording { editorFocused = false; detent = .large }
                if wasRecording && !isRecording && logging.hasPendingRecording && !logging.busy && logging.presented {
                    logging.transcribeRecording()
                }
            }
        }
    }

    private var sheetTitle: String {
        guard let draft = logging.draft, draft.targetID != nil else { return "Log meal" }
        return draft.targetFoodIndex == nil ? "Edit meal" : "Edit food"
    }

    /// Shows exactly what the request will change, so "make this a flat white" has an obvious "this".
    private func editingTarget(_ meal: MealLog) -> some View {
        let food = logging.draft?.targetFoodIndex.flatMap { meal.foods.indices.contains($0) ? meal.foods[$0] : nil }
        return VStack(alignment: .leading, spacing: 4) {
            Text(food == nil ? "Editing this meal" : "Editing this food").font(MacroTypography.text(12, relativeTo: .caption))
                .foregroundStyle(MacroTheme.muted)
            Text(food?.name ?? meal.title).font(MacroTypography.text(17, weight: .medium))
            Text(food.map { "\($0.portion) · \($0.nutrition.calories.roundedText) kcal · in \(meal.title)" }
                 ?? "\(meal.foods.count) \(meal.foods.count == 1 ? "food" : "foods") · \(meal.nutrition.calories.roundedText) kcal")
                .font(MacroTypography.text(12, relativeTo: .caption)).foregroundStyle(MacroTheme.muted)
            Text("Say, type or photograph what to change. It replaces \(food == nil ? "this meal" : "just this food") in place.")
                .font(MacroTypography.text(12, relativeTo: .caption)).foregroundStyle(MacroTheme.secondary).padding(.top, 4)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(14).macroPanel()
            .accessibilityElement(children: .combine).accessibilityIdentifier("editingTarget")
    }

    private var contextActions: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            Menu {
                Button("Photo Library", systemImage: "photo.on.rectangle") { editorFocused = false; libraryPresented = true }
                Button("Take Photo", systemImage: "camera") { editorFocused = false; Task { await openCamera() } }
            } label: {
                Label("Add photos", systemImage: "photo.badge.plus").frame(maxWidth: .infinity, minHeight: 52)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).macroGlass(radius: 16).accessibilityIdentifier("addPhotos")
                .disabled(captureDisabled || logging.photos.count >= MealPhotoStore.limit)
            if recording {
                Button { logging.transcribeRecording() } label: {
                    Label("Stop recording", systemImage: "stop.fill").frame(maxWidth: .infinity, minHeight: 52)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).macroGlass(radius: 16).accessibilityIdentifier("stopRecording")
            } else {
                Button { editorFocused = false; logging.startRecording() } label: {
                    Label("Add voice context", systemImage: "mic").frame(maxWidth: .infinity, minHeight: 52)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).macroGlass(radius: 16).accessibilityIdentifier("recordMeal")
                    .disabled(captureDisabled || logging.hasPendingRecording)
            }
        }.font(MacroTypography.text(14, weight: .medium))
    }

    private var photoStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Photos · \(logging.photos.count)/\(MealPhotoStore.limit)")
                .font(MacroTypography.text(12, relativeTo: .caption)).foregroundStyle(MacroTheme.secondary)
                .accessibilityIdentifier("photoCount")
            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    ForEach(Array(logging.photos.enumerated()), id: \.element.id) { index, photo in
                        MealPhotoThumbnail(url: logging.photoURL(photo), index: index) { logging.removePhoto(photo) }
                            .disabled(captureDisabled)
                    }
                }
            }.scrollIndicators(.hidden)
        }
    }

    private var recordingStatus: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Circle().fill(MacroTheme.accent).frame(width: 10, height: 10)
                Text("Recording · \(previewRecording ? "0:12" : "\(Int(logging.audio.duration) / 60):\(String(format: "%02d", Int(logging.audio.duration) % 60))")")
                    .font(MacroTypography.mono(14, weight: .medium))
            }.foregroundStyle(MacroTheme.accent).padding(.horizontal, 15).padding(.vertical, 8).macroGlass(radius: 24)
            HStack(spacing: 6) {
                Image("Microphone").foregroundStyle(MacroTheme.accent)
                Text(previewRecording ? "iPhone Microphone" : logging.audio.inputName)
            }.font(MacroTypography.text(12, relativeTo: .caption)).foregroundStyle(MacroTheme.secondary)
                .accessibilityIdentifier("recordingInput")
        }
    }

    private var waveform: some View {
        HStack(spacing: 3.5) {
            ForEach(Array(waveformLevels.enumerated()), id: \.offset) { _, level in
                Capsule().fill(level > 0.06 ? MacroTheme.accent : MacroTheme.muted.opacity(0.4))
                    .frame(maxWidth: 6).frame(height: max(4, min(56, level * 56)))
            }
        }.frame(maxWidth: .infinity).frame(height: 80).padding(.horizontal, 16).macroPanel()
            .accessibilityHidden(true)
    }

    private var sendControls: some View {
        VStack(spacing: 4) {
            if let hint = logging.sendHint {
                Text(hint).font(MacroTypography.text(12, relativeTo: .caption)).foregroundStyle(MacroTheme.muted)
                    .multilineTextAlignment(.center).accessibilityIdentifier("sendHint")
            }
            Button { editorFocused = false; logging.send() } label: {
                Label(logging.hasInput ? "Send prompt" : "Add context to send", systemImage: "arrow.up")
                    .foregroundStyle(logging.canSend && !recording ? MacroTheme.actionInk : MacroTheme.primary)
                    .frame(maxWidth: .infinity).padding(.horizontal, 12)
            }.buttonStyle(PrimaryActionStyle()).accessibilityIdentifier("sendMeal")
                .disabled(!logging.canSend || recording).opacity(logging.canSend && !recording ? 1 : 0.65)
            Button { editorFocused = false; logging.keepDraft() } label: {
                Label("Keep draft", systemImage: "doc").frame(minHeight: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).font(MacroTypography.text(14, weight: .medium)).foregroundStyle(MacroTheme.muted)
                .accessibilityIdentifier("keepMealDraft").disabled(logging.importingPhotos)
        }.padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 8)
            .background(MacroTheme.background.opacity(0.96))
    }

    private func importSelectedPhotos() async {
        guard !selectedPhotos.isEmpty, let operation = logging.beginPhotoImport() else { return }
        defer { logging.finishPhotoImport(operation); selectedPhotos = [] }
        for item in selectedPhotos {
            do {
                try Task.checkCancellation()
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    throw AIError.message("A selected photo could not be loaded. Try downloading it in Photos first.")
                }
                guard logging.isPhotoImportActive(operation) else { return }
                try await logging.addPhoto(data)
            } catch is CancellationError { return }
            catch {
                guard !Task.isCancelled, logging.isPhotoImportActive(operation) else { return }
                logging.errorMessage = error.localizedDescription
            }
        }
    }

    private func importCameraPhoto(_ data: Data) async {
        guard let operation = logging.beginPhotoImport() else { return }
        defer { logging.finishPhotoImport(operation) }
        do { try await logging.addPhoto(data) }
        catch is CancellationError { return }
        catch {
            if logging.isPhotoImportActive(operation) { logging.errorMessage = error.localizedDescription }
        }
    }

    private func openCamera() async {
        let draftID = logging.draft?.id
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            logging.errorMessage = "A camera is not available on this device. Choose Photo Library instead."
            return
        }
        let allowed = await AVCaptureDevice.requestAccess(for: .video)
        guard !Task.isCancelled, logging.presented, logging.draft?.id == draftID else { return }
        if allowed { cameraPresented = true }
        else { cameraDenied = true }
    }
}
