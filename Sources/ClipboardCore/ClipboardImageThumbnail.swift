#if os(macOS)
import Foundation
import ImageIO
import UniformTypeIdentifiers

extension ClipboardEntry {
    package func imageThumbnail(maxPixelSize: Int) async -> CGImage? {
        guard maxPixelSize > 0 else { return nil }
        let preferredTypes = [UTType.png.identifier, UTType.tiff.identifier]
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        let thumbnailOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ] as CFDictionary

        for item in items {
            let otherImageTypes = item.keys.filter {
                !preferredTypes.contains($0) && UTType($0)?.conforms(to: .image) == true
            }.sorted()
            for type in preferredTypes + otherImageTypes {
                guard !Task.isCancelled else { return nil }
                guard let bytes = item[type],
                      let source = CGImageSourceCreateWithData(bytes as CFData, sourceOptions),
                      let format = CGImageSourceGetType(source),
                      UTType(format as String)?.conforms(to: .image) == true else { continue }
                if let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions) {
                    return thumbnail
                }
            }
        }
        return nil
    }
}
#endif
