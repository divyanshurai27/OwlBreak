// The break animation: owl path, blinking, text, progress bar and buttons.
// A straight port of Scene/Art in the Windows app. Coordinates are top-left origin (flipped), like GDI.
import Cocoa

func rgb(_ r: Int, _ g: Int, _ b: Int, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: a)
}

final class Scene {
    static let length = 20.0
    static let accent = rgb(94, 200, 168)

    let area: CGRect
    let compact: Bool
    let skipRect: CGRect
    let snoozeRect: CGRect
    private let c: CGPoint
    private let owlH, owlW, bigPx, smallPx, ax, ay: CGFloat
    private let doneText: String

    init(area: CGRect, compact: Bool, minutes: Int) {
        self.area = area
        self.compact = compact
        doneText = L.t(S.done).replacingOccurrences(of: "20", with: String(minutes))
        let center = CGPoint(x: area.midX, y: area.minY + area.height * 0.5)
        c = center
        if compact {
            owlH = area.height * 0.40
            ax = area.width * 0.26
            ay = area.height * 0.07
            bigPx = area.height * 0.072
            smallPx = area.height * 0.052
            let s = smallPx * 1.8
            skipRect = CGRect(x: area.maxX - s - smallPx * 0.4, y: area.minY + smallPx * 0.4, width: s, height: s)     // "×"
            snoozeRect = CGRect(x: area.minX + smallPx * 0.4, y: area.minY + smallPx * 0.4, width: s * 1.5, height: s) // "+5"
        } else {
            owlH = area.height * 0.30
            ax = area.width * 0.22
            ay = area.height * 0.14
            bigPx = max(18, area.height * 0.036)
            smallPx = max(12, area.height * 0.021)
            let font = NSFont.systemFont(ofSize: smallPx)
            let sw = max(Scene.textWidth(L.t(S.skip), font), Scene.textWidth(L.t(S.snooze), font)) + smallPx * 2
            let sh = smallPx * 2.1
            let y0 = area.maxY - area.height * 0.10, gap = smallPx
            skipRect = CGRect(x: center.x - gap / 2 - sw, y: y0, width: sw, height: sh)
            snoozeRect = CGRect(x: center.x + gap / 2, y: y0, width: sw, height: sh)
        }
        owlW = owlH
    }

    static func textWidth(_ s: String, _ font: NSFont) -> CGFloat {
        (s as NSString).size(withAttributes: [.font: font]).width
    }

