import SwiftUI
import UIKit
import MapKit
import CoreLocation

// MARK: - Палитра тепловой карты

enum HeatPalette {
    // (значение мкЗв/ч, красный, зелёный, синий)
    static let stops: [(Double, Double, Double, Double)] = [
        (0.04, 0.12, 0.35, 0.95),
        (0.08, 0.15, 0.78, 0.86),
        (0.12, 0.25, 0.82, 0.38),
        (0.18, 0.66, 0.88, 0.20),
        (0.30, 1.00, 0.86, 0.16),
        (0.60, 1.00, 0.55, 0.12),
        (1.20, 0.92, 0.16, 0.16),
        (3.00, 0.67, 0.16, 0.78),
        (10.0, 0.96, 0.92, 1.00)
    ]

    // Подписи под полосой легенды: положение (0...1) и текст
    static let marks: [(Double, String)] = [
        (0.0, "0.04"),
        (0.17, "0.1"),
        (0.365, "0.3"),
        (0.616, "1.2"),
        (0.78, "3"),
        (1.0, "10")
    ]

    static func rgb(_ value: Double) -> (Double, Double, Double) {
        let v = max(value, 0.001)
        let first = stops[0]
        let last = stops[stops.count - 1]
        if v <= first.0 { return (first.1, first.2, first.3) }
        if v >= last.0 { return (last.1, last.2, last.3) }
        let lv = log(v)
        for i in 1..<stops.count {
            let a = stops[i - 1]
            let b = stops[i]
            if v <= b.0 {
                let t = (lv - log(a.0)) / (log(b.0) - log(a.0))
                let r = a.1 + (b.1 - a.1) * t
                let g = a.2 + (b.2 - a.2) * t
                let bl = a.3 + (b.3 - a.3) * t
                return (r, g, bl)
            }
        }
        return (last.1, last.2, last.3)
    }

    static var legendColors: [Color] {
        var out: [Color] = []
        let lo = log(0.04)
        let hi = log(10.0)
        for i in 0...16 {
            let v = exp(lo + (hi - lo) * Double(i) / 16.0)
            let c = rgb(v)
            out.append(Color(red: c.0, green: c.1, blue: c.2))
        }
        return out
    }
}

// MARK: - Данные для тепловой карты

struct HeatSample {
    let point: MKMapPoint
    let value: Double
    let radiusMeters: Double

    init(coordinate: CLLocationCoordinate2D, value: Double, radiusMeters: Double) {
        self.point = MKMapPoint(coordinate)
        self.value = max(value, 0.01)
        self.radiusMeters = radiusMeters
    }
}

final class HeatOverlay: NSObject, MKOverlay {
    var coordinate: CLLocationCoordinate2D {
        return CLLocationCoordinate2D(latitude: 0, longitude: 0)
    }

    var boundingMapRect: MKMapRect {
        return MKMapRect.world
    }

    private let lock = NSLock()
    private var samples: [HeatSample] = []
    private var enabled = true
    private var key = ""

    // true, если данные изменились и карту нужно перерисовать
    func update(samples newSamples: [HeatSample], enabled newEnabled: Bool) -> Bool {
        let newKey = "\(newSamples.count)_\(newEnabled)"
        lock.lock()
        defer { lock.unlock() }
        if newKey == key { return false }
        key = newKey
        samples = newSamples
        enabled = newEnabled
        return true
    }

    func snapshot() -> (samples: [HeatSample], enabled: Bool) {
        lock.lock()
        defer { lock.unlock() }
        return (samples, enabled)
    }
}

final class HeatRenderer: MKOverlayRenderer {
    private let heat: HeatOverlay

    init(heat: HeatOverlay) {
        self.heat = heat
        super.init(overlay: heat)
    }

    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        let snap = heat.snapshot()
        if !snap.enabled || snap.samples.isEmpty { return }

        let centerLat = MKMapPoint(x: mapRect.midX, y: mapRect.midY).coordinate.latitude
        let ppm = MKMapPointsPerMeterAtLatitude(centerLat)

        var maxRadius = 0.0
        for s in snap.samples {
            if s.radiusMeters > maxRadius { maxRadius = s.radiusMeters }
        }
        let pad = maxRadius * ppm + mapRect.size.width * 0.1
        let search = mapRect.insetBy(dx: -pad, dy: -pad)

        var near: [HeatSample] = []
        for s in snap.samples {
            if search.contains(s.point) { near.append(s) }
        }
        if near.isEmpty { return }

        let n = 40
        let m = n + 2
        let cellW = mapRect.size.width / Double(n)
        let cellH = mapRect.size.height / Double(n)
        let x0 = mapRect.origin.x - cellW
        let y0 = mapRect.origin.y - cellH

        var pixels = [UInt8](repeating: 0, count: m * m * 4)

        for j in 0..<m {
            let py = y0 + (Double(j) + 0.5) * cellH
            for i in 0..<m {
                let px = x0 + (Double(i) + 0.5) * cellW
                var wSum = 0.0
                var vSum = 0.0
                var cover = 0.0
                for s in near {
                    let dx = s.point.x - px
                    let dy = s.point.y - py
                    let r = s.radiusMeters * ppm
                    let r2 = r * r
                    let d2 = dx * dx + dy * dy
                    if d2 >= r2 { continue }
                    let q2 = d2 / r2
                    let q = q2.squareRoot()
                    let t = 1.0 - q
                    let w = (t * t) / (q2 + 0.01)
                    wSum += w
                    vSum += w * log(s.value)
                    if t > cover { cover = t }
                }
                if wSum <= 0 { continue }
                let v = exp(vSum / wSum)
                let c = HeatPalette.rgb(v)
                let alpha = 0.62 * min(1.0, cover * 2.5)
                let idx = (j * m + i) * 4
                pixels[idx] = UInt8(max(0.0, min(255.0, c.0 * alpha * 255.0)))
                pixels[idx + 1] = UInt8(max(0.0, min(255.0, c.1 * alpha * 255.0)))
                pixels[idx + 2] = UInt8(max(0.0, min(255.0, c.2 * alpha * 255.0)))
                pixels[idx + 3] = UInt8(max(0.0, min(255.0, alpha * 255.0)))
            }
        }

        let space = CGColorSpaceCreateDeviceRGB()
        let image: CGImage? = pixels.withUnsafeMutableBytes { raw -> CGImage? in
            guard let ctx = CGContext(
                data: raw.baseAddress,
                width: m,
                height: m,
                bitsPerComponent: 8,
                bytesPerRow: m * 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return nil }
            return ctx.makeImage()
        }
        guard let cg = image else { return }

        let drawMapRect = MKMapRect(
            x: x0,
            y: y0,
            width: cellW * Double(m),
            height: cellH * Double(m)
        )
        let rect = self.rect(for: drawMapRect)
        context.interpolationQuality = .high
        UIGraphicsPushContext(context)
        UIImage(cgImage: cg).draw(in: rect)
        UIGraphicsPopContext()
    }
}
