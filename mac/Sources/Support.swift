// Language, settings, stats, start-at-login and signed auto-updates.
import Cocoa
import Security

// ------------------------------------------------------------------ language
enum L {
    private static var override: String?
    static var code: String {
        get {
            if let o = override { return o }
            let c = UserDefaults.standard.string(forKey: "lang") ?? "en"
            return Lang.table[c] != nil ? c : "en"
        }
        set { UserDefaults.standard.set(newValue, forKey: "lang") }
    }
    /// Switch language for this run only, without saving (used to render check frames).
    static func use(_ c: String) { if Lang.table[c] != nil { override = c } }

    static func t(_ k: Int) -> String {
        let row = Lang.table[code] ?? Lang.table["en"]!
        return k < row.count ? row[k] : Lang.table["en"]![k]
    }
    static func f(_ k: Int, _ args: Any...) -> String {
        var s = t(k)
        for (i, a) in args.enumerated() { s = s.replacingOccurrences(of: "{\(i)}", with: "\(a)") }
        return s
    }
}

// ------------------------------------------------------------------ settings
enum Settings {
    static let d = UserDefaults.standard
    private static func int(_ k: String, _ def: Int) -> Int { d.object(forKey: k) == nil ? def : d.integer(forKey: k) }
    private static func flag(_ k: String, _ def: Bool) -> Bool { d.object(forKey: k) == nil ? def : d.bool(forKey: k) }

    static var intervalMin: Int { get { max(1, int("interval", 20)) } set { d.set(newValue, forKey: "interval") } }
    static var hasStyle: Bool { d.object(forKey: "compact") != nil }
    static var compact: Bool { get { d.bool(forKey: "compact") } set { d.set(newValue, forKey: "compact") } }
    static var workHoursOnly: Bool { get { flag("workhours", false) } set { d.set(newValue, forKey: "workhours") } }
    static var workStart: Int { get { int("workstart", 9) } set { d.set(newValue, forKey: "workstart") } }
    static var workEnd: Int { get { int("workend", 19) } set { d.set(newValue, forKey: "workend") } }
    static var pauseInCalls: Bool { get { flag("calls", true) } set { d.set(newValue, forKey: "calls") } }
    static var sound: Bool { get { flag("sound", false) } set { d.set(newValue, forKey: "sound") } }
    // Water break: on for new users; people updating from an older version find it off in Settings.
    static var hasWater: Bool { d.object(forKey: "water") != nil }
    static var water: Bool { get { flag("water", true) } set { d.set(newValue, forKey: "water") } }
    static var waterEvery: Int { get { max(1, int("waterevery", 60)) } set { d.set(newValue, forKey: "waterevery") } }
    static var waterGoal: Int { get { min(20, max(1, int("watergoal", 8))) } set { d.set(newValue, forKey: "watergoal") } }
    static var autoUpdate: Bool { get { flag("autoupdate", true) } set { d.set(newValue, forKey: "autoupdate") } }
    static var lastUpdateCheck: Date {
        get { d.object(forKey: "updatecheck") as? Date ?? .distantPast }
        set { d.set(newValue, forKey: "updatecheck") }
    }

    static func inWorkHours(_ t: Date) -> Bool {
        let s = workStart, e = workEnd, h = Calendar.current.component(.hour, from: t)
        if s == e { return true }                       // same hour = all day
        return s < e ? (h >= s && h < e) : (h >= s || h < e)
    }
    static func nextWorkStart(_ t: Date) -> Date {
        let cal = Calendar.current
        let start = cal.date(bySettingHour: workStart, minute: 0, second: 0, of: t)!
        return t < start ? start : cal.date(byAdding: .day, value: 1, to: start)!
    }
    static func hourLabel(_ h: Int) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "h a"
        return f.string(from: Calendar.current.date(bySettingHour: h, minute: 0, second: 0, of: Date())!)
    }
}

// ------------------------------------------------------------------ break counts
enum Stats {
    private static let d = UserDefaults.standard
    private static func key(_ date: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }
    private static var history: [String: Int] { d.dictionary(forKey: "history") as? [String: Int] ?? [:] }
    private static func on(_ date: Date) -> Int { history[key(date)] ?? 0 }
    private static func day(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: Date())! }

    static var today: Int { on(Date()) }
    static var total: Int { d.integer(forKey: "total") }
    static var week: Int { (0..<7).reduce(0) { $0 + on(day(-$1)) } }
    static var streak: Int {
        var i = on(Date()) == 0 ? -1 : 0, s = 0
        while on(day(i)) > 0 { s += 1; i -= 1 }
        return s
    }
    static func add() {
        var h = history
        h[key(Date())] = (h[key(Date())] ?? 0) + 1
        d.set(h, forKey: "history")
        d.set(total + 1, forKey: "total")
    }
}

// ------------------------------------------------------------------ start at login (a per-user LaunchAgent)
enum LoginItem {
    static let label = "io.github.divyanshurai27.owlbreak"
    static var plist: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }
    static var isEnabled: Bool { FileManager.default.fileExists(atPath: plist.path) }

    static func set(_ on: Bool) {
        if !on { try? FileManager.default.removeItem(at: plist); return }
        guard let exe = Bundle.main.executablePath else { return }
        let dict: [String: Any] = ["Label": label, "ProgramArguments": [exe], "RunAtLoad": true, "ProcessType": "Interactive"]
        try? FileManager.default.createDirectory(at: plist.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0) {
            try? data.write(to: plist)
        }
    }
}

