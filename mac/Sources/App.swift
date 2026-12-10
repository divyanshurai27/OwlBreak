// Menu bar app: counts screen-on time and shows the owl break every N minutes.
import Cocoa

// English for now; the other 10 languages come in the next step.
enum T {
    static let hoo = "Hoo hoo! Break time"
    static let follow = "Follow the owl with your eyes"
    static let far = "Now look at something 20 feet away"
    static let blink = "Blink slowly"
    static let done = "Well done! See you in 20 min"
    static let sec = "sec"
    static let skip = "Skip (Esc)"
    static let snooze = "Later (+5 min)"
    static let next = "Next break in %d min"
    static let paused = "Paused"
    static let screenOff = "Screen is off, timer paused"
    static let inBreak = "Break in progress"
    static let breakNow = "Take a break now"
    static let pause = "Pause"
    static let resume = "Resume"
    static let style = "Break style"
    static let full = "Full screen"
    static let small = "Small popup (corner)"
    static let quit = "Quit OwlBreak"
}

enum Settings {
    static let d = UserDefaults.standard
    static var intervalMin: Int {
        get { let v = d.integer(forKey: "interval"); return v > 0 ? v : 20 }
        set { d.set(newValue, forKey: "interval") }
    }
    static var compact: Bool {
        get { d.bool(forKey: "compact") }
        set { d.set(newValue, forKey: "compact") }
    }
}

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

// ------------------------------------------------------------------ menu bar + scheduling
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let test: Bool, preview: Bool
    private var interval: TimeInterval
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private let miNext = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private var miPause: NSMenuItem!, miFull: NSMenuItem!, miSmall: NSMenuItem!
    private var timer: Timer?
    private var nextAt = Date()
    private var paused = false, screenOff = false, locked = false, asleep = false, wasActive = true
    private var overlay: Overlay?

    private var active: Bool { !screenOff && !locked && !asleep }

    init(test: Bool, preview: Bool) {
        self.test = test
        self.preview = preview
        interval = TimeInterval((test ? 1 : Settings.intervalMin) * 60)
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = Art.menuBarIcon()
        statusItem.button?.toolTip = "OwlBreak" + (test ? " [TEST]" : "")

        miNext.isEnabled = false
        menu.addItem(miNext)
        menu.addItem(.separator())
        menu.addItem(item(T.breakNow, #selector(breakNow)))
        miPause = item(T.pause, #selector(togglePause)); menu.addItem(miPause)
        let styleItem = NSMenuItem(title: T.style, action: nil, keyEquivalent: "")
        let styleMenu = NSMenu()
        miFull = item(T.full, #selector(setFull)); styleMenu.addItem(miFull)
        miSmall = item(T.small, #selector(setSmall)); styleMenu.addItem(miSmall)
        styleItem.submenu = styleMenu
        menu.addItem(styleItem)
        menu.addItem(.separator())
        menu.addItem(item(T.quit, #selector(quit), key: "q"))
        menu.delegate = self
        statusItem.menu = menu

        watchScreen()
        reset()
        if preview { showBreak() }
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let m = NSMenuItem(title: title, action: action, keyEquivalent: key)
        m.target = self
        return m
    }

    func menuWillOpen(_ menu: NSMenu) {
        if paused { miNext.title = T.paused }
        else if !active { miNext.title = T.screenOff }
        else if overlay != nil { miNext.title = T.inBreak }
        else { miNext.title = String(format: T.next, Int(ceil(max(0, nextAt.timeIntervalSinceNow) / 60))) }
        miPause.title = paused ? T.resume : T.pause
        miFull.state = Settings.compact ? .off : .on
        miSmall.state = Settings.compact ? .on : .off
    }

    // Screen off, sleep, lock or fast user switch all pause the count; coming back starts fresh.
    private func watchScreen() {
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.screenOff = true; self?.activeChanged() }
        ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.screenOff = false; self?.activeChanged() }
        ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.asleep = true; self?.activeChanged() }
        ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.asleep = false; self?.activeChanged() }
        ws.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.locked = true; self?.activeChanged() }
        ws.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.locked = false; self?.activeChanged() }
        let dn = DistributedNotificationCenter.default()
        dn.addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in self?.locked = true; self?.activeChanged() }
        dn.addObserver(forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in self?.locked = false; self?.activeChanged() }
    }

    private func activeChanged() {
        let now = active
        if now == wasActive { return }
        wasActive = now
        if !now { timer?.invalidate(); overlay?.abort() }
        else { reset() }   // screen came back: eyes have rested, start fresh
    }

    private func reset() { nextAt = Date().addingTimeInterval(interval); arm() }

    private func arm() {
        timer?.invalidate()
        if paused || !active || overlay != nil { return }
        let t = Timer(timeInterval: max(1, nextAt.timeIntervalSinceNow), repeats: false) { [weak self] _ in self?.tick() }
        t.tolerance = 2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        if paused || !active || overlay != nil { return }
        let now = Date()
        if now < nextAt.addingTimeInterval(-2) { arm(); return }
        if now.timeIntervalSince(nextAt) > 180 { reset(); return }   // missed while asleep
        showBreak()
    }

    private func showBreak() {
        if overlay != nil { return }
        timer?.invalidate()
        let o = Overlay(compact: Settings.compact, minutes: Int(interval / 60))
        o.finished = { [weak self] r in
            guard let self = self else { return }
            self.overlay = nil
            if r == .snoozed { self.nextAt = Date().addingTimeInterval(5 * 60); self.arm() }
            else { self.reset() }   // next break a full interval after this one ends
        }
        overlay = o
        o.play()
    }

    @objc private func breakNow() { showBreak() }
    @objc private func togglePause() { paused.toggle(); if paused { timer?.invalidate() } else { reset() } }
    @objc private func setFull() { Settings.compact = false }
    @objc private func setSmall() { Settings.compact = true }
    @objc private func quit() { NSApp.terminate(nil) }
}