    func draw(_ g: CGContext, time: Double) {
        let t = CGFloat(time), left = CGFloat(max(0, Scene.length - time))

        // owl position: slide in, eye-exercise path, slide out
        let enter: CGFloat = t < 1.1 ? 1 - easeOutBack(t / 1.1) : 0
        let exit: CGFloat = t > 19 ? easeInBack(clamp01((t - 19) / 0.9)) : 0
        let (px, py) = Scene.owlPath(t)
        let x = c.x + px * ax
        let y = c.y + py * ay + (enter * 0.65 + exit * 0.75) * area.height + sin(t * 2.6) * owlH * 0.015

        // blink phase: gentle squash so the owl "blinks" along with you
        var squash: CGFloat = 1
        if t >= 15.6 && t < 18 {
            let u = (t - 15.6).truncatingRemainder(dividingBy: 0.8)
            squash = 1 - 0.08 * (u < 0.4 ? sin(u / 0.4 * .pi) : 0)
        }
        let w = owlW * (2 - squash), h = owlH * squash

        // built-in owl: looks where it is going, blinks, waves, happy eyes at the end
        var lx: CGFloat, ly: CGFloat
        if t >= 2.5 && t < 9.6 { lx = px; ly = py }
        else if t >= 9.6 && t < 15.6 { lx = 0.8; ly = -0.6 }
        else { lx = sin(t * 1.3) * 0.2; ly = 0.1 }
        var lid: CGFloat = 0
        for b: CGFloat in [1.6, 6.2, 11.5, 13.8] where t >= b && t < b + 0.24 {
            lid = sin((t - b) / 0.24 * .pi)
        }
        if t >= 15.6 && t < 18 {
            let u = (t - 15.6).truncatingRemainder(dividingBy: 0.8)
            lid = u < 0.5 ? sin(u / 0.5 * .pi) : 0
        }
        let wave = max(clamp01((t - 0.4) / 0.3) * clamp01((2.6 - t) / 0.3),
                       clamp01((t - 18.2) / 0.3) * clamp01((19.4 - t) / 0.3))
        let wingR = -12 + wave * (-128 + sin(t * 13) * 22)   // resting -12°, waving ~-140°
        let tilt = (t >= 2.5 && t < 9) ? px * 8 : sin(t * 1.7) * 2

        g.saveGState()
        g.translateBy(x: x, y: y + h / 2)   // tilt around the feet
        g.rotate(by: tilt * .pi / 180)
        g.translateBy(x: -w / 2, y: -h)
        g.scaleBy(x: w / 100, y: h / 100)
        Art.drawOwl(g, lookX: lx, lookY: ly, lid: lid, happy: t >= 18, wingL: 12, wingR: wingR)
        g.restoreGState()

        if t > 18 {
            Scene.drawHeart(g, x + owlW * 0.42, y - owlH * 0.45 - (t - 18) * owlH * 0.06,
                            owlH * 0.16 * easeOutBack(clamp01((t - 18) / 0.45)))
        }

        // text
        let alpha = clamp01(t / 0.5) * clamp01(left / 0.5)
        let title = t >= 18 ? doneText : (t < 2.6 ? L.t(S.hoo) : t < 9 ? L.t(S.follow) : t < 15.6 ? L.t(S.far) : L.t(S.blink))
        let bigFont = NSFont.systemFont(ofSize: bigPx, weight: .semibold)
        let maxW = compact ? area.width - 2 * (snoozeRect.width + smallPx * 0.8) : area.width * 0.92   // keep clear of ×
        let fit = min(1, maxW / Scene.textWidth(title, bigFont))
        let titleFont = NSFont.systemFont(ofSize: bigPx * fit, weight: .semibold)
        Scene.shadowed(title, titleFont, alpha,
                       CGRect(x: area.minX, y: area.minY + area.height * (compact ? 0.05 : 0.08), width: area.width, height: bigPx * 1.8))

        // progress bar + seconds (dark track so it shows on light backgrounds too)
        let small = NSFont.systemFont(ofSize: smallPx)
        let barW = area.width * (compact ? 0.6 : 0.24), thick = smallPx * 0.3
        let barY = compact ? area.maxY - smallPx * 1.3 : skipRect.minY - smallPx * 2.4
        g.setLineCap(.round)
        g.setStrokeColor(rgb(0, 0, 0, 130 / 255 * alpha))
        g.setLineWidth(thick + 3)
        g.move(to: CGPoint(x: c.x - barW / 2, y: barY)); g.addLine(to: CGPoint(x: c.x + barW / 2, y: barY)); g.strokePath()
        let done = barW * left / CGFloat(Scene.length)
        if done > 1 {
            g.setStrokeColor(Scene.accent.copy(alpha: alpha) ?? Scene.accent)
            g.setLineWidth(thick)
            g.move(to: CGPoint(x: c.x - barW / 2, y: barY)); g.addLine(to: CGPoint(x: c.x - barW / 2 + done, y: barY)); g.strokePath()
        }
        Scene.shadowed("\(Int(left.rounded(.up))) \(L.t(S.sec))", small, alpha,
                       CGRect(x: area.minX, y: barY - smallPx * 2, width: area.width, height: smallPx * 1.6))

        let plate = rgb(0, 0, 0, 150 / 255 * alpha)
        if compact {
            // "+5" snooze pill (top-left) and round "×" close button (top-right)
            let r = snoozeRect.height / 2
            g.setFillColor(plate)
            g.addPath(CGPath(roundedRect: snoozeRect, cornerWidth: r, cornerHeight: r, transform: nil)); g.fillPath()
            Scene.plain("+5", small, alpha, snoozeRect)
            g.setFillColor(plate)   // text drawing changes the fill color, so set it again
            g.fillEllipse(in: skipRect)
            let xr = skipRect.insetBy(dx: skipRect.width * 0.32, dy: skipRect.height * 0.32)
            g.setStrokeColor(rgb(255, 255, 255, 230 / 255 * alpha))
            g.setLineWidth(smallPx * 0.12)
            g.move(to: CGPoint(x: xr.minX, y: xr.minY)); g.addLine(to: CGPoint(x: xr.maxX, y: xr.maxY))
            g.move(to: CGPoint(x: xr.maxX, y: xr.minY)); g.addLine(to: CGPoint(x: xr.minX, y: xr.maxY))
            g.strokePath()
        } else {
            g.setFillColor(plate)
            g.fill(skipRect); g.fill(snoozeRect)
            Scene.plain(L.t(S.skip), small, alpha, skipRect)
            Scene.plain(L.t(S.snooze), small, alpha, snoozeRect)
        }
    }