// ------------------------------------------------------------------ signed updates from GitHub Releases
// Same scheme as Windows: the release carries OwlBreak-mac.zip plus OwlBreak-mac.zip.sig, signed on the
// owner's PC with a private key that never goes to GitHub. Only a matching signature is installed.
enum Updater {
    static let repo = "divyanshurai27/OwlBreak"
    static var page: URL { URL(string: "https://github.com/\(repo)/releases/latest")! }
    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }
    static var bundleID: String { Bundle.main.bundleIdentifier ?? LoginItem.label }

    static func parts(_ s: String) -> [Int] { s.split(separator: ".").map { Int($0) ?? 0 } }
    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    static func verify(_ data: Data, signatureBase64: String) -> Bool {
        guard let der = Data(base64Encoded: PublicKey.pkcs1Base64),
              let sig = Data(base64Encoded: signatureBase64.trimmingCharacters(in: .whitespacesAndNewlines)) else { return false }
        let attrs: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPublic]
        guard let key = SecKeyCreateWithData(der as CFData, attrs as CFDictionary, nil) else { return false }
        return SecKeyVerifySignature(key, .rsaSignatureMessagePKCS1v15SHA256, data as CFData, sig as CFData, nil)
    }

    private static func get(_ url: URL) -> Data? {
        var req = URLRequest(url: url, timeoutInterval: 60)
        req.setValue("OwlBreak", forHTTPHeaderField: "User-Agent")
        let sem = DispatchSemaphore(value: 0)
        var out: Data?
        URLSession.shared.dataTask(with: req) { data, resp, _ in
            if let http = resp as? HTTPURLResponse, http.statusCode == 200 { out = data }
            sem.signal()
        }.resume()
        sem.wait()
        return out
    }

    /// Runs off the main thread. Calls back (on main) with the newer version and, if downloaded and
    /// verified, the unpacked OwlBreak.app ready to swap in.
    static func check(download: Bool, done: @escaping (String, URL?) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            guard let data = get(URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  var tag = json["tag_name"] as? String else { return }
            if tag.hasPrefix("v") { tag.removeFirst() }
            guard isNewer(tag, than: version) else { return }

            var urls: [String: URL] = [:]
            let prefix = "https://github.com/\(repo)/releases/download/"
            for a in json["assets"] as? [[String: Any]] ?? [] {
                if let name = a["name"] as? String, let u = a["browser_download_url"] as? String,
                   u.hasPrefix(prefix), let url = URL(string: u) { urls[name] = url }
            }
            guard let zipURL = urls["OwlBreak-mac.zip"] else { return }   // a Windows-only release
            var ready: URL?
            if download, let sigURL = urls["OwlBreak-mac.zip.sig"],
               let zip = get(zipURL), let sigData = get(sigURL), let sig = String(data: sigData, encoding: .utf8),
               verify(zip, signatureBase64: sig) {
                ready = unpack(zip, expect: tag)
            }
            DispatchQueue.main.async { done(tag, ready) }
        }
    }

    private static func unpack(_ zip: Data, expect: String) -> URL? {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("owlbreak-update-\(UUID().uuidString)")
        let zipFile = dir.appendingPathComponent("OwlBreak-mac.zip")
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try zip.write(to: zipFile)
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            p.arguments = ["-x", "-k", zipFile.path, dir.path]
            try p.run(); p.waitUntilExit()
            guard p.terminationStatus == 0 else { return nil }
            let app = dir.appendingPathComponent("OwlBreak.app")
            guard let info = Bundle(url: app)?.infoDictionary,
                  info["CFBundleIdentifier"] as? String == bundleID,
                  let v = info["CFBundleShortVersionString"] as? String, !isNewer(expect, than: v) else { return nil }
            return app
        } catch { return nil }
    }

    /// Swap the verified new app into place and relaunch. Leaves everything as it was on failure.
    static func applyAndRelaunch(_ newApp: URL) -> Bool {
        let fm = FileManager.default
        let current = Bundle.main.bundleURL
        let backup = current.deletingLastPathComponent().appendingPathComponent(".OwlBreak-old.app")
        guard fm.isWritableFile(atPath: current.deletingLastPathComponent().path) else { return false }
        try? fm.removeItem(at: backup)
        do { try fm.moveItem(at: current, to: backup) } catch { return false }   // allowed while running
        do { try fm.moveItem(at: newApp, to: current) } catch {
            try? fm.moveItem(at: backup, to: current); return false
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-n", current.path, "--args", "--updated"]
        do { try p.run() } catch {
            try? fm.removeItem(at: current); try? fm.moveItem(at: backup, to: current); return false
        }
        return true
    }

    /// Start of every run: remove the previous version kept during an update.
    static func cleanup() {
        let backup = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(".OwlBreak-old.app")
        try? FileManager.default.removeItem(at: backup)
    }
}
