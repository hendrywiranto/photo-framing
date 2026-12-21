import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum OutputFormat: String, CaseIterable, Identifiable {
    case original = "Same as original (max quality)"
    case png = "PNG (lossless)"
    var id: Self { self }
}

enum FrameError: LocalizedError {
    case cannotRead, cannotDraw, cannotWrite

    var errorDescription: String? {
        switch self {
        case .cannotRead: "Could not read image"
        case .cannotDraw: "Could not draw framed image"
        case .cannotWrite: "Could not write output file"
        }
    }
}

/// Adds a white square frame around a photo without resampling it:
/// the original pixels are copied 1:1 onto a larger white canvas.
enum Framer {
    /// Default white border on each side, as a fraction of the photo's long edge.
    /// The short edge gets extra white so the result is square.
    static let defaultPaddingRatio: CGFloat = 0.02

    static func isImage(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return type.conforms(to: .image)
    }

    static func thumbnail(_ url: URL, maxPixels: Int = 480) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }

    /// Frames `input` and writes `<name>_framed.<ext>` into `dir`. Returns the output URL.
    @discardableResult
    static func frame(_ input: URL, into dir: URL, format: OutputFormat,
                      paddingRatio: CGFloat = defaultPaddingRatio) throws -> URL {
        guard let src = CGImageSourceCreateWithURL(input as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let srcType = CGImageSourceGetType(src) as String?,
              let image = CGImageSourceCreateImageAtIndex(src, 0, nil)
        else { throw FrameError.cannotRead }

        var props = (CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]) ?? [:]
        let orientation = (props[kCGImagePropertyOrientation] as? UInt32).flatMap(CGImagePropertyOrientation.init) ?? .up

        // Pick output type. Keep the original extension (e.g. .jpg stays .jpg) when the type is unchanged.
        let writable = (CGImageDestinationCopyTypeIdentifiers() as? [String]) ?? []
        let keepType = format == .original && writable.contains(srcType)
        let outType = keepType ? srcType : UTType.png.identifier
        let ext = keepType ? input.pathExtension : "png"
        let lossy = !(UTType(outType).map { [.png, .tiff, .bmp].contains($0) } ?? false)

        // For lossy formats, place the photo on the 16px block grid so its compression blocks
        // stay intact and never mix with the white border (less re-encode loss, no edge ringing).
        let framed = try draw(image, orientation: orientation, paddingRatio: paddingRatio, blockAlign: lossy ? 16 : 1)
        let outURL = uniqueURL(in: dir, base: input.deletingPathExtension().lastPathComponent + "_framed", ext: ext)

        // Keep metadata (EXIF, GPS, color profile...), but pixels are now upright and square.
        props[kCGImagePropertyOrientation] = 1
        if var tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            tiff[kCGImagePropertyTIFFOrientation] = 1
            props[kCGImagePropertyTIFFDictionary] = tiff
        }
        if var exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            exif[kCGImagePropertyExifPixelXDimension] = framed.width
            exif[kCGImagePropertyExifPixelYDimension] = framed.height
            props[kCGImagePropertyExifDictionary] = exif
        }
        for key in [kCGImagePropertyPixelWidth, kCGImagePropertyPixelHeight, kCGImagePropertyFileSize] {
            props.removeValue(forKey: key)
        }
        props[kCGImageDestinationLossyCompressionQuality] = 1.0

        guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, outType as CFString, 1, nil)
        else { throw FrameError.cannotWrite }
        CGImageDestinationAddImage(dest, framed, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw FrameError.cannotWrite }
        return outURL
    }

    /// Draws `image` upright and centered on a white square canvas. No scaling: 1 source pixel = 1 output pixel.
    /// `blockAlign` > 1 snaps the photo's left/top offset to that grid (may shift it off-centre by < blockAlign px).
    static func draw(_ image: CGImage, orientation: CGImagePropertyOrientation,
                     paddingRatio: CGFloat = defaultPaddingRatio, blockAlign: Int = 1) throws -> CGImage {
        let rotated = [.left, .leftMirrored, .right, .rightMirrored].contains(orientation)
        let w = rotated ? image.height : image.width   // displayed (upright) size
        let h = rotated ? image.width : image.height
        let long = max(w, h)
        let a = max(1, blockAlign)
        var pad = Int((CGFloat(long) * max(0, paddingRatio)).rounded())
        pad = (pad + a - 1) / a * a
        let side = long + 2 * pad
        let left = (side - w) / 2 / a * a
        let top = (side - h) / 2 / a * a

        guard let ctx = makeContext(like: image, side: side) else { throw FrameError.cannotDraw }
        ctx.interpolationQuality = .none
        ctx.setShouldAntialias(false)

        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))

        // Move to the photo's slot, then apply EXIF orientation with exact (sin/cos-free) transforms.
        ctx.translateBy(x: CGFloat(left), y: CGFloat(side - h - top))  // CG origin is bottom-left
        let W = CGFloat(w), H = CGFloat(h)
        switch orientation {
        case .down, .downMirrored:
            ctx.translateBy(x: W, y: H); ctx.concatenate(CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 0, ty: 0))
        case .left, .leftMirrored:
            ctx.translateBy(x: W, y: 0); ctx.concatenate(CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 0, ty: 0))
        case .right, .rightMirrored:
            ctx.translateBy(x: 0, y: H); ctx.concatenate(CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 0))
        default: break
        }
        switch orientation {
        case .upMirrored, .downMirrored:
            ctx.translateBy(x: W, y: 0); ctx.scaleBy(x: -1, y: 1)
        case .leftMirrored, .rightMirrored:
            ctx.translateBy(x: H, y: 0); ctx.scaleBy(x: -1, y: 1)
        default: break
        }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))

        guard let out = ctx.makeImage() else { throw FrameError.cannotDraw }
        return out
    }

    /// Canvas in the photo's own color space and bit depth, so drawing is a straight copy (no color conversion).
    private static func makeContext(like image: CGImage, side: Int) -> CGContext? {
        let space = image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        let bpc = image.bitsPerComponent > 8 ? 16 : 8
        let alpha: CGImageAlphaInfo = space.model == .rgb ? .noneSkipLast : .none
        if let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: bpc, bytesPerRow: 0,
                               space: space, bitmapInfo: alpha.rawValue) {
            return ctx
        }
        // Fallback for unusual formats.
        return CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                         space: CGColorSpace(name: CGColorSpace.sRGB)!,
                         bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    }

    private static func uniqueURL(in dir: URL, base: String, ext: String) -> URL {
        var url = dir.appendingPathComponent(base).appendingPathExtension(ext)
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = dir.appendingPathComponent("\(base) \(n)").appendingPathExtension(ext)
            n += 1
        }
        return url
    }
}
