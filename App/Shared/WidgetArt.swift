import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

/// The pictures a widget draws, baked once per track (ports widget/MediaWidgetArt.kt).
///
/// A widget can't blur at run time: WidgetKit renders the view once into an archived snapshot, and
/// materials there don't sample what is under them. So, as on Android, the soft foot the transport
/// sits on and the 4×1's body are drawn here on the CPU, from the cover the app copied into the App
/// Group, and handed to the views as plain images.
struct WidgetArt {
    /// Crisp original cover artwork scaled for sharp widget rendering.
    var cover: UIImage
    /// Subtle blurred foot layer matching cover size.
    var softened: UIImage
    /// Gaussian blurred texture kept for frosted 2×2/4×2/4×4 Glass backgrounds.
    var body: UIImage
    /// Lightly softened crisp poster used for the recognizable upper half of the 4×1 card.
    var softPillBody: UIImage
    /// Vertically stretched/motion-blurred poster used below the 4×1 slider.
    var pillDistorted: UIImage
    /// Primary vibrant/representative ambient color extracted from the cover (RGB 0...1).
    var accentRed: Double
    var accentGreen: Double
    var accentBlue: Double
    /// Secondary contrasting color extracted from the cover (RGB 0...1).
    var secondaryRed: Double
    var secondaryGreen: Double
    var secondaryBlue: Double
    /// Perceived brightness (0...1) used to adapt contrast overlay opacity automatically.
    var luminance: Double

    /// Longest side kept for widget snapshot rendering.
    static let maxPixels: CGFloat = 960

    private static let context = CIContext(options: [.cacheIntermediates: false])

    /// Loads and bakes the art for a snapshot; nil without a saved cover (the view draws the
    /// placeholder gradient then).
    static func load(for snapshot: NowPlayingSnapshot?) -> WidgetArt? {
        guard let url = snapshot?.artworkFileURL, let data = try? Data(contentsOf: url), let image = UIImage(data: data) else {
            return nil
        }
        return make(from: image)
    }

    static func make(from image: UIImage) -> WidgetArt? {
        guard let cover = downscaled(image), let input = CIImage(image: cover) else { return nil }
        let extent = input.extent
        let side = max(extent.width, extent.height)
        guard let softened = blurred(input, radius: side * 0.024, darken: 0),
              let body = blurred(input, radius: side * 0.036, darken: 0) else { return nil }
        let pillTop = blurred(input, radius: side * 0.004, darken: 0) ?? cover
        let pillDistorted = distortedBottom(input, side: side) ?? body
        let palette = extractPalette(from: cover)
        return WidgetArt(
            cover: cover,
            softened: softened,
            body: body,
            softPillBody: pillTop,
            pillDistorted: pillDistorted,
            accentRed: palette.primary.r,
            accentGreen: palette.primary.g,
            accentBlue: palette.primary.b,
            secondaryRed: palette.secondary.r,
            secondaryGreen: palette.secondary.g,
            secondaryBlue: palette.secondary.b,
            luminance: palette.luminance
        )
    }

