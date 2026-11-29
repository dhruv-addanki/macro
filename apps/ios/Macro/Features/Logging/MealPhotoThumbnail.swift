import SwiftUI
import ImageIO
import UIKit

struct MealPhotoThumbnail: View {
    let url: URL?
    let index: Int
    var remove: () -> Void
    @State private var image: UIImage?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Group {
                if let image { Image(uiImage: image).resizable().scaledToFill() }
                else { Image(systemName: "photo").foregroundStyle(MacroTheme.muted) }
            }
            .frame(width: 96, height: 96)
            .background(MacroTheme.panel).clipped().clipShape(.rect(cornerRadius: 12))
            .accessibilityLabel("Photo \(index + 1)")
            Button(action: remove) {
                Image(systemName: "xmark.circle.fill").symbolRenderingMode(.palette)
                    .font(.system(size: 18))
                    .foregroundStyle(.white, Color.black.opacity(0.7))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Remove photo \(index + 1)")
                .accessibilityIdentifier("removePhoto\(index)")
        }
        .frame(width: 96, height: 96)
        .task(id: url) {
            guard let url else { return }
            let thumbnail = await Task.detached(priority: .userInitiated) {
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil as CGImage? }
                return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: 288,
                    kCGImageSourceCreateThumbnailWithTransform: true
                ] as CFDictionary)
            }.value
            if let thumbnail, !Task.isCancelled { image = UIImage(cgImage: thumbnail) }
        }
    }
}
