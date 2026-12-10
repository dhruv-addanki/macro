import Foundation
import Observation

@MainActor @Observable
final class LoggingController {
    let store: LocalStore
    let configuration: AppConfiguration
    let audio = AudioRecorder()
    private let ai: any MealAI
    private var task: Task<Void, Never>?
    private var operationID = UUID()
    private var clarificationPrompt: String?
    private(set) var photos: [MealPhoto] = []
    private(set) var importingPhotos = false
    var draft: PendingSubmission?
    var text = ""
    var errorMessage: String?
    var busy = false
    var phase = ""
    var presented = false
    var completedDate: String?

    var hasInput: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !photos.isEmpty }
    var hasPendingRecording: Bool { draft?.recordingPath != nil }
    var question: String? { clarificationPrompt == nil ? nil : draft?.question }
    private var awaitingAnswer: Bool { question != nil && text.trimmingCharacters(in: .whitespacesAndNewlines) == clarificationPrompt }
    var canSend: Bool { presented && hasInput && !busy && !importingPhotos && !audio.isRecording && !hasPendingRecording && !awaitingAnswer }
    var sendHint: String? {
        if audio.isRecording { return "Stop recording to add your voice context." }
        if hasPendingRecording { return "Transcribe or discard the recording before sending." }
        if !hasInput { return draft?.targetID == nil ? "Add a photo or describe your meal before sending." : "Describe the change or add a photo before sending." }
        if awaitingAnswer { return "Answer the question in your meal context before sending." }
        return nil
    }

    init(store: LocalStore, configuration: AppConfiguration, ai: any MealAI = AIClient()) {
        self.store = store
        self.configuration = configuration
        self.ai = ai
    }

    func begin(date: String, target: MealLog? = nil, foodIndex: Int? = nil, record: Bool = false) {
        task?.cancel()
        operationID = UUID()
        busy = false
        importingPhotos = false
        phase = ""
        audio.stop()
        errorMessage = nil
        clarificationPrompt = nil
        completedDate = nil
        text = ""
        photos = []
        do {
            draft = try store.beginSubmission(date: date, target: target, foodIndex: foodIndex)
            presented = true
            if record { startRecording() }
        } catch { errorMessage = error.localizedDescription }
    }

    func resume(_ draft: PendingSubmission) {
        task?.cancel()
        operationID = UUID()
        audio.stop()
        busy = false
        importingPhotos = false
        phase = ""
        self.draft = draft
        text = draft.text
        if draft.question != nil, let data = draft.requestData,
           let request = try? JSONDecoder().decode(InterpretRequest.self, from: data), request.editContext != nil {
            clarificationPrompt = request.text
        } else { clarificationPrompt = nil }
        photos = []
        errorMessage = draft.errorMessage
        do { photos = try store.photoStore.photos(for: draft.id) }
        catch { errorMessage = error.localizedDescription }
        presented = true
    }

    func addPhoto(_ data: Data) async throws {
        guard let draft, presented, !busy, !audio.isRecording else { throw CancellationError() }
        let operation = operationID
        let prepared = try await Task.detached(priority: .userInitiated) { try MealPhotoStore.prepare(data) }.value
        try Task.checkCancellation()
        guard isActive(operation, draft) else { throw CancellationError() }
        photos = try store.photoStore.add(prepared, to: draft.id)
        invalidateRequest(draft)
        draft.text = text
        try store.save()
    }

    func beginPhotoImport() -> UUID? {
        guard presented, draft != nil, !busy, !importingPhotos, !audio.isRecording else { return nil }
        operationID = UUID()
        importingPhotos = true
        errorMessage = nil
        return operationID
    }

    func isPhotoImportActive(_ operation: UUID) -> Bool {
        operationID == operation && importingPhotos && presented
    }

    func finishPhotoImport(_ operation: UUID) {
        if operationID == operation { importingPhotos = false }
    }

    func removePhoto(_ photo: MealPhoto) {
        guard let draft, !busy, !importingPhotos, !audio.isRecording else { return }
        do {
            photos = try store.photoStore.remove(photo, from: draft.id)
            invalidateRequest(draft)
            draft.text = text
            try store.save()
        } catch { errorMessage = error.localizedDescription }
    }

    func photoURL(_ photo: MealPhoto) -> URL? {
        draft.map { store.photoStore.url(for: photo, draftID: $0.id) }
    }

    func startRecording() {
        guard let draft, presented, !busy, !importingPhotos, !audio.isRecording else { return }
        guard !hasPendingRecording else {
            errorMessage = "Transcribe or discard the previous recording first."
            return
        }
        task?.cancel()
        errorMessage = nil
        busy = true
        phase = "Starting microphone"
        let operation = UUID()
        operationID = operation
        task = Task {
            defer { if operationID == operation { busy = false; phase = "" } }
            do {
                try await audio.start()
                guard isActive(operation, draft), !Task.isCancelled else { audio.discard(); return }
                if draft.text != text && question == nil { invalidateRequest(draft) }
                draft.text = text
                draft.recordingPath = audio.fileURL?.path
                draft.state = "recording"
                try store.save()
            } catch is CancellationError {
                return
            } catch {
                guard isActive(operation, draft) else { return }
                audio.discard()
                errorMessage = error.localizedDescription
            }
        }
    }

    func transcribeRecording() {
        guard let draft, let path = draft.recordingPath, !busy, !importingPhotos else { return }
        audio.stop()
        errorMessage = nil
        busy = true
        phase = "Transcribing"
        let operation = UUID()
        operationID = operation
        task = Task {
            defer { if operationID == operation { busy = false; phase = "" } }
            do {
                if draft.text != text && question == nil { invalidateRequest(draft) }
                draft.text = text
                draft.state = "transcribing"
                try store.save()
                let file = URL(fileURLWithPath: path)
                let recordingID = UUID(uuidString: file.deletingPathExtension().lastPathComponent) ?? draft.id
                let transcript = try await ai.transcribe(file, id: recordingID, configuration: configuration.snapshot())
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                try Task.checkCancellation()
                guard isActive(operation, draft) else { return }
                guard !transcript.isEmpty else { throw AIError.message("No speech was detected. Record again or type your meal.") }
                let existing = text.trimmingCharacters(in: .whitespacesAndNewlines)
                let combined = existing.isEmpty ? transcript : existing + "\n" + transcript
                guard combined.count <= 8000 else { throw AIError.message("The combined description is too long. Shorten it before adding more voice context.") }
                if question == nil { invalidateRequest(draft) }
                else { draft.state = "draft"; draft.errorMessage = nil }
                draft.text = combined
                draft.recordingPath = nil
                try store.save()
                text = combined
                audio.errorMessage = nil
                try? FileManager.default.removeItem(atPath: path)
            } catch {
                guard isActive(operation, draft), !Task.isCancelled else { return }
                draft.state = "failed"
                draft.errorMessage = error.localizedDescription
                errorMessage = error.localizedDescription
                try? store.save()
            }
        }
    }

    func discardRecording() {
        guard let draft, !busy else { return }
        audio.stop()
        let path = draft.recordingPath
        draft.recordingPath = nil
        draft.state = "draft"
        draft.errorMessage = nil
        do {
            try store.save()
            if let path { try? FileManager.default.removeItem(atPath: path) }
            audio.errorMessage = nil
            errorMessage = nil
        } catch { errorMessage = error.localizedDescription }
    }

    func send() {
        guard let draft, !busy else { return }
        if draft.state == "completed" { presented = false; return }
        guard canSend else { errorMessage = sendHint; return }
        let entered = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard entered.count <= 8000 else { errorMessage = "Shorten your meal description to 8,000 characters or fewer."; return }
        errorMessage = nil
        busy = true
        phase = "Preparing context"
        let operation = UUID()
        operationID = operation
        task = Task {
            defer { if operationID == operation { busy = false; phase = "" } }
            do {
                let config = try configuration.snapshot()
                let photoStore = store.photoStore
                let draftID = draft.id
                let images = try await Task.detached { try photoStore.inputs(for: draftID) }.value
                try Task.checkCancellation()
                guard isActive(operation, draft) else { return }
                let followUp = question
                let useBatch = ai.supportsDiaryEdits && draft.targetID == nil
                if entered != draft.text { invalidateRequest(draft); draft.text = entered }
                var request: InterpretRequest
                if let data = draft.requestData,
                   let cached = try? JSONDecoder().decode(InterpretRequest.self, from: data),
                   cached.history != nil, (cached.editContext != nil) == useBatch, followUp == nil,
                   cached.text == draft.text, (cached.images ?? []) == images {
                    request = cached
                } else {
                    draft.responseData = nil
                    draft.question = nil
                    clarificationPrompt = nil
                    let target = draft.targetID.flatMap(store.log)
                    if let revision = draft.targetRevision, target?.revision != revision { throw DiaryError.staleCorrection }
                    if let index = draft.targetFoodIndex, !(target?.foods.indices.contains(index) ?? false) { throw DiaryError.staleCorrection }
                    request = InterpretRequest(
                        requestID: UUID().uuidString, text: draft.text, selectedDate: draft.selectedDate,
                        captureDate: DiaryCalendar.key(draft.capturedAt, timeZone: TimeZone(identifier: draft.capturedTimeZone) ?? .current),
                        capturedAt: ISO8601DateFormatter().string(from: draft.capturedAt), timeZone: draft.capturedTimeZone,
                        target: target?.context, recentLogs: [], previousQuestion: nil, history: .initial,
                        images: images.isEmpty ? nil : images,
                        editContext: useBatch ? DiaryEditContext(question: followUp) : nil,
                        targetFoodIndex: draft.targetFoodIndex
                    )
                    draft.requestData = try JSONEncoder().encode(request)
                }
                phase = "Estimating"
                draft.state = "estimating"
                try store.save()
                var result: InterpretResult
                if let response = draft.responseData {
                    result = try JSONDecoder().decode(InterpretResult.self, from: response)
                } else {
                    result = try await ai.interpret(request, configuration: config)
                }
                try Task.checkCancellation()
                guard isActive(operation, draft) else { return }
                try result.validate()
                guard result.schemaVersion == (useBatch ? 2 : 1) else { throw DiaryError.invalidFood }
                if result.action == "lookup_history" {
                    guard request.history?.phase == "initial", request.editContext?.phase != .resolved else { throw DiaryError.invalidFood }
                    if let queries = result.historyQueries {
                        request.history = FoodHistory(phase: "resolved", queries: queries, matches: store.foodHistory(matching: queries))
                    }
                    if useBatch {
                        request.editContext = store.diaryEditContext(for: result.editQueries ?? [], question: request.editContext?.question)
                        try fitBatchContext(&request)
                    }
                    request.requestID = UUID().uuidString
                    draft.requestData = try JSONEncoder().encode(request)
                    draft.responseData = nil
                    try store.save()
                    result = try await ai.interpret(request, configuration: config)
                    try Task.checkCancellation()
                    guard isActive(operation, draft) else { return }
                    try result.validate()
                    guard result.schemaVersion == (useBatch ? 2 : 1) else { throw DiaryError.invalidFood }
                }
                if useBatch, result.action == "clarify", let question = result.question {
                    draft.question = question
                    clarificationPrompt = request.text
                    draft.responseData = nil
                    draft.state = "draft"
                    draft.errorMessage = nil
                    try store.save()
                    return
                }
                guard ["create", "update", "batch"].contains(result.action) else { throw DiaryError.invalidFood }
                draft.responseData = try JSONEncoder().encode(result)
                draft.state = "saving"
                phase = "Saving"
                try store.save()
                _ = try store.commit(result, submission: draft)
                photos = []
                let editDate = result.edits?.first.flatMap { edit in
                    request.editContext?.groups.flatMap(\.matches).first { $0.id == edit.mealID }?.date
                }
                completedDate = result.logs.first?.date ?? editDate
                presented = false
            } catch {
                guard isActive(operation, draft), !Task.isCancelled, draft.state != "completed" else { return }
                if case DiaryError.staleCorrection = error, draft.targetID == nil { invalidateRequest(draft) }
                errorMessage = error.localizedDescription
                draft.state = "failed"
                draft.errorMessage = error.localizedDescription
                try? store.save()
            }
        }
    }

    func saveDraft() {
        guard let draft, !["completed", "canceled"].contains(draft.state) else { return }
        audio.stop()
        if draft.text != text && question == nil { invalidateRequest(draft) }
        draft.text = text
        if draft.state == "recording" { draft.state = "draft" }
        do { try store.save() } catch { errorMessage = error.localizedDescription }
    }

    func keepDraft() {
        task?.cancel()
        operationID = UUID()
        busy = false
        importingPhotos = false
        saveDraft()
        presented = false
    }

    func refreshCorrection() {
        guard let draft, let id = draft.targetID, let target = store.log(id) else {
            errorMessage = "This meal no longer exists. Cancel this correction and log a new meal."
            return
        }
        draft.targetRevision = target.revision
        // If the edited food is gone, edit the whole meal instead of guessing at another food.
        if let index = draft.targetFoodIndex, !target.foods.indices.contains(index) { draft.targetFoodIndex = nil }
        invalidateRequest(draft)
        do { try store.save(); errorMessage = nil } catch { errorMessage = error.localizedDescription }
    }

    func cancel() {
        task?.cancel()
        operationID = UUID()
        audio.stop()
        do { if let draft { try store.cancel(draft) } } catch { errorMessage = error.localizedDescription }
        photos = []
        presented = false
        busy = false
        importingPhotos = false
    }

    private func invalidateRequest(_ draft: PendingSubmission) {
        draft.requestData = nil
        draft.responseData = nil
        draft.question = nil
        clarificationPrompt = nil
        draft.errorMessage = nil
        draft.state = "draft"
    }

    private func fitBatchContext(_ request: inout InterpretRequest) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        var context = request
        context.images = nil
        // Keep the server's 128 KiB non-image budget without dropping edit targets.
        while try encoder.encode(context).count > 120 * 1024 {
            guard context.history?.matches.isEmpty == false else { throw DiaryError.invalidFood }
            context.history?.matches.removeLast()
        }
        request.history = context.history
    }

    private func isActive(_ operation: UUID, _ draft: PendingSubmission) -> Bool {
        operationID == operation && self.draft?.id == draft.id && presented && draft.state != "canceled"
    }
}
