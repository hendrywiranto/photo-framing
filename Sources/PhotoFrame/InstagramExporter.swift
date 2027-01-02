import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum InstagramRatio: String, CaseIterable, Identifiable {
    case square = "1:1"
    case portrait = "4:5"
    case tall = "3:4"
    var id: Self { self }

    /// Output height in pixels; the width is always `InstagramExporter.outputWidth`.
    var outputHeight: Int {
        switch self {
        case .square: 1080
        case .portrait: 1350
        case .tall: 1440
        }
    }

    var fileSuffix: String { rawValue.replacingOccurrences(of: ":", with: "x") }
}

struct InstagramOptions: Equatable, Sendable {
    var ratio: InstagramRatio = .square
    /// `CIUnsharpMask` intensity, 0...1. Around 0.2-0.5 is subtle; 0 turns sharpening off.
    var sharpness: Double = 0.35
    /// `CIUnsharpMask` radius in output pixels. Keep within 0.5-0.8 to avoid halos.
    var sharpenRadius: Double = 0.6
    /// JPEG quality. Keep within 0.85-0.92.
    var jpegQuality: Double = 0.90
}

/// Exports photos at Instagram's own display size, so Instagram has no reason to resize them.
/// Order matters: frame, downscale, sharpen, convert to sRGB, encode.
enum InstagramExporter {
    static let outputWidth = 1080
    /// Minimum white border in output pixels. Matches the original-resolution
    /// export's 120px border on a 4416px photo once that is scaled to 1080px.
    static let borderPixels = 28

    private static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

    /// Creating a CIContext is expensive, so one is shared by every export. It is safe to use from any thread.
    private static let context = CIContext(options: [
        .workingColorSpace: sRGB,
        .workingFormat: CIFormat.RGBAh,
        .cacheIntermediates: false,
        .priorityRequestLow: true,
    ])

    /// Writes `<name>_ig_<ratio>.jpg` into `dir`. Returns the output URL.
    @discardableResult
    static func export(_ input: URL, into dir: URL, options: InstagramOptions) throws -> URL {
        guard let src = CGImageSourceCreateWithURL(input as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(src, 0, nil)
        else { throw FrameError.cannotRead }
        let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
        let orientation = (props?[kCGImagePropertyOrientation] as? UInt32)
            .flatMap(CGImagePropertyOrientation.init) ?? .up

        let result = try render(image, orientation: orientation, options: options)

        let base = "\(input.deletingPathExtension().lastPathComponent)_ig_\(options.ratio.fileSuffix)"
        let outURL = Framer.uniqueURL(in: dir, base: base, ext: "jpg")
        guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw FrameError.cannotWrite }
        // Source metadata (EXIF, GPS) is deliberately left out. The sRGB profile comes from the image itself.
        CGImageDestinationAddImage(dest, result, [
            kCGImageDestinationLossyCompressionQuality: options.jpegQuality,
        ] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw FrameError.cannotWrite }
        return outURL
    }

    /// The finished image before JPEG encoding: 1080px wide, 8-bit sRGB.
    static func render(_ image: CGImage, orientation: CGImagePropertyOrientation,
                       options: InstagramOptions) throws -> CGImage {
        let upright = CIImage(cgImage: image).oriented(orientation)
        let photo = upright.transformed(by: CGAffineTransform(translationX: -upright.extent.minX,
                                                              y: -upright.extent.minY))
        let w = photo.extent.width, h = photo.extent.height
        let outW = CGFloat(outputWidth), outH = CGFloat(options.ratio.outputHeight)
        let output = CGRect(x: 0, y: 0, width: outW, height: outH)

        // 1. Frame at full resolution. The canvas is as wide as it must be for the photo
        //    to fit inside the border once the canvas is scaled to 1080px.
        let border = CGFloat(borderPixels)
        let fit = min((outW - 2 * border) / w, (outH - 2 * border) / h)
        // Its width differs from the photo's by an even number, so the photo centres on whole pixels.
        let canvasW = w + 2 * ((outW / fit - w) / 2).rounded()
        let scale = outW / canvasW
        let canvasH = outH / scale
        let x = ((canvasW - w) / 2).rounded(), y = ((canvasH - h) / 2).rounded()
        // White extends past the canvas so the resampling filter never reads transparent pixels at the edges.
        let margin = (16 / scale).rounded(.up)
        let canvas = CGRect(x: 0, y: 0, width: canvasW, height: canvasH.rounded(.up))
            .insetBy(dx: -margin, dy: -margin)
        let white = CIImage(color: CIColor(red: 1, green: 1, blue: 1, colorSpace: sRGB)!)
        let framed = photo.transformed(by: CGAffineTransform(translationX: x, y: y))
            .composited(over: white)
            .cropped(to: canvas)

        // 2. Downscale.
        let scaled = framed.applyingFilter("CILanczosScaleTransform", parameters: [
            kCIInputScaleKey: scale,
            kCIInputAspectRatioKey: 1.0,
        ])

        // 3. Sharpen only pixels that lie fully inside the photo. Clamping the edges keeps
        //    the white border out of the blur, which would otherwise leave a dark outline.
        let minX = x * scale, minY = y * scale, maxX = (x + w) * scale, maxY = (y + h) * scale
        let tolerance: CGFloat = 0.1
        let inner = CGRect(x: (minX - tolerance).rounded(.up), y: (minY - tolerance).rounded(.up),
                           width: 0, height: 0)
            .union(CGRect(x: (maxX + tolerance).rounded(.down), y: (maxY + tolerance).rounded(.down),
                          width: 0, height: 0))
        var photoArea = scaled
        if options.sharpness > 0, inner.width >= 1, inner.height >= 1 {
            photoArea = scaled.cropped(to: inner)
                .clampedToExtent()
                .applyingFilter("CIUnsharpMask", parameters: [
                    kCIInputRadiusKey: options.sharpenRadius,
                    kCIInputIntensityKey: options.sharpness,
                ])
                .cropped(to: inner)
                .composited(over: scaled)
        }

        // Put the photo back on clean white, dropping any resampling ripple that spilled into the border.
        let left = minX.rounded(), bottom = minY.rounded()
        let photoRect = CGRect(x: left, y: bottom,
                               width: max(1, maxX.rounded() - left), height: max(1, maxY.rounded() - bottom))
        let final = photoArea.cropped(to: photoRect).composited(over: white).cropped(to: output)

        // 4. Convert to sRGB. The result carries the sRGB profile.
        guard let out = context.createCGImage(final, from: output, format: .RGBA8, colorSpace: sRGB)
        else { throw FrameError.cannotDraw }
        return out
    }
}
