// The water break: the owl holds a glass and sips through a straw. A port of Water.cs (Windows).
import Cocoa

/// What the break window plays: the eye break (Scene) or the water break (WaterScene).
protocol BreakScene: AnyObject {
    var duration: Double { get }               // the water break ends sooner once you tap "Drank it"
    var endResult: Overlay.Result { get }      // result when it plays to the end
    func draw(_ g: CGContext, time: Double)
    func hit(_ p: CGPoint, time: Double) -> Overlay.Result?   // a click: end now with this, or nil to keep playing
}

// ------------------------------------------------------------------ glasses of water today
enum WaterStats {
    private static let d = UserDefaults.standard
    private static var day: String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }
    static var today: Int { d.string(forKey: "waterday") == day ? d.integer(forKey: "watercount") : 0 }
    static func add() {
        let n = today + 1
        d.set(day, forKey: "waterday")
        d.set(n, forKey: "watercount")
    }
}

final class WaterScene: BreakScene {
    static let length = 9.0
    static let water = rgb(90, 180, 230), waterDeep = rgb(52, 140, 205)

    let area: CGRect
    let compact: Bool
    let glasses: Int, goal: Int
    private let owlH, bigPx, smallPx: CGFloat
    private let c: CGPoint
    let drankRect, laterRect: CGRect
    let closeRect: CGRect?
    private var drankAt: Double?

    init(area: CGRect, compact: Bool, glasses: Int, goal: Int) {
        self.area = area
        self.compact = compact
        self.glasses = glasses
        self.goal = max(1, goal)
        let H = area.height
        owlH = H * (compact ? 0.46 : 0.36)
        bigPx = compact ? H * 0.072 : max(18, H * 0.036)
        smallPx = compact ? H * 0.052 : max(12, H * 0.021)
        c = CGPoint(x: area.midX, y: area.minY + H * (compact ? 0.47 : 0.5))
        let sp = smallPx
        let font = NSFont.systemFont(ofSize: sp)
        let drankW = Scene.textWidth(L.t(S.drank), font)
        if compact {
            let s = sp * 1.8
            laterRect = CGRect(x: area.minX + sp * 0.4, y: area.minY + sp * 0.4, width: s * 1.6, height: s)   // "+10"
            closeRect = CGRect(x: area.maxX - s - sp * 0.4, y: area.minY + sp * 0.4, width: s, height: s)     // "×"
            let pw = drankW + sp * 1.8
            drankRect = CGRect(x: area.maxX - pw - sp * 0.5, y: area.maxY - sp * 0.6 - s, width: pw, height: s)
        } else {
            let bw = max(drankW, Scene.textWidth(L.t(S.waterLater), font)) + sp * 2, bh = sp * 2.1
            let by = area.maxY - H * 0.10
            drankRect = CGRect(x: c.x - sp / 2 - bw, y: by, width: bw, height: bh)
            laterRect = CGRect(x: c.x + sp / 2, y: by, width: bw, height: bh)
            closeRect = nil   // Esc skips
        }
    }

    var drank: Bool { drankAt != nil }
    var duration: Double { drankAt.map { $0 + 2.0 } ?? WaterScene.length }
    var endResult: Overlay.Result { drank ? .done : .skipped }   // only "Drank it" counts a glass

    func drink(at t: Double) { if drankAt == nil { drankAt = t } }

    func hit(_ p: CGPoint, time: Double) -> Overlay.Result? {
        if !drank && drankRect.contains(p) { drink(at: time); return nil }
        if let r = closeRect, r.contains(p) { return .skipped }
        if !drank && laterRect.contains(p) { return .snoozed }
        return nil
    }

    private static func level(_ t: CGFloat) -> CGFloat { 0.9 - 0.82 * ease((t - 1.6) / 5) }   // water left in the glass