    // Centered text in a rectangle.
    static func plain(_ s: String, _ font: NSFont, _ alpha: CGFloat, _ r: CGRect, color: NSColor = .white) {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color.withAlphaComponent(alpha * color.alphaComponent)]
        let size = (s as NSString).size(withAttributes: attrs)
        (s as NSString).draw(at: CGPoint(x: r.midX - size.width / 2, y: r.midY - size.height / 2), withAttributes: attrs)
    }

    // Text with a soft dark outline so it reads on any wallpaper or window.
    static func shadowed(_ s: String, _ font: NSFont, _ alpha: CGFloat, _ r: CGRect) {
        let d = max(1.5, font.pointSize * 0.06)
        let shade = NSColor(white: 0, alpha: 150 / 255)
        for o in [CGPoint(x: -d, y: 0), CGPoint(x: d, y: 0), CGPoint(x: 0, y: -d), CGPoint(x: 0, y: d), CGPoint(x: d, y: d)] {
            plain(s, font, alpha, r.offsetBy(dx: o.x, dy: o.y), color: shade)
        }
        plain(s, font, alpha, r)
    }

    // Owl offset in -1..1. 2.5–9 s: left, right, up, down, then 1.5 circles. Otherwise centred.
    static func owlPath(_ t: CGFloat) -> (CGFloat, CGFloat) {
        func lerp(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat, _ k: CGFloat) -> (CGFloat, CGFloat) {
            (x0 + (x1 - x0) * k, y0 + (y1 - y0) * k)
        }
        if t >= 2.5 && t < 9 {
            let u = t - 2.5
            if u < 0.8 { return lerp(0, 0, -1, 0, ease(u / 0.8)) }
            if u < 1.8 { return lerp(-1, 0, 1, 0, ease(u - 0.8)) }
            if u < 2.6 { return lerp(1, 0, 0, -1, ease((u - 1.8) / 0.8)) }
            if u < 3.6 { return lerp(0, -1, 0, 1, ease(u - 2.6)) }
            let a = CGFloat.pi / 2 + (u - 3.6) / 2.9 * .pi * 3
            return (cos(a), sin(a))
        }
        if t >= 9 && t < 9.6 { return lerp(0, -1, 0, 0, ease((t - 9) / 0.6)) }
        return (0, 0)
    }

    static func drawHeart(_ g: CGContext, _ cx: CGFloat, _ cy: CGFloat, _ size: CGFloat) {
        if size < 1 { return }
        let r = size / 4
        g.setFillColor(rgb(255, 96, 124))
        g.fillEllipse(in: CGRect(x: cx - 2 * r, y: cy - r, width: 2 * r, height: 2 * r))
        g.fillEllipse(in: CGRect(x: cx, y: cy - r, width: 2 * r, height: 2 * r))
        g.move(to: CGPoint(x: cx - 1.93 * r, y: cy + 0.45 * r))
        g.addLine(to: CGPoint(x: cx + 1.93 * r, y: cy + 0.45 * r))
        g.addLine(to: CGPoint(x: cx, y: cy + 2.5 * r))
        g.closePath(); g.fillPath()
    }

    // Developer check: draw sample frames to PNG files without showing anything on screen.
    static func renderFrames(dir: String, lang: String? = nil) {
        if let lang = lang { L.use(lang) }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for small in [false, true] {
            let w = small ? 340 : 1280, h = small ? 250 : 720
            let scene = Scene(area: CGRect(x: 0, y: 0, width: w, height: h), compact: small, minutes: 20)
            for t in [0.6, 4.0, 6.0, 8.0, 12.0, 16.0, 18.6] {
                guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                      let base = NSGraphicsContext(bitmapImageRep: rep) else { continue }
                let g = base.cgContext
                g.translateBy(x: 0, y: CGFloat(h)); g.scaleBy(x: 1, y: -1)   // top-left origin
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: g, flipped: true)
                // stand-in for whatever is on screen behind the owl
                let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                      colors: [rgb(235, 240, 245), rgb(60, 110, 170)] as CFArray, locations: [0, 1])!
                g.drawLinearGradient(grad, start: .zero, end: CGPoint(x: w, y: h), options: [])
                scene.draw(g, time: t)
                NSGraphicsContext.restoreGraphicsState()
                let name = (small ? "small_" : "full_") + String(format: "%04.1f", t) + ".png"
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name))
            }
        }
    }
}

extension Scene: BreakScene {
    var duration: Double { Scene.length }
    var endResult: Overlay.Result { .done }
    func hit(_ p: CGPoint, time: Double) -> Overlay.Result? {
        if skipRect.contains(p) { return .skipped }
        if snoozeRect.contains(p) { return .snoozed }
        return nil
    }
}

func clamp01(_ v: CGFloat) -> CGFloat { v < 0 ? 0 : v > 1 ? 1 : v }
func ease(_ p: CGFloat) -> CGFloat { let p = clamp01(p); return p * p * (3 - 2 * p) }
func easeOutBack(_ p: CGFloat) -> CGFloat { let c1: CGFloat = 1.70158, c3 = c1 + 1, q = p - 1; return 1 + c3 * q * q * q + c1 * q * q }
func easeInBack(_ p: CGFloat) -> CGFloat { let c1: CGFloat = 1.70158, c3 = c1 + 1; return c3 * p * p * p - c1 * p * p }

