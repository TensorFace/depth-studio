import CoreGraphics
import Foundation

struct Viewport {
    var canvas: CGSize
    var ratio: CGFloat
    var split: CGFloat
    var fill: Bool
    var zoom: CGFloat
    var offset: CGPoint
    var paired: Bool { split < 1 }

    func pane(_ right: Bool) -> CGRect {
        let cut = canvas.width * split
        return CGRect(x: right ? cut : 0, y: 0, width: right ? canvas.width - cut : cut, height: canvas.height)
    }
    func image(_ right: Bool) -> CGRect {
        let box = pane(right)
        let w = max(1, (fill ? max(box.width, box.height * ratio) : min(box.width, box.height * ratio)) * zoom)
        let h = w / ratio
        let dx = max(0, w - box.width) / 2
        let dy = max(0, h - box.height) / 2
        return CGRect(
            x: box.midX - w / 2 + offset.x * dx, y: box.midY - h / 2 + offset.y * dy, width: w, height: h)
    }
    func shader(_ right: Bool) -> SIMD4<Float> {
        let r = image(right)
        let w = max(1, canvas.width)
        let h = max(1, canvas.height)
        return SIMD4(Float(r.minX / w), Float(r.minY / h), Float(r.width / w), Float(r.height / h))
    }
    func source(_ point: CGPoint) -> CGPoint? {
        let rect = image(paired && point.x >= canvas.width * split)
        guard rect.contains(point) else { return nil }
        return CGPoint(x: (point.x - rect.minX) / rect.width, y: (point.y - rect.minY) / rect.height)
    }
    func screen(_ uv: CGPoint, right: Bool) -> CGPoint? {
        let rect = image(right)
        let pt = CGPoint(x: rect.minX + uv.x * rect.width, y: rect.minY + uv.y * rect.height)
        return pane(right).contains(pt) ? pt : nil
    }
}