    func draw(_ g: CGContext, time: Double) {
        let t = CGFloat(time), H = area.height, W = area.width, end = CGFloat(duration), sp = smallPx
        let enter: CGFloat = t < 1.1 ? 1 - easeOutBack(t / 1.1) : 0
        let exit: CGFloat = t > end - 0.9 ? easeInBack(clamp01((t - (end - 0.9)) / 0.9)) : 0
        let sipping = !drank && t >= 1.6 && t < 6.6
        var level = WaterScene.level(t)
        if let d = drankAt {
            let l0 = WaterScene.level(CGFloat(d))
            level = l0 - (l0 - 0.08) * ease((t - CGFloat(d)) / 0.5)   // quick last sip
        }
        let happy = drank || t >= 6.6
        let joy = drankAt.map { t - CGFloat($0) } ?? (t - 6.6)
        let sip: CGFloat = sipping ? 0.5 + 0.5 * sin(t * 6) : 0
        var lid: CGFloat = 0
        for bt: CGFloat in [1.2, 7.2] where !happy && t >= bt && t < bt + 0.24 { lid = sin((t - bt) / 0.24 * .pi) }

        let w = owlH * 100 / 125, h = owlH
        let x = c.x, y = c.y + (enter * 0.65 + exit * 0.75) * H + sin(t * 2.6) * owlH * 0.012
        let tilt = sipping ? sin(t * 1.5) * 3 : sin(t * 1.7) * 2
        g.saveGState()
        g.translateBy(x: x, y: y + h / 2)
        g.rotate(by: tilt * .pi / 180)
        g.translateBy(x: -w / 2, y: -h)
        g.scaleBy(x: w / 100, y: h / 125)
        WaterScene.drawOwl(g, t: t, level: level, lid: lid, happy: happy, sip: sip, sipping: sipping)
        g.restoreGState()

        if happy {   // a drop floats up when the glass is done
            WaterScene.drawDrop(g, x + owlH * 0.5, y - owlH * 0.5 - joy * owlH * 0.08,
                                owlH * 0.16 * easeOutBack(clamp01(joy / 0.45)), clamp01((2.2 - joy) / 0.6))
        }

        let alpha = clamp01(t / 0.5) * clamp01((end - t) / 0.5)
        let title = L.t(happy ? S.waterDone : t < 1.6 ? S.waterHoo : S.waterSip)
        let bigFont = NSFont.systemFont(ofSize: bigPx, weight: .semibold)
        let maxW = compact ? W - 2 * (laterRect.width + sp * 0.8) : W * 0.92
        let fit = min(1, maxW / Scene.textWidth(title, bigFont))
        Scene.shadowed(title, NSFont.systemFont(ofSize: bigPx * fit, weight: .semibold), alpha,
                       CGRect(x: area.minX, y: area.minY + H * (compact ? 0.05 : 0.08), width: W, height: bigPx * 1.8))

        // glasses today: filled drops are done
        let shown = min(goal, glasses + (drank ? 1 : 0))
        var d = sp * (compact ? 0.85 : 1.15), gap = d * 0.55
        var rowW = CGFloat(goal) * d + CGFloat(goal - 1) * gap
        if compact {
            let room = drankRect.minX - area.minX - sp * 3.8
            if rowW > room { let k = room / rowW; d *= k; gap *= k; rowW = room }
        }
        let rx = compact ? area.minX + sp * 0.9 : c.x - rowW / 2
        let ry = compact ? drankRect.midY : area.minY + H * 0.80
        for i in 0..<goal {
            let dx = rx + CGFloat(i) * (d + gap) + d / 2
            if i < shown {
                let pop = drank && i == shown - 1
                let s = d * (pop ? easeOutBack(clamp01(joy / 0.5)) : 1)
                WaterScene.drawDrop(g, dx, ry, s * 0.82, alpha)
            } else {
                let r = d * 0.41
                g.setStrokeColor(rgb(255, 255, 255, 170 / 255 * alpha))
                g.setLineWidth(max(1.2, d * 0.08))
                g.strokeEllipse(in: CGRect(x: dx - r * 0.85, y: ry - r * 0.75, width: r * 1.7, height: r * 1.7))
            }
        }
        let small = NSFont.systemFont(ofSize: sp)
        if compact {
            Scene.shadowed("\(shown)/\(goal)", small, alpha, CGRect(x: rx + rowW + sp * 0.2, y: ry - sp * 0.85, width: sp * 2.8, height: sp * 1.7))
        } else {
            Scene.shadowed(L.f(S.glasses, shown, goal), small, alpha, CGRect(x: area.minX, y: ry + d * 0.45, width: W, height: sp * 1.7))
        }

        // buttons (text drawing changes the fill colour, so set it again before each shape)
        let plate = rgb(0, 0, 0, 150 / 255 * alpha)
        let blue = WaterScene.waterDeep.copy(alpha: 235 / 255 * alpha) ?? WaterScene.waterDeep
        if compact {
            if !drank {
                g.setFillColor(plate)
                g.addPath(CGPath(roundedRect: laterRect, cornerWidth: laterRect.height / 2, cornerHeight: laterRect.height / 2, transform: nil)); g.fillPath()
                Scene.plain("+10", small, alpha, laterRect)
                g.setFillColor(blue)
                g.addPath(CGPath(roundedRect: drankRect, cornerWidth: drankRect.height / 2, cornerHeight: drankRect.height / 2, transform: nil)); g.fillPath()
                Scene.plain(L.t(S.drank), small, alpha, drankRect)
            }
            if let k = closeRect {
                g.setFillColor(plate)
                g.fillEllipse(in: k)
                let xr = k.insetBy(dx: k.width * 0.32, dy: k.height * 0.32)
                g.setStrokeColor(rgb(255, 255, 255, 230 / 255 * alpha))
                g.setLineWidth(sp * 0.12)
                g.setLineCap(.round)
                g.move(to: CGPoint(x: xr.minX, y: xr.minY)); g.addLine(to: CGPoint(x: xr.maxX, y: xr.maxY))
                g.move(to: CGPoint(x: xr.maxX, y: xr.minY)); g.addLine(to: CGPoint(x: xr.minX, y: xr.maxY))
                g.strokePath()
            }
        } else if !drank {
            g.setFillColor(blue); g.fill(drankRect)
            Scene.plain(L.t(S.drank), small, alpha, drankRect)
            g.setFillColor(plate); g.fill(laterRect)
            Scene.plain(L.t(S.waterLater), small, alpha, laterRect)
        }
    }

