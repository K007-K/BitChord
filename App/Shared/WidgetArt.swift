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
    /// Subtle blurred foot layer for narrow bottom transport bands.
    var softened: UIImage
    /// Deep blurred album body texture used by Liquid Glass cards.
    var body: UIImage
    /// Lightly diffused cover art for the 4×1 wavy player so poster text & shapes stay subtly recognizable.
    var softPillBody: UIImage
    /// Dominant Material-You wash RGB components extracted from the cover.
    var accentRed: Double
    var accentGreen: Double
    var accentBlue: Double

    /// Longest side kept for widget snapshot rendering (960px matches Retina 3× sharpness without bloating archive size).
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
        guard let softened = blurred(input, radius: side * 0.03, darken: 0),
              let body = blurred(input, radius: side * 0.11, darken: 0.10),
              let softPillBody = blurred(input, radius: side * 0.022, darken: 0) else { return nil }
        let wash = dominantWashRGB(from: input)
        return WidgetArt(
            cover: cover,
            softened: softened,
            body: body,
            softPillBody: softPillBody,
            accentRed: wash.r,
            accentGreen: wash.g,
            accentBlue: wash.b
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

    /// Extracts a deep, saturated Material-You wash color from the album cover without greyish flat midtones.
    private static func dominantWashRGB(from input: CIImage) -> (r: Double, g: Double, b: Double) {
        let filter = CIFilter.areaAverage()
        filter.inputImage = input
        filter.extent = input.extent
        var rgba = [UInt8](repeating: 0, count: 4)
        if let output = filter.outputImage {
            context.render(
                output,
                toBitmap: &rgba,
                rowBytes: 4,
                bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                format: .RGBA8,
                colorSpace: CGColorSpaceCreateDeviceRGB()
            )
        }
        let color = UIColor(
            red: CGFloat(rgba[0]) / 255.0,
            green: CGFloat(rgba[1]) / 255.0,
            blue: CGFloat(rgba[2]) / 255.0,
            alpha: 1
        )
        var hue: CGFloat = 0
        var sat: CGFloat = 0
        var bright: CGFloat = 0
        var alpha: CGFloat = 1
        color.getHue(&hue, saturation: &sat, brightness: &bright, alpha: &alpha)
        // Boost saturation gently on colored covers and keep value in rich dark Material-You band (0.26...0.42).
        let enrichedSat = sat > 0.08 ? min(1.0, max(sat * 1.35, 0.55)) : sat
        let clampedBright = min(0.42, max(0.24, bright * 0.82))
        let tuned = UIColor(hue: hue, saturation: enrichedSat, brightness: clampedBright, alpha: 1)
        var r: CGFloat = 0.25, g: CGFloat = 0.08, b: CGFloat = 0.12
        tuned.getRed(&r, green: &g, blue: &b, alpha: &alpha)
        return (Double(r), Double(g), Double(b))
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
}
