// Difference hash (dHash): 9×8 grayscale downsample ⇒ 64-bit fingerprint.
// The app and share extension both use this single implementation so hashes match.

import CoreGraphics
import ImageIO
import Foundation

enum PerceptualHash {
    static let matchThreshold = 6   // max Hamming distance considered a match

    /// Downscales to a 9×8 grayscale bitmap and compares horizontal neighbours:
    /// bit i = 1 if pixel[x][y] > pixel[x+1][y], row-major over the 8×8
    /// comparisons, MSB-first (comparison 0 lands in bit 63). Deterministic for
    /// identical pixels. Returns 0 if the bitmap context cannot be created.
    static func dHash(for image: CGImage) -> UInt64 {
        let width = 9
        let height = 8
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,   // let CoreGraphics choose row alignment
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return 0
        }

        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        guard let rawData = context.data else { return 0 }
        let bytesPerRow = context.bytesPerRow
        let pixels = rawData.bindMemory(to: UInt8.self, capacity: bytesPerRow * height)

        var hash: UInt64 = 0
        var comparisonIndex = 0
        for y in 0..<height {
            let rowOffset = y * bytesPerRow
            for x in 0..<(width - 1) {
                let left = pixels[rowOffset + x]
                let right = pixels[rowOffset + x + 1]
                if left > right {
                    hash |= 1 << UInt64(63 - comparisonIndex)
                }
                comparisonIndex += 1
            }
        }
        return hash
    }

    /// Decodes at thumbnail size (≤64px) via CGImageSource to keep memory low
    /// (share-extension safe). Returns nil if data is not an image.
    static func dHash(forImageData data: Data) -> UInt64? {
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary),
              CGImageSourceGetCount(source) > 0 else {
            return nil
        }

        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 64,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) else {
            return nil
        }
        return dHash(for: thumbnail)
    }

    /// Number of differing bits between two hashes.
    static func hammingDistance(_ a: UInt64, _ b: UInt64) -> Int {
        (a ^ b).nonzeroBitCount
    }
}