    // ---------------------------------------------------------------- the owl with its glass (100x125 box)
    private static func ellipse(_ g: CGContext, _ color: CGColor, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
        g.setFillColor(color); g.fillEllipse(in: CGRect(x: x, y: y, width: w, height: h))
    }

    static func drawOwl(_ g: CGContext, t: CGFloat, level: CGFloat, lid: CGFloat, happy: Bool, sip: CGFloat, sipping: Bool) {
        g.setFillColor(Art.body)
        for pts in [[CGPoint(x: 14, y: 34), CGPoint(x: 6, y: 2), CGPoint(x: 40, y: 22)],
                    [CGPoint(x: 86, y: 34), CGPoint(x: 94, y: 2), CGPoint(x: 60, y: 22)]] {
            g.addLines(between: pts); g.closePath(); g.fillPath()
        }
        ellipse(g, Art.body, 4, 12, 92, 86)
        ellipse(g, Art.face, 10, 28, 40, 40); ellipse(g, Art.face, 50, 28, 40, 40)
        let blush = rgb(255, 120, 140, (90 + 60 * sip) / 255)
        ellipse(g, blush, 6, 64, 16, 8); ellipse(g, blush, 78, 64, 16, 8)

        for ex: CGFloat in [30, 70] {
            let ey: CGFloat = 48
            if happy {   // ^ ^
                g.setStrokeColor(Art.pupil); g.setLineWidth(3.5); g.setLineCap(.round)
                for i in 0...20 {
                    let a = (200 + 140 * CGFloat(i) / 20) * .pi / 180
                    let p = CGPoint(x: ex + 9 * cos(a), y: ey + 2 + 7 * sin(a))
                    if i == 0 { g.move(to: p) } else { g.addLine(to: p) }
                }
                g.strokePath()
                continue
            }
            ellipse(g, Art.white, ex - 14, ey - 14, 28, 28)
            let qx = ex + (sipping ? (ex < 50 ? 2.5 : -2.5) : 0), qy = ey + (sipping ? 4.5 : 0)   // looking down at the straw
            ellipse(g, Art.pupil, qx - 7, qy - 7, 14, 14)
            ellipse(g, Art.white, qx - 4, qy - 5, 4, 4)
            if lid > 0.01 {
                g.saveGState()
                g.addEllipse(in: CGRect(x: ex - 14.5, y: ey - 14.5, width: 29, height: 29)); g.clip()
                g.setFillColor(Art.body); g.fill(CGRect(x: ex - 15, y: ey - 15, width: 30, height: 30 * lid))
                g.restoreGState()
            }
        }

        // straw, then the beak over its end so the owl "holds" it
        g.setLineCap(.round); g.setLineJoin(.round)
        g.setStrokeColor(rgb(255, 110, 140)); g.setLineWidth(4.2)
        g.addLines(between: [CGPoint(x: 57, y: 112), CGPoint(x: 60, y: 79), CGPoint(x: 52, y: 73)]); g.strokePath()
        g.setStrokeColor(rgb(255, 255, 255, 160 / 255)); g.setLineWidth(1.4)
        g.move(to: CGPoint(x: 58.2, y: 108)); g.addLine(to: CGPoint(x: 60.6, y: 81)); g.strokePath()
        g.setFillColor(Art.beak)
        g.addLines(between: [CGPoint(x: 43, y: 64), CGPoint(x: 57, y: 64), CGPoint(x: 50, y: 78)]); g.closePath(); g.fillPath()

        // the glass: tapered, see-through, with gently moving water and bubbles while sipping
        let glass = CGMutablePath()
        glass.addLines(between: [CGPoint(x: 29, y: 80), CGPoint(x: 71, y: 80), CGPoint(x: 66, y: 119), CGPoint(x: 34, y: 119)])
        glass.closeSubpath()
        g.setFillColor(rgb(255, 255, 255, 70 / 255)); g.addPath(glass); g.fillPath()
        if level > 0.01 {
            g.saveGState()
            g.addPath(glass); g.clip()
            let top = 119 - 37 * level
            var pts: [CGPoint] = (0...20).map { i in CGPoint(x: 26 + 48 * CGFloat(i) / 20, y: top + sin(t * 5 + CGFloat(i) * 0.6) * 1.1) }
            pts += [CGPoint(x: 74, y: 122), CGPoint(x: 26, y: 122)]
            g.addLines(between: pts); g.closePath()
            g.saveGState(); g.clip()
            let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [water, waterDeep] as CFArray, locations: [0, 1])!
            g.drawLinearGradient(grad, start: CGPoint(x: 0, y: top - 2), end: CGPoint(x: 0, y: 122), options: [])
            g.restoreGState()
            if sipping {
                g.setFillColor(rgb(255, 255, 255, 190 / 255))
                for k in 0..<4 {
                    let ph = (t * 0.9 + CGFloat(k) * 0.27).truncatingRemainder(dividingBy: 1)
                    let by = 117 - ph * (117 - top - 1), bx = 38 + CGFloat(k) * 6 + sin(t * 4 + CGFloat(k)) * 1.5
                    let r = 1.1 + CGFloat(k % 2) * 0.6
                    g.fillEllipse(in: CGRect(x: bx - r, y: by - r, width: 2 * r, height: 2 * r))
                }
            }
            g.restoreGState()
        }
        g.setStrokeColor(rgb(255, 255, 255, 220 / 255)); g.setLineWidth(1.6); g.addPath(glass); g.strokePath()
        g.setStrokeColor(rgb(255, 255, 255, 150 / 255)); g.setLineWidth(2.2)
        g.move(to: CGPoint(x: 34.5, y: 86)); g.addLine(to: CGPoint(x: 37, y: 112)); g.strokePath()

