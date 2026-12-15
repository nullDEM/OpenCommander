import SwiftUI
import QuickLookThumbnailing
import ImageIO
import OpenCommanderCore

/// Miniatura pliku z Quick Look (zdjęcia, PDF, wideo, dokumenty) — generowana przez system poza wątkiem głównym.
/// Dla plików bez podglądu pokazuje ikonę.
struct ThumbnailView: View {
    let url: URL
    var maxSize: CGFloat = 220
    @State private var image: NSImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
            } else if failed {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().aspectRatio(contentMode: .fit)
                    .frame(width: 64, height: 64)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .frame(maxWidth: maxSize, maxHeight: maxSize)
        .frame(maxWidth: .infinity)
        .task(id: url) { await load() }
        .accessibilityLabel("Podgląd: \(url.lastPathComponent)")
    }

    private func load() async {
        image = nil; failed = false
        guard url.isFileURL else { failed = true; return }
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: maxSize, height: maxSize),
                                                   scale: scale, representationTypes: .thumbnail)
        do {
            let rep = try await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
            if !Task.isCancelled { image = rep.nsImage }
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }
}

/// Wymiary obrazu w pikselach (z nagłówka pliku, bez dekodowania całego obrazu).
enum ImageInfo {
    static func pixelSize(_ url: URL) -> (Int, Int)? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return (w, h)
    }
}
