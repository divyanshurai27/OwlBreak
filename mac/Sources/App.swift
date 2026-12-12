// Menu bar app: counts screen-on time and shows the owl break every N minutes.
import Cocoa

/// A menu item that runs a closure. Items without one are plain (disabled) labels.
final class Item: NSMenuItem {
    private var handler: (() -> Void)?
    convenience init(_ title: String, checked: Bool = false, _ handler: (() -> Void)? = nil) {
        self.init(title: title, action: handler == nil ? nil : #selector(fire), keyEquivalent: "")
        self.handler = handler
        target = self
        state = checked ? .on : .off
    }
    @objc private func fire() { handler?() }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let test: Bool, preview: Bool, updated: Bool, previewWater: Bool
    private var waterTimer: Timer?
    private var waterAt = Date()
    private static let waterIntervals = [30, 45, 60, 90], goals = [6, 8, 10, 12]
    private var interval: TimeInterval
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private var timer: Timer?, updateTimer: Timer?
    private var nextAt = Date()
    private var paused = false, screenOff = false, locked = false, asleep = false, wasActive = true
    private var overlay: Overlay?
    private var newVersion: String?, readyUpdate: URL?

    private static let intervals = [15, 20, 30, 45]
    private var active: Bool { !screenOff && !locked && !asleep }

    init(test: Bool, preview: Bool, updated: Bool, water: Bool = false) {
        self.previewWater = water
        self.test = test
        self.preview = preview
        self.updated = updated
        interval = TimeInterval((test ? 1 : Settings.intervalMin) * 60)
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        // One owl at a time (a freshly updated copy may overlap the old one for a moment).
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: Updater.bundleID)
            .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
        if !others.isEmpty && !updated && !test && !preview { NSApp.terminate(nil); return }

        Updater.cleanup()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = Art.menuBarIcon()
        statusItem.button?.toolTip = "OwlBreak" + (test ? " [TEST]" : "")
        menu.delegate = self
        statusItem.menu = menu

        if !Settings.hasWater { Settings.water = !Settings.hasStyle }   // new users: on; existing: off until turned on
        if !Settings.hasStyle { Settings.compact = askStyle() }
        let firstRun = !UserDefaults.standard.bool(forKey: "setupdone")
        if firstRun && !test && !preview {
            LoginItem.set(true)
            UserDefaults.standard.set(true, forKey: "setupdone")
        } else if LoginItem.isEnabled {
            LoginItem.set(true)   // refresh the path in case the app moved
        }

        watchScreen()
        reset()
        resetWater()
        if preview { if previewWater { showWater() } else { showBreak() } }

        // Update check: 2 minutes after start, then hourly ticks that only act once 24h have passed.
        let ut = Timer(timeInterval: 120, repeats: false) { [weak self] _ in self?.updateTick() }
        RunLoop.main.add(ut, forMode: .common)
        updateTimer = ut
    }