        // wings wrap around the glass
        for (wx, a) in [(CGFloat(11), CGFloat(-42)), (CGFloat(89), CGFloat(42))] {
            g.saveGState()
            g.translateBy(x: wx, y: 70)
            g.rotate(by: (a + sin(t * 2.2) * 2) * .pi / 180)
            ellipse(g, Art.wing, -8.5, -4, 17, 36)
            g.restoreGState()
        }
    }

    static func drawDrop(_ g: CGContext, _ cx: CGFloat, _ cy: CGFloat, _ size: CGFloat, _ alpha: CGFloat) {
        if size < 1 || alpha <= 0 { return }
        let a = min(1, alpha), r = size / 2
        let p = CGMutablePath()
        p.move(to: CGPoint(x: cx, y: cy - size * 1.1))
        p.addCurve(to: CGPoint(x: cx + r, y: cy + r * 0.2), control1: CGPoint(x: cx + r * 0.2, y: cy - size * 0.5),
                   control2: CGPoint(x: cx + r * 1.1, y: cy - r * 0.4))
        p.addArc(center: CGPoint(x: cx, y: cy + r * 0.2), radius: r, startAngle: 0, endAngle: .pi, clockwise: false)
        p.addCurve(to: CGPoint(x: cx, y: cy - size * 1.1), control1: CGPoint(x: cx - r * 1.1, y: cy - r * 0.4),
                   control2: CGPoint(x: cx - r * 0.2, y: cy - size * 0.5))
        p.closeSubpath()
        g.setFillColor(water.copy(alpha: a) ?? water); g.addPath(p); g.fillPath()
        g.setFillColor(rgb(255, 255, 255, a * 2 / 3))
        g.fillEllipse(in: CGRect(x: cx - r * 0.45, y: cy - r * 0.1, width: r * 0.35, height: r * 0.5))
    }

    // Developer check: sample frames, including one where "Drank it" was tapped.
    static func renderFrames(dir: String) {
        for small in [false, true] {
            let w = small ? 340 : 1280, h = small ? 250 : 720
            for t in [0.7, 3.0, 5.5, 7.4, -1.0] {
                let scene = WaterScene(area: CGRect(x: 0, y: 0, width: w, height: h), compact: small, glasses: 3, goal: 8)
                var at = t
                if t < 0 { scene.drink(at: 3.0); at = 3.6 }   // tapped "Drank it" at 3 s
                guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                      let base = NSGraphicsContext(bitmapImageRep: rep) else { continue }
                let g = base.cgContext
                g.translateBy(x: 0, y: CGFloat(h)); g.scaleBy(x: 1, y: -1)
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: g, flipped: true)
                let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                      colors: [rgb(235, 240, 245), rgb(60, 110, 170)] as CFArray, locations: [0, 1])!
                g.drawLinearGradient(grad, start: .zero, end: CGPoint(x: w, y: h), options: [])
                scene.draw(g, time: at)
                NSGraphicsContext.restoreGraphicsState()
                let name = (small ? "water_small_" : "water_full_") + (t < 0 ? "drank" : String(format: "%.1f", t)) + ".png"
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name))
            }
        }
    }
}
