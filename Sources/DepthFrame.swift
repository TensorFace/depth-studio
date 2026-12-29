import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum Composition: Int, CaseIterable, Sendable {
    case compare, depth, overlay
    var title: String {
        switch self {
        case .compare: tr("Compare")
        case .depth: tr("Depth")
        case .overlay: tr("Overlay")
        }
    }
}

struct DepthFrame: Sendable {
    let index: Int
    let original: CGImage
    let meters: [Float]
    let range: ClosedRange<Double>
    let color: CGImage
    let gray: CGImage
    var width: Int { original.width }
    var height: Int { original.height }
    static let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
    static let lut: [UInt32] = (0...1023).map { index in
        let c = turbo(Float(index) / 1023)
        let r = UInt32(c.x * 255)
        let g = UInt32(c.y * 255)
        let b = UInt32(c.z * 255)
        return 0xff00_0000 | r | g << 8 | b << 16
    }

    init(index: Int, original: CGImage, meters: [Float], range: ClosedRange<Double>) throws {
        self.index = index
        self.original = original
        self.meters = meters
        self.range = range
        let far = logf(Float(range.upperBound))
        let scale = 1023 / (far - logf(Float(range.lowerBound)))
        var colors = [UInt32](repeating: 0, count: meters.count)
        var levels = [UInt8](repeating: 0, count: meters.count)
        for i in meters.indices where meters[i] > 0 && meters[i].isFinite {
            let bin = Int(min(1023, max(0, (far - logf(meters[i])) * scale)))
            colors[i] = Self.lut[bin]
            levels[i] = UInt8(bin >> 2)
        }
        color = try Self.makeImage(original.width, original.height, colors, channels: 4, space: Self.rgb)
        gray = try Self.makeImage(
            original.width, original.height, levels, channels: 1, space: CGColorSpaceCreateDeviceGray())
    }

    static func makeImage<T>(_ width: Int, _ height: Int, _ values: [T], channels: Int, space: CGColorSpace) throws
        -> CGImage
    {
        let bits = 8 * MemoryLayout<T>.stride
        let alpha: CGImageAlphaInfo = channels == 1 ? .none : .noneSkipLast
        let data = values.withUnsafeBytes { Data($0) }
        guard let provider = CGDataProvider(data: data as CFData),
            let image = CGImage(
                width: width, height: height, bitsPerComponent: bits / channels, bitsPerPixel: bits,
                bytesPerRow: width * bits / 8, space: space, bitmapInfo: CGBitmapInfo(rawValue: alpha.rawValue),
                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { throw DemoError(tr("Could not create an image.")) }
        return image
    }

    func metricImage() throws -> CGImage {
        let values = meters.map { value -> UInt16 in
            guard value.isFinite, value > 0 else { return 0 }
            return UInt16(min(65535, max(1, (value * 1000).rounded()))).bigEndian
        }
        return try Self.makeImage(width, height, values, channels: 1, space: CGColorSpaceCreateDeviceGray())
    }

    func sample(_ p: CGPoint) -> Double? {
        let x = min(width - 1, max(0, Int(p.x * CGFloat(width))))
        let y = min(height - 1, max(0, Int(p.y * CGFloat(height))))
        let m = meters[y * width + x]
        return m > 0 && m.isFinite ? Double(m) : nil
    }

    func draw(in context: CGContext, mode: Composition, grayscale: Bool) {
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        if mode != .depth { context.draw(original, in: rect) }
        context.setAlpha(mode == .overlay ? 0.55 : 1)
        context.draw(
            grayscale ? gray : color, in: mode == .compare ? rect.offsetBy(dx: CGFloat(width), dy: 0) : rect)
    }

    func composed(_ mode: Composition, grayscale: Bool) throws -> CGImage {
        if mode == .depth { return grayscale ? gray : color }
        guard
            let context = CGContext(
                data: nil, width: width * (mode == .compare ? 2 : 1), height: height,
                bitsPerComponent: 8, bytesPerRow: 0, space: Self.rgb,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw DemoError(tr("Could not create an image.")) }
        draw(in: context, mode: mode, grayscale: grayscale)
        guard let image = context.makeImage() else { throw DemoError(tr("Could not create an image.")) }
        return image
    }

    func writePNG(_ url: URL, mode: Composition, grayscale: Bool, metric: Bool) throws {
        let image = try metric ? metricImage() : composed(mode, grayscale: grayscale)
        guard
            let destination = CGImageDestinationCreateWithURL(
                url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw DemoError(tr("Could not save the PNG.")) }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw DemoError(tr("Could not save the PNG.")) }
    }
}