// ------------------------------------------------------------------ the owl itself
enum Art {
    static let body = rgb(122, 82, 52), face = rgb(240, 218, 186), pupil = rgb(34, 26, 22)
    static let beak = rgb(246, 168, 40), wing = rgb(92, 60, 36), white = rgb(255, 255, 255)

    private static func ellipse(_ g: CGContext, _ color: CGColor, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
        g.setFillColor(color); g.fillEllipse(in: CGRect(x: x, y: y, width: w, height: h))
    }
    private static func poly(_ g: CGContext, _ color: CGColor, _ pts: [CGPoint]) {
        g.setFillColor(color); g.addLines(between: pts); g.closePath(); g.fillPath()
    }
    private static func ears(_ g: CGContext) {
        poly(g, body, [CGPoint(x: 14, y: 34), CGPoint(x: 6, y: 2), CGPoint(x: 40, y: 22)])
        poly(g, body, [CGPoint(x: 86, y: 34), CGPoint(x: 94, y: 2), CGPoint(x: 60, y: 22)])
        ellipse(g, body, 4, 12, 92, 86)
    }
    private static func beakShape(_ g: CGContext) {
        poly(g, beak, [CGPoint(x: 43, y: 64), CGPoint(x: 57, y: 64), CGPoint(x: 50, y: 78)])
    }

    // Built-in owl in a 100×100 box. look: -1..1, lid: 0 open..1 shut, wing angles in degrees.
    static func drawOwl(_ g: CGContext, lookX: CGFloat, lookY: CGFloat, lid: CGFloat, happy: Bool, wingL: CGFloat, wingR: CGFloat) {
        for (wx, angle) in [(CGFloat(12), wingL), (CGFloat(88), wingR)] {
            g.saveGState()
            g.translateBy(x: wx, y: 62)
            g.rotate(by: angle * .pi / 180)
            ellipse(g, wing, -9, -4, 18, 34)
            g.restoreGState()
        }
        ears(g)
        ellipse(g, face, 10, 28, 40, 40); ellipse(g, face, 50, 28, 40, 40)
        let blush = rgb(255, 120, 140, 90 / 255)
        ellipse(g, blush, 8, 66, 14, 7); ellipse(g, blush, 78, 66, 14, 7)

        for ex: CGFloat in [30, 70] {
            let ey: CGFloat = 48
            if happy {   // ^ ^
                g.setStrokeColor(pupil); g.setLineWidth(3.5); g.setLineCap(.round)
                var first = true
                for i in 0...20 {
                    let a = (200 + 140 * CGFloat(i) / 20) * .pi / 180
                    let p = CGPoint(x: ex + 9 * cos(a), y: ey + 2 + 7 * sin(a))
                    if first { g.move(to: p); first = false } else { g.addLine(to: p) }
                }
                g.strokePath()
                continue
            }
            ellipse(g, white, ex - 14, ey - 14, 28, 28)
            let qx = ex + lookX * 6, qy = ey + lookY * 6
            ellipse(g, pupil, qx - 7, qy - 7, 14, 14)
            ellipse(g, white, qx - 4, qy - 5, 4, 4)
            if lid > 0.01 {
                g.saveGState()
                g.addEllipse(in: CGRect(x: ex - 14.5, y: ey - 14.5, width: 29, height: 29)); g.clip()
                g.setFillColor(body); g.fill(CGRect(x: ex - 15, y: ey - 15, width: 30, height: 30 * lid))
                g.restoreGState()
            }
        }
        beakShape(g)
    }

    // Simple face for the menu bar icon.
    static func drawFace(_ g: CGContext, size: CGFloat) {
        g.saveGState()
        g.scaleBy(x: size / 100, y: size / 100)
        ears(g)
        ellipse(g, face, 10, 28, 40, 40); ellipse(g, face, 50, 28, 40, 40)
        ellipse(g, white, 16, 34, 28, 28); ellipse(g, white, 56, 34, 28, 28)
        ellipse(g, pupil, 23, 41, 14, 14); ellipse(g, pupil, 63, 41, 14, 14)
        beakShape(g)
        g.restoreGState()
    }

    static func appIcon() -> NSImage {
        NSImage(size: NSSize(width: 128, height: 128), flipped: true) { _ in
            if let g = NSGraphicsContext.current?.cgContext { drawFace(g, size: 128) }
            return true
        }
    }

    static func menuBarIcon() -> NSImage {
        NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            if let g = NSGraphicsContext.current?.cgContext { drawFace(g, size: 18) }
            return true
        }
    }
}
