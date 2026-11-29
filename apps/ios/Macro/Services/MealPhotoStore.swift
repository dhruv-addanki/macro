import Foundation
import ImageIO
import UniformTypeIdentifiers

struct MealPhoto: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
}

struct MealImageInput: Codable, Equatable, Sendable {
    var mimeType: String = "image/jpeg"
    var base64: String
}

// Draft IDs and photo IDs are the only path components. Keeping the manifest
// beside the images preserves existing SwiftData stores without a schema change.
struct MealPhotoStore: Sendable {
    static let limit = 10
    static let maxBytes = 1024 * 1024
    let root: URL

    init(root: URL = URL.applicationSupportDirectory.appendingPathComponent("MealPhotos", isDirectory: true)) {
        self.root = root
    }

    func photos(for draftID: UUID) throws -> [MealPhoto] {
        let manifest = directory(draftID).appendingPathComponent("photos.json")
        guard FileManager.default.fileExists(atPath: manifest.path) else { return [] }
        let photos = try JSONDecoder().decode([MealPhoto].self, from: Data(contentsOf: manifest))
        guard photos.count <= Self.limit, Set(photos.map(\.id)).count == photos.count else {
            throw AIError.message("This draft's photos could not be read. Remove them or cancel this draft and add them again.")
        }
        return photos
    }

    func url(for photo: MealPhoto, draftID: UUID) -> URL {
        directory(draftID).appendingPathComponent("\(photo.id.uuidString).jpg")
    }

    func inputs(for draftID: UUID) throws -> [MealImageInput] {
        try photos(for: draftID).map { photo in
            guard let data = try? Data(contentsOf: url(for: photo, draftID: draftID)),
                  !data.isEmpty, data.count <= Self.maxBytes else {
                throw AIError.message("A draft photo could not be read. Remove it and add the photo again.")
            }
            return MealImageInput(base64: data.base64EncodedString())
        }
    }

    @discardableResult
    func add(_ jpeg: Data, to draftID: UUID) throws -> [MealPhoto] {
        var photos = try photos(for: draftID)
        guard photos.count < Self.limit else { throw AIError.message("You can add up to 10 photos per meal.") }
        guard !jpeg.isEmpty, jpeg.count <= Self.maxBytes,
              let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
              CGImageSourceGetType(source) as String? == UTType.jpeg.identifier else {
            throw AIError.message("The photo could not be prepared. Choose another photo.")
        }
        try FileManager.default.createDirectory(at: directory(draftID), withIntermediateDirectories: true,
                                               attributes: [.protectionKey: FileProtectionType.complete])
        let photo = MealPhoto(id: UUID())
        let file = url(for: photo, draftID: draftID)
        try jpeg.write(to: file, options: [.atomic, .completeFileProtection])
        photos.append(photo)
        do { try save(photos, for: draftID) }
        catch { try? FileManager.default.removeItem(at: file); throw error }
        return photos
    }

    @discardableResult
    func remove(_ photo: MealPhoto, from draftID: UUID) throws -> [MealPhoto] {
        let remaining = try photos(for: draftID).filter { $0.id != photo.id }
        try save(remaining, for: draftID)
        try? FileManager.default.removeItem(at: url(for: photo, draftID: draftID))
        return remaining
    }

    func removeAll(for draftID: UUID) {
        try? FileManager.default.removeItem(at: directory(draftID))
    }

    private func directory(_ draftID: UUID) -> URL {
        root.appendingPathComponent(draftID.uuidString, isDirectory: true)
    }

    private func save(_ photos: [MealPhoto], for draftID: UUID) throws {
        try JSONEncoder().encode(photos).write(to: directory(draftID).appendingPathComponent("photos.json"),
                                              options: [.atomic, .completeFileProtection])
    }

    // ImageIO downsamples before decoding the full image, applies orientation,
    // and re-encodes pixels without carrying EXIF/GPS or other source metadata.
    static func prepare(_ data: Data) throws -> Data {
        guard !data.isEmpty, data.count <= 30 * 1024 * 1024,
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            throw AIError.message("The photo could not be read or is too large. Choose a photo under 30 MB.")
        }
        for dimension in [2048, 1600, 1200, 800] {
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: dimension,
                kCGImageSourceShouldCacheImmediately: true
            ] as CFDictionary) else { break }
            for quality in [0.85, 0.65, 0.45] {
                let output = NSMutableData()
                guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { continue }
                CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
                if CGImageDestinationFinalize(destination), output.length <= maxBytes { return output as Data }
            }
        }
        throw AIError.message("The photo could not be prepared. Try another image.")
    }
}