    // First run: full screen or small popup?
    private func askStyle() -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "OwlBreak"
        a.informativeText = L.t(S.ask)
        a.icon = Art.appIcon()
        a.addButton(withTitle: L.t(S.full))
        a.addButton(withTitle: L.t(S.small))
        return a.runModal() == .alertSecondButtonReturn
    }

    // ---------------------------------------------------------------- menu (rebuilt every time it opens)
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let status: String
        if paused { status = L.t(S.paused) }
        else if !active { status = L.t(S.screenOff) }
        else if overlay != nil { status = L.t(S.inBreak) }
        else { status = L.f(S.next, Int(ceil(max(0, nextAt.timeIntervalSinceNow) / 60))) }

        menu.addItem(Item(status))
        menu.addItem(Item(L.f(S.count, Stats.today, Stats.total)))
        menu.addItem(Item(L.f(S.streak, Stats.streak)))
        menu.addItem(Item(L.f(S.week, Stats.week)))
        if Settings.water { menu.addItem(Item(L.f(S.waterToday, WaterStats.today, Settings.waterGoal))) }
        menu.addItem(.separator())
        if let v = newVersion, readyUpdate == nil {
            menu.addItem(Item(L.f(S.update, v)) { NSWorkspace.shared.open(Updater.page) })
        }
        menu.addItem(Item(L.t(S.breakNow)) { [weak self] in self?.showBreak() })
        menu.addItem(Item(L.t(paused ? S.resume : S.pause)) { [weak self] in self?.togglePause() })
        menu.addItem(sub(L.t(S.style), [
            Item(L.t(S.full), checked: !Settings.compact) { Settings.compact = false },
            Item(L.t(S.small), checked: Settings.compact) { Settings.compact = true },
        ]))
        let langTitle = L.t(S.language) + (L.code == "en" ? "" : " (Language)")
        menu.addItem(sub(langTitle, Lang.codes.enumerated().map { i, c in
            Item(Lang.names[i], checked: c == L.code) { L.code = c }
        }))
        menu.addItem(settingsMenu())
        menu.addItem(.separator())
        menu.addItem(Item(L.t(S.exit)) { NSApp.terminate(nil) })
    }

    private func settingsMenu() -> NSMenuItem {
        let every = sub(L.t(S.every), AppDelegate.intervals.map { m in
            Item(L.f(S.min, m), checked: m == Settings.intervalMin) { [weak self] in
                Settings.intervalMin = m
                guard let self = self, !self.test else { return }
                self.interval = TimeInterval(m * 60)
                if self.overlay == nil { self.reset() }
            }
        })
        let hours = Item(L.f(S.hours, Settings.hourLabel(Settings.workStart), Settings.hourLabel(Settings.workEnd)),
                         checked: Settings.workHoursOnly) { [weak self] in
            Settings.workHoursOnly.toggle(); if self?.overlay == nil { self?.reset() }
        }
        return sub(L.t(S.settings), [
            every, .separator(),
            Item(L.t(S.calls), checked: Settings.pauseInCalls) { Settings.pauseInCalls.toggle() }, .separator(),
            hours, hourMenu(start: true), hourMenu(start: false), .separator(),
            Item(L.t(S.sound), checked: Settings.sound) { Settings.sound.toggle(); if Settings.sound { Hoot.play() } },
            Item(L.t(S.startup), checked: LoginItem.isEnabled) { LoginItem.set(!LoginItem.isEnabled) },
            .separator(),
            Item(L.t(S.water), checked: Settings.water) { [weak self] in
                Settings.water.toggle()
                if Settings.water { self?.resetWater() } else { self?.waterTimer?.invalidate() }
            },
            sub(L.t(S.waterEvery), AppDelegate.waterIntervals.map { m in
                Item(L.f(S.min, m), checked: m == Settings.waterEvery) { [weak self] in Settings.waterEvery = m; self?.resetWater() }
            }),
            sub(L.t(S.goal), AppDelegate.goals.map { n in
                Item(L.f(S.goalN, n), checked: n == Settings.waterGoal) { Settings.waterGoal = n }
            }),
            .separator(),
            Item(L.t(S.autoUpdate), checked: Settings.autoUpdate) { Settings.autoUpdate.toggle() },
            Item("OwlBreak v\(Updater.version)"),
        ])
    }

    private func hourMenu(start: Bool) -> NSMenuItem {
        let cur = start ? Settings.workStart : Settings.workEnd
        let title = L.t(start ? S.startAt : S.endAt) + ": " + Settings.hourLabel(cur)
        return sub(title, (0..<24).map { h in
            Item(Settings.hourLabel(h), checked: h == cur) { [weak self] in
                if start { Settings.workStart = h } else { Settings.workEnd = h }
                if self?.overlay == nil { self?.reset() }   // re-check the schedule against the new hours
            }
        })
    }

    private func sub(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let m = NSMenu()
        items.forEach { m.addItem($0) }
        parent.submenu = m
        return parent
    }

    // ---------------------------------------------------------------- screen on/off, sleep, lock
    // Any of these pauses the count; coming back starts fresh.
    private func watchScreen() {
        let ws = NSWorkspace.shared.notificationCenter
        let pairs: [(Notification.Name, (AppDelegate) -> Void)] = [
            (NSWorkspace.screensDidSleepNotification, { $0.screenOff = true }),
            (NSWorkspace.screensDidWakeNotification, { $0.screenOff = false }),
            (NSWorkspace.willSleepNotification, { $0.asleep = true }),
            (NSWorkspace.didWakeNotification, { $0.asleep = false }),
            (NSWorkspace.sessionDidResignActiveNotification, { $0.locked = true }),
            (NSWorkspace.sessionDidBecomeActiveNotification, { $0.locked = false }),
        ]
        for (name, change) in pairs {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                guard let self = self else { return }
                change(self); self.activeChanged()
            }
        }
        let dn = DistributedNotificationCenter.default()
        dn.addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            self?.locked = true; self?.activeChanged()
        }
        dn.addObserver(forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            self?.locked = false; self?.activeChanged()
        }
    }

    private func activeChanged() {
        let now = active
        if now == wasActive { return }
        wasActive = now
        if !now { timer?.invalidate(); waterTimer?.invalidate(); overlay?.abort() }
        else { reset(); resetWater() }   // screen came back: eyes have rested, start fresh
    }

    // ---------------------------------------------------------------- scheduling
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
        if Settings.workHoursOnly && !Settings.inWorkHours(now) {    // outside work hours
            nextAt = Settings.nextWorkStart(now).addingTimeInterval(interval); arm(); return
        }
        if Settings.pauseInCalls && CallDetector.inUse() { nextAt = now.addingTimeInterval(5 * 60); arm(); return }   // in a call
        showBreak()
    }

    private func showBreak() {
        if overlay != nil { return }
        timer?.invalidate()
        let o = Overlay(compact: Settings.compact, minutes: Int(interval / 60))
        o.finished = { [weak self] r in
            guard let self = self else { return }
            self.overlay = nil
            if r == .done { Stats.add() }
            if let app = self.readyUpdate { self.apply(app) }   // a downloaded update waits for the break to end
            if r == .snoozed { self.nextAt = Date().addingTimeInterval(5 * 60); self.arm() }
            else { self.reset() }   // next break a full interval after this one ends
            if self.waterAt.timeIntervalSinceNow < self.waterGap { self.waterAt = Date().addingTimeInterval(self.waterGap) }   // not straight after
            self.armWater()
        }
        overlay = o
        if Settings.sound { Hoot.play() }
        o.play()
    }

    private func togglePause() {
        paused.toggle()
        if paused { timer?.invalidate(); waterTimer?.invalidate() } else { reset(); resetWater() }
    }

    // ---------------------------------------------------------------- water break
    private var waterInterval: TimeInterval { TimeInterval((test ? 2 : Settings.waterEvery) * 60) }
    private var waterGap: TimeInterval { test ? 15 : 180 }   // keep the two owls apart

    private func resetWater() { waterAt = Date().addingTimeInterval(waterInterval); armWater() }

    private func armWater() {
        waterTimer?.invalidate()
        if !Settings.water || paused || !active || overlay != nil { return }
        let t = Timer(timeInterval: max(1, waterAt.timeIntervalSinceNow), repeats: false) { [weak self] _ in self?.waterTick() }
        t.tolerance = 5
        RunLoop.main.add(t, forMode: .common)
        waterTimer = t
    }

    private func waterTick() {
        if !Settings.water || paused || !active || overlay != nil { return }   // a finishing break re-arms it
        let now = Date()
        if now < waterAt.addingTimeInterval(-2) { armWater(); return }
        if now.timeIntervalSince(waterAt) > 180 { resetWater(); return }   // missed while asleep
        if Settings.workHoursOnly && !Settings.inWorkHours(now) {
            waterAt = Settings.nextWorkStart(now).addingTimeInterval(waterInterval); armWater(); return
        }
        // never two owls in a row: if the eye break is about to come, have the water after it
        if nextAt.timeIntervalSince(now) < waterGap { waterAt = nextAt.addingTimeInterval(2 * waterGap); armWater(); return }
        if Settings.pauseInCalls && CallDetector.inUse() { waterAt = now.addingTimeInterval(5 * 60); armWater(); return }
        showWater()
    }

    private func showWater() {
        if overlay != nil { return }
        timer?.invalidate(); waterTimer?.invalidate()
        let glasses = WaterStats.today, goal = Settings.waterGoal
        let o = Overlay(compact: Settings.compact) { area, small in WaterScene(area: area, compact: small, glasses: glasses, goal: goal) }
        o.finished = { [weak self] r in
            guard let self = self else { return }
            self.overlay = nil
            if r == .done { WaterStats.add() }
            if let app = self.readyUpdate { self.apply(app) }
            self.waterAt = Date().addingTimeInterval(r == .snoozed ? 600 : self.waterInterval)
            self.armWater()
            self.arm()   // the eye-break count carries on
        }
        overlay = o
        if Settings.sound { Hoot.play() }
        o.play()
    }

    // ---------------------------------------------------------------- updates
    private func updateTick() {
        let next = Timer(timeInterval: 3600, repeats: false) { [weak self] _ in self?.updateTick() }
        RunLoop.main.add(next, forMode: .common)
        updateTimer = next
        if readyUpdate != nil { return }
        if !test && Date().timeIntervalSince(Settings.lastUpdateCheck) < 24 * 3600 { return }
        Settings.lastUpdateCheck = Date()
        Updater.check(download: Settings.autoUpdate && !test) { [weak self] v, app in
            guard let self = self else { return }
            self.newVersion = v
            if let app = app { self.readyUpdate = app; if self.overlay == nil { self.apply(app) } }
        }
    }

    private func apply(_ app: URL) {
        readyUpdate = nil
        if Updater.applyAndRelaunch(app) { NSApp.terminate(nil) }   // the new version takes over
        // otherwise the menu shows "New update available"
    }
}

// The owl's "hoo": a short system sound.
enum Hoot {
    static func play() { NSSound(named: NSSound.Name("Purr"))?.play() }
}
