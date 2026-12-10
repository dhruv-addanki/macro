import Foundation
import ImageIO
import Testing
import UIKit
@testable import Macro

@MainActor struct PhotoContextTests {
    private func photo(_ color: UIColor = .green) -> Data {
        UIGraphicsImageRenderer(size: CGSize(width: 180, height: 240)).pngData { context in
            color.setFill(); context.fill(CGRect(x: 0, y: 0, width: 180, height: 240))
            "Nutrition Facts\n170 g serving\n100 Calories\nProtein 17 g".draw(in: CGRect(x: 10, y: 10, width: 160, height: 220),
                withAttributes: [.font: UIFont.systemFont(ofSize: 15), .foregroundColor: UIColor.black])
        }
    }

    private func controller(_ store: LocalStore, _ ai: any MealAI) -> LoggingController {
        let config = AppConfiguration()
        config.url = "http://127.0.0.1:4001"
        config.token = "unit-test-token-long-enough"
        return LoggingController(store: store, configuration: config, ai: ai)
    }

    private func finish(_ logging: LoggingController) async throws {
        for _ in 0..<300 {
            if !logging.busy { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("Photo/voice operation did not finish")
    }

    @Test func composerDoesNotRecordAndBlocksEmptyInput() async throws {
        let store = try LocalStore(inMemory: true)
        let ai = PhotoContextAI()
        let logging = controller(store, ai)
        logging.begin(date: "2026-11-29")
        #expect(!logging.audio.isRecording)
        #expect(!logging.canSend)
        logging.text = " \n "
        logging.send()
        #expect(logging.errorMessage?.contains("before sending") == true)
        #expect(await ai.requests.isEmpty)
        #expect(store.logs.isEmpty)
    }

    @Test func tenMaximumSizePhotosFitTheHTTPBodyLimit() throws {
        // Full-size wire fixture with enough base64 slashes to exceed the limit if escaped.
        let slashBytes = 16 * 1024
        var photo = Data(repeating: 0xff, count: slashBytes)
        photo.append(Data(repeating: 0, count: MealPhotoStore.maxBytes - slashBytes))
        let images = Array(repeating: MealImageInput(base64: photo.base64EncodedString()), count: MealPhotoStore.limit)
        let input = InterpretRequest(
            requestID: UUID().uuidString, text: "Two servings from the label", selectedDate: "2026-11-29",
            captureDate: "2026-11-29", capturedAt: "2026-11-29T19:00:00Z", timeZone: "America/New_York",
            target: nil, recentLogs: [], previousQuestion: nil, history: .initial, images: images
        )
        let config = ProxyConfiguration(baseURL: try #require(URL(string: "https://example.test")), token: "test-token")
        let request = try AIClient().interpretationRequest(input, configuration: config)
        let body = try #require(request.httpBody)
        // MAX_MEAL_REQUEST_BYTES in packages/shared/src/schemas/voiceLogging.ts.
        #expect(body.count <= 14_112_112)
        #expect(try JSONDecoder().decode(InterpretRequest.self, from: body).images == images)
    }

    @Test func canceledPhotoImportCannotClearANewerImportsBusyState() throws {
        let store = try LocalStore(inMemory: true)
        let logging = controller(store, PhotoContextAI())
        logging.begin(date: "2026-11-29")
        let canceled = try #require(logging.beginPhotoImport())
        logging.cancel()
        logging.begin(date: "2026-11-29")
        logging.text = "A newer meal"
        let current = try #require(logging.beginPhotoImport())
        #expect(!logging.isPhotoImportActive(canceled))
        logging.finishPhotoImport(canceled)
        #expect(logging.isPhotoImportActive(current))
        #expect(logging.importingPhotos)
        #expect(!logging.canSend)
        logging.finishPhotoImport(current)
        #expect(!logging.importingPhotos)
        #expect(logging.canSend)
    }

    @Test(arguments: [false, true]) func photosCanSubmitAloneOrWithText(withText: Bool) async throws {
        let store = try LocalStore(inMemory: true)
        let ai = PhotoContextAI()
        let logging = controller(store, ai)
        logging.begin(date: "2026-11-29")
        if withText { logging.text = "Two servings from the label." }
        try await logging.addPhoto(photo())
        let draft = try #require(logging.draft)
        let firstPhoto = try #require(logging.photos.first)
        let file = try #require(logging.photoURL(firstPhoto))
        #expect(logging.canSend)
        logging.send()
        try await finish(logging)
        let request = try #require(await ai.requests.first)
        #expect(request.text == (withText ? "Two servings from the label." : ""))
        #expect(request.images?.count == 1)
        #expect(request.images?.first?.mimeType == "image/jpeg")
        #expect(store.logs.count == 1)
        #expect(draft.requestData == nil)
        #expect(try store.photoStore.photos(for: draft.id).isEmpty)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        logging.send()
        #expect(store.logs.count == 1)
    }

    @Test(arguments: [false, true])
    func voiceTranscriptionAppendsWithoutInterpretingAndRetainsPhotos(withPhotos: Bool) async throws {
        let store = try LocalStore(inMemory: true)
        let ai = PhotoContextAI()
        let logging = controller(store, ai)
        logging.begin(date: "2026-11-29")
        logging.text = "Use the nutrition label."
        if withPhotos { try await logging.addPhoto(photo()) }
        let draft = try #require(logging.draft)
        for expectedCount in 1...2 {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).m4a")
            try Data([1, 2, 3]).write(to: file)
            draft.recordingPath = file.path
            try store.save()
            #expect(!logging.canSend)
            logging.transcribeRecording()
            try await finish(logging)
            #expect(await ai.transcriptions.count == expectedCount)
            #expect(await ai.requests.isEmpty)
            #expect(store.logs.isEmpty)
            #expect(!logging.hasPendingRecording)
            #expect(!FileManager.default.fileExists(atPath: file.path))
        }
        #expect(logging.text == "Use the nutrition label.\nI ate two servings.\nI ate two servings.")
        #expect(logging.photos.count == (withPhotos ? 1 : 0))
        #expect(logging.presented)
        logging.send()
        try await finish(logging)
        #expect(await ai.requests.first?.text == logging.text)
        #expect(await ai.requests.first?.images?.count == (withPhotos ? 1 : nil))
        #expect(store.logs.count == 1)
    }

    @Test func failedTranscriptionKeepsRecordingAndTextAndCannotSendUntilResolved() async throws {
        let store = try LocalStore(inMemory: true)
        let ai = PhotoContextAI(transcriptionFailures: 1)
        let logging = controller(store, ai)
        logging.begin(date: "2026-11-29")
        logging.text = "Existing text"
        try await logging.addPhoto(photo())
        let draft = try #require(logging.draft)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).m4a")
        try Data([1, 2, 3]).write(to: file)
        draft.recordingPath = file.path
        try store.save()
        logging.transcribeRecording()
        try await finish(logging)
        #expect(logging.hasPendingRecording)
        #expect(logging.text == "Existing text")
        #expect(logging.photos.count == 1)
        logging.send()
        #expect(await ai.requests.isEmpty)
        logging.transcribeRecording()
        try await finish(logging)
        #expect(logging.text == "Existing text\nI ate two servings.")
        let ids = await ai.transcriptions
        #expect(ids.count == 2 && ids[0] == ids[1])
        #expect(logging.canSend)
        #expect(store.logs.isEmpty)
    }

    @Test func photoDraftSurvivesStoreReopenAndUnchangedRetryUsesSameRequest() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("Macro.store")
        let store = try LocalStore(url: url)
        let ai = PhotoContextAI(estimateFailures: 1)
        let logging = controller(store, ai)
        logging.begin(date: "2026-11-29")
        try await logging.addPhoto(photo())
        logging.send()
        try await finish(logging)
        #expect(logging.draft?.state == "failed")
        logging.keepDraft()
        let reopened = try LocalStore(url: url)
        let resumed = controller(reopened, ai)
        resumed.resume(try #require(reopened.drafts.first))
        #expect(resumed.photos.count == 1)
        resumed.send()
        try await finish(resumed)
        let requests = await ai.requests
        #expect(requests.count == 2)
        #expect(requests[0].requestID == requests[1].requestID)
        #expect(requests[0].images == requests[1].images)
        #expect(reopened.logs.count == 1)
    }

    @Test func discardingFailedRecordingKeepsOtherContextAndUnblocksSend() async throws {
        let store = try LocalStore(inMemory: true)
        let ai = PhotoContextAI(transcriptionFailures: 1)
        let logging = controller(store, ai)
        logging.begin(date: "2026-11-29")
        logging.text = "Use this label instead"
        try await logging.addPhoto(photo())
        let draft = try #require(logging.draft)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).m4a")
        try Data([1, 2, 3]).write(to: file)
        draft.recordingPath = file.path
        try store.save()
        logging.transcribeRecording()
        try await finish(logging)
        #expect(logging.hasPendingRecording)
        #expect(!logging.canSend)
        logging.discardRecording()
        #expect(!logging.hasPendingRecording)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(logging.canSend)
        #expect(logging.photos.count == 1)
        #expect(logging.text == "Use this label instead")
        logging.send()
        try await finish(logging)
        #expect(await ai.requests.count == 1)
        #expect(store.logs.count == 1)
    }

    @Test func changingPhotosInvalidatesRequestAndCachedResponseEvenAfterSwipeDismissal() async throws {
        let store = try LocalStore(inMemory: true)
        let ai = PhotoContextAI(estimateFailures: 1)
        let logging = controller(store, ai)
        logging.begin(date: "2026-11-29")
        logging.text = "Meal context"
        try await logging.addPhoto(photo())
        logging.send()
        try await finish(logging)
        let draft = try #require(logging.draft)
        let oldRequest = try JSONDecoder().decode(InterpretRequest.self, from: #require(draft.requestData))
        draft.responseData = try JSONEncoder().encode(InterpretResult(action: "create", logs: [PhotoContextAI.log(draft.selectedDate)]))
        // Bypass controller invalidation to verify the request's content guard,
        // not just the normal remove/add UI handlers.
        _ = try store.photoStore.add(MealPhotoStore.prepare(photo(.yellow)), to: draft.id)
        logging.presented = false
        logging.saveDraft()
        logging.resume(draft)
        logging.send()
        try await finish(logging)
        let requests = await ai.requests
        #expect(requests.count == 2)
        #expect(requests.last?.requestID != oldRequest.requestID)
        #expect(requests.last?.images?.count == 2)
        #expect(store.logs.count == 1)
    }

    @Test func deletingAllPhotosAndTextCannotReuseOldContext() async throws {
        let store = try LocalStore(inMemory: true)
        let ai = PhotoContextAI(estimateFailures: 1)
        let logging = controller(store, ai)
        logging.begin(date: "2026-11-29")
        logging.text = "Old context"
        try await logging.addPhoto(photo())
        logging.send()
        try await finish(logging)
        logging.removePhoto(try #require(logging.photos.first))
        logging.text = ""
        logging.send()
        #expect(!logging.canSend)
        #expect(await ai.requests.count == 1)
        #expect(store.logs.isEmpty)
    }

    @Test func photoCorrectionUpdatesTheTargetWithoutDuplicatingIt() async throws {
        let store = try LocalStore(inMemory: true)
        try store.addManual(PhotoContextAI.log("2026-11-29"))
        let original = try #require(store.logs.first)
        let ai = PhotoContextAI()
        let logging = controller(store, ai)
        logging.begin(date: original.dateKey, target: original)
        try await logging.addPhoto(photo())
        logging.send()
        try await finish(logging)
        #expect(await ai.requests.first?.target?.id == original.id.uuidString)
        #expect(await ai.requests.first?.images?.count == 1)
        #expect(store.logs.count == 1)
        #expect(original.revision == 1)
        try store.undo()
        #expect(store.logs.count == 1)
    }

    @Test func foodEditReplacesOnlyTheTappedFoodInPlace() async throws {
        let store = try LocalStore(inMemory: true)
        let food = { (name: String, calories: Double) in
            FoodComponent(name: name, portion: "1 serving", nutrition: Nutrition(calories: calories, proteinG: 1, fatG: 1, carbsG: 1))
        }
        let breakfast = ProposedLog(date: "2026-11-29", title: "Toast and cortado", foods: [food("Toast", 120), food("Cortado", 60), food("Muffin", 300)], assumptions: ["Toast is white bread"])
        try store.addManual(breakfast)
        let original = try #require(store.logs.first)
        let ai = FoodEditAI()
        let logging = controller(store, ai)
        logging.begin(date: original.dateKey, target: original, foodIndex: 1)
        logging.text = "Can you actually make this cortado a flat white?"
        logging.send()
        try await finish(logging)
        let request = try #require(await ai.requests.first)
        #expect(request.targetFoodIndex == 1)
        #expect(request.target?.id == original.id.uuidString)
        #expect(store.logs.count == 1)
        #expect(original.foods.map(\.name) == ["Toast", "Flat white", "Muffin"])
        #expect(original.foods[0] == breakfast.foods[0] && original.foods[2] == breakfast.foods[2])
        #expect(original.title == "Toast and flat white")
        #expect(original.dateKey == "2026-11-29")
        #expect(original.assumptions == ["Toast is white bread", "12 fl oz flat white with whole milk"])
        #expect(store.undoAction?.label == "Food updated")
        try store.undo()
        #expect(store.logs.first?.foods.map(\.name) == ["Toast", "Cortado", "Muffin"])
    }

    @Test func foodEditRejectsAMissingFood() throws {
        let store = try LocalStore(inMemory: true)
        try store.addManual(PhotoContextAI.log("2026-11-29"))
        let meal = try #require(store.logs.first)
        #expect(throws: DiaryError.missingTarget) { _ = try store.beginSubmission(date: meal.dateKey, target: meal, foodIndex: 3) }
        #expect(throws: DiaryError.staleCorrection) {
            _ = try LocalStore.replacingFood(at: 1, in: meal.proposal, with: PhotoContextAI.log("2026-11-29"))
        }
    }

    @Test func missingPhotoCannotSilentlyFallBackToTextOnly() async throws {
        let store = try LocalStore(inMemory: true)
        let ai = PhotoContextAI()
        let logging = controller(store, ai)
        logging.begin(date: "2026-11-29")
        logging.text = "Use the attached label"
        try await logging.addPhoto(photo())
        let photo = try #require(logging.photos.first)
        try FileManager.default.removeItem(at: #require(logging.photoURL(photo)))
        logging.send()
        try await finish(logging)
        #expect(await ai.requests.isEmpty)
        #expect(store.logs.isEmpty)
        #expect(logging.errorMessage?.contains("Remove it") == true)
    }

    @Test func canceledTranscriptionCannotAppendToANewerDraft() async throws {
        let store = try LocalStore(inMemory: true)
        let ai = PhotoContextAI(transcriptionDelay: true)
        let logging = controller(store, ai)
        logging.begin(date: "2026-11-29")
        let previous = try #require(logging.draft)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).m4a")
        try Data([1, 2, 3]).write(to: file)
        previous.recordingPath = file.path
        try store.save()
        logging.transcribeRecording()
        for _ in 0..<100 {
            if await ai.transcriptions.count == 1 { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(await ai.transcriptions.count == 1)
        logging.cancel()
        logging.begin(date: "2026-11-29")
        logging.text = "A newer meal"
        try await Task.sleep(for: .milliseconds(150))
        #expect(logging.text == "A newer meal")
        #expect(previous.state == "canceled")
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(await ai.requests.isEmpty)
    }

    @Test func cancelAndClearRemoveDraftPhotosButKeepMealsAndGoalsUntilExplicitClear() async throws {
        let store = try LocalStore(inMemory: true)
        try store.addManual(PhotoContextAI.log("2026-11-28"))
        try store.setGoal(Nutrition(calories: 2200))
        let logging = controller(store, PhotoContextAI())
        logging.begin(date: "2026-11-29")
        try await logging.addPhoto(photo())
        let firstID = try #require(logging.draft?.id)
        logging.cancel()
        #expect(try store.photoStore.photos(for: firstID).isEmpty)
        #expect(store.logs.count == 1 && store.goals.count == 1)
        logging.begin(date: "2026-11-29")
        try await logging.addPhoto(photo())
        let nextID = try #require(logging.draft?.id)
        try store.clearData()
        #expect(try store.photoStore.photos(for: nextID).isEmpty)
        #expect(store.logs.isEmpty)
    }

    @Test func capsPhotosAndStripsMetadataAndRejectsUnreadableImages() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let photoStore = MealPhotoStore(root: folder)
        let id = UUID()
        let original = try #require(CGImageSourceCreateWithData(photo() as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(original, 0, nil))
        let metadata = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(metadata, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, [kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 10.0, kCGImagePropertyGPSLongitude: 10.0], kCGImagePropertyOrientation: 6] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        let prepared = try MealPhotoStore.prepare(metadata as Data)
        #expect(prepared.count <= MealPhotoStore.maxBytes)
        let source = try #require(CGImageSourceCreateWithData(prepared as CFData, nil))
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect(properties[kCGImagePropertyGPSDictionary] == nil)
        #expect(properties[kCGImagePropertyPixelWidth] as? Int == image.height)
        #expect(properties[kCGImagePropertyPixelHeight] as? Int == image.width)
        for _ in 0..<10 { try photoStore.add(prepared, to: id) }
        #expect(throws: (any Error).self) { try photoStore.add(prepared, to: id) }
        #expect(try photoStore.photos(for: id).count == 10)
        let removed = try #require(photoStore.photos(for: id).first)
        try photoStore.remove(removed, from: id)
        #expect(!FileManager.default.fileExists(atPath: photoStore.url(for: removed, draftID: id).path))
        #expect(try photoStore.photos(for: id).count == 9)
        #expect(throws: (any Error).self) { try MealPhotoStore.prepare(Data("not an image".utf8)) }
    }
}

private actor PhotoContextAI: MealAI {
    var requests: [InterpretRequest] = []
    var transcriptions: [UUID] = []
    var estimateFailures: Int
    var transcriptionFailures: Int
    let transcriptionDelay: Bool
    init(estimateFailures: Int = 0, transcriptionFailures: Int = 0, transcriptionDelay: Bool = false) {
        self.estimateFailures = estimateFailures
        self.transcriptionFailures = transcriptionFailures
        self.transcriptionDelay = transcriptionDelay
    }
    nonisolated static func log(_ date: String) -> ProposedLog {
        ProposedLog(date: date, title: "Yogurt", foods: [FoodComponent(name: "Yogurt", portion: "170 g", nutrition: Nutrition(calories: 100, proteinG: 17, fatG: 0, carbsG: 8))], assumptions: [])
    }
    func interpret(_ input: InterpretRequest, configuration: ProxyConfiguration) async throws -> InterpretResult {
        requests.append(input)
        if estimateFailures > 0 { estimateFailures -= 1; throw AIError.message("Test estimate failure") }
        if let target = input.target {
            return InterpretResult(action: "update", logs: [Self.log(target.date)], targetLogID: target.id, expectedRevision: target.revision)
        }
        return InterpretResult(action: "create", logs: [Self.log(input.selectedDate)])
    }
    func transcribe(_ file: URL, id: UUID, configuration: ProxyConfiguration) async throws -> String {
        transcriptions.append(id)
        if transcriptionDelay { try? await Task.sleep(for: .milliseconds(100)) }
        if transcriptionFailures > 0 { transcriptionFailures -= 1; throw AIError.message("Test transcription failure") }
        return "I ate two servings."
    }
}

private actor FoodEditAI: MealAI {
    var requests: [InterpretRequest] = []
    func interpret(_ input: InterpretRequest, configuration: ProxyConfiguration) async throws -> InterpretResult {
        requests.append(input)
        guard let target = input.target, input.targetFoodIndex != nil else { throw AIError.message("Expected a food edit") }
        let flatWhite = FoodComponent(name: "Flat white", portion: "12 fl oz", nutrition: Nutrition(calories: 170, proteinG: 9, fatG: 9, carbsG: 13))
        let log = ProposedLog(date: target.date, title: "Toast and flat white", foods: [flatWhite], assumptions: ["12 fl oz flat white with whole milk"])
        return InterpretResult(action: "update", logs: [log], targetLogID: target.id, expectedRevision: target.revision)
    }
    func transcribe(_ file: URL, id: UUID, configuration: ProxyConfiguration) async throws -> String { "Make it a flat white." }
}