    private static func downscaled(_ image: UIImage) -> UIImage? {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = min(1, maxPixels / max(size.width * image.scale, size.height * image.scale))
        let target = CGSize(width: (size.width * image.scale * scale).rounded(), height: (size.height * image.scale * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    private struct RGBColor {
        var r: Double
        var g: Double
        var b: Double
    }

    private struct ExtractedPalette {
        var primary: RGBColor
        var secondary: RGBColor
        var luminance: Double
    }

    /// Samples a 16×16 grid directly from the cover to extract genuine dominant + secondary colors and brightness
    /// without crushing vibrant dark covers (e.g. red-on-black posters) into flat brownish mud.
    private static func extractPalette(from image: UIImage) -> ExtractedPalette {
        guard let cgImage = image.cgImage else {
            return ExtractedPalette(
                primary: RGBColor(r: 0.14, g: 0.16, b: 0.22),
                secondary: RGBColor(r: 0.08, g: 0.09, b: 0.14),
                luminance: 0.25
            )
        }
        let dim = 16
        var pixels = [UInt8](repeating: 0, count: dim * dim * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: dim,
            height: dim,
            bitsPerComponent: 8,
            bytesPerRow: dim * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return ExtractedPalette(
                primary: RGBColor(r: 0.14, g: 0.16, b: 0.22),
                secondary: RGBColor(r: 0.08, g: 0.09, b: 0.14),
                luminance: 0.25
            )
        }
        ctx.interpolationQuality = .medium
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: dim, height: dim))

        var lumSum = 0.0
        var bestPrimary = UIColor(red: 0.14, green: 0.16, blue: 0.22, alpha: 1)
        var bestPrimaryScore = -1.0
        var bestHue = 0.0

        var bestSecondary = UIColor(red: 0.08, green: 0.09, blue: 0.14, alpha: 1)
        var bestSecondaryScore = -1.0

        for idx in stride(from: 0, to: pixels.count, by: 4) {
            let r = Double(pixels[idx]) / 255.0
            let g = Double(pixels[idx + 1]) / 255.0
            let b = Double(pixels[idx + 2]) / 255.0
            let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
            lumSum += lum

            let color = UIColor(red: r, green: g, blue: b, alpha: 1)
            var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 1
            color.getHue(&h, saturation: &s, brightness: &v, alpha: &a)

            // Favor vivid, well-lit artwork colors over near-black ink so posters keep authentic hue character.
            let score = Double(s) * 2.4 + (v > 0.14 && v < 0.92 ? Double(v) * 0.65 : 0.05)
            if score > bestPrimaryScore {
                bestPrimaryScore = score
                bestPrimary = color
                bestHue = Double(h)
            }
        }

        for idx in stride(from: 0, to: pixels.count, by: 4) {
            let r = Double(pixels[idx]) / 255.0
            let g = Double(pixels[idx + 1]) / 255.0
            let b = Double(pixels[idx + 2]) / 255.0
            let color = UIColor(red: r, green: g, blue: b, alpha: 1)
            var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 1
            color.getHue(&h, saturation: &s, brightness: &v, alpha: &a)
            let hueDist = abs(Double(h) - bestHue)
            let circularDist = min(hueDist, 1.0 - hueDist)
            let secScore = (Double(s) * 1.4 + circularDist * 1.2) * (v > 0.10 ? 1.0 : 0.3)
            if secScore > bestSecondaryScore {
                bestSecondaryScore = secScore
                bestSecondary = color
            }
        }

        let avgLuminance = min(1.0, max(0.0, lumSum / Double(dim * dim)))
        return ExtractedPalette(
            primary: tunedDarkColor(from: bestPrimary),
            secondary: tunedDarkColor(from: bestSecondary, darker: true),
            luminance: avgLuminance
        )
    }

    /// Balances saturation & darkens gracefully so overlay gradients match the artwork without neon oversaturation or mud.
    private static func tunedDarkColor(from color: UIColor, darker: Bool = false) -> RGBColor {
        var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 1
        color.getHue(&h, saturation: &s, brightness: &v, alpha: &a)
        let tunedSat = s > 0.07 ? min(0.88, max(s * 1.05, 0.35)) : s
        let floorV: CGFloat = darker ? 0.12 : 0.20
        let ceilV: CGFloat = darker ? 0.28 : 0.44
        let tunedVal = min(ceilV, max(floorV, v * (darker ? 0.45 : 0.65)))
        let tuned = UIColor(hue: h, saturation: tunedSat, brightness: tunedVal, alpha: 1)
        var r: CGFloat = 0.12, g: CGFloat = 0.13, b: CGFloat = 0.18
        tuned.getRed(&r, green: &g, blue: &b, alpha: &a)
        return RGBColor(r: Double(r), g: Double(g), b: Double(b))
    }

    /// A Gaussian blur that doesn't darken at the edges: the input is clamped to extent first, so
    /// the blur samples the border's own colour past the edge instead of transparent black
    /// (the "nothing to sample past the edge" problem MediaWidgetArt describes).
    private static func blurred(_ input: CIImage, radius: CGFloat, darken: CGFloat) -> UIImage? {
        let blur = CIFilter.gaussianBlur()
        blur.inputImage = input.clampedToExtent()
        blur.radius = Float(radius)
        guard var output = blur.outputImage?.cropped(to: input.extent) else { return nil }
        if darken > 0 {
            let exposure = CIFilter.exposureAdjust()
            exposure.inputImage = output
            exposure.ev = Float(-darken * 3)
            output = exposure.outputImage ?? output
        }
        guard let cg = context.createCGImage(output, from: input.extent) else { return nil }
        return UIImage(cgImage: cg)
    }

    /// Creates a vertically streaked and blurred artwork texture for the lower region below the 4×1 slider.
    private static func distortedBottom(_ input: CIImage, side: CGFloat) -> UIImage? {
        let clamped = input.clampedToExtent()
        let motion = CIFilter.motionBlur()
        motion.inputImage = clamped
        motion.angle = Float.pi / 2
        motion.radius = Float(side * 0.085)

        let gauss = CIFilter.gaussianBlur()
        gauss.inputImage = (motion.outputImage ?? clamped).clampedToExtent()
        gauss.radius = Float(side * 0.018)

        guard let output = gauss.outputImage?.cropped(to: input.extent),
              let cg = context.createCGImage(output, from: input.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}
