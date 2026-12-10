// The break window: a transparent, always-on-top panel that plays the Scene for 20 seconds.
import Cocoa

// ------------------------------------------------------------------ the break window
final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class OverlayView: NSView {
    var scene: Scene!
    var start = Date()
    var onClick: ((CGPoint) -> Void)?
    var onEscape: (() -> Void)?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.clear(bounds)
        scene.draw(g, time: Date().timeIntervalSince(start))
    }
    override func mouseDown(with event: NSEvent) { onClick?(convert(event.locationInWindow, from: nil)) }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onEscape?() } else { super.keyDown(with: event) }   // 53 = Esc
    }
}

final class Overlay {
    enum Result { case done, skipped, snoozed }
    var finished: ((Result) -> Void)?
    private let panel: KeyPanel
    private let view = OverlayView()
    private var timer: Timer?
    private let compact: Bool

    init(compact: Bool, minutes: Int) {
        self.compact = compact
        let screen = NSScreen.main ?? NSScreen.screens[0]
        let frame: CGRect
        if compact {
            let vf = screen.visibleFrame, w: CGFloat = 340, h: CGFloat = 250
            frame = CGRect(x: vf.maxX - w - 12, y: vf.minY + 12, width: w, height: h)
        } else {
            frame = screen.frame
        }
        // Compact never steals focus from what you're typing in; full screen takes keys for Esc.
        panel = KeyPanel(contentRect: frame, styleMask: compact ? [.borderless, .nonactivatingPanel] : [.borderless],
                         backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.ignoresMouseEvents = false   // full screen: the whole screen is a break, clicks don't reach apps
        panel.isReleasedWhenClosed = false

        view.frame = CGRect(origin: .zero, size: frame.size)
        // Full screen: lay the owl, text and buttons out in the part not covered by the Dock and menu bar.
        var area = view.bounds
        if !compact {
            let vis = screen.visibleFrame
            area = CGRect(x: vis.minX - frame.minX, y: frame.maxY - vis.maxY, width: vis.width, height: vis.height)
        }
        view.scene = Scene(area: area, compact: compact, minutes: minutes)
        view.onEscape = { [weak self] in self?.finish(.skipped) }
        view.onClick = { [weak self] p in
            guard let self = self, let scene = self.view.scene else { return }
            if scene.skipRect.contains(p) { self.finish(.skipped) }
            else if scene.snoozeRect.contains(p) { self.finish(.snoozed) }
        }
        panel.contentView = view
    }

    func play() {
        view.start = Date()
        if compact { panel.orderFrontRegardless() }
        else { NSApp.activate(ignoringOtherApps: true); panel.makeKeyAndOrderFront(nil); panel.makeFirstResponder(view) }
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            if Date().timeIntervalSince(self.view.start) >= Scene.length { self.finish(.done) }
            else { self.view.needsDisplay = true }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func abort() { finish(.skipped) }

    private func finish(_ r: Result) {
        guard timer != nil else { return }
        timer?.invalidate(); timer = nil
        panel.orderOut(nil)
        finished?(r)
    }
}

