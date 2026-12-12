// OwlBreak for macOS: entry point.
//   --test                     1-minute interval
//   --preview                  show a break right away (add --water for the water break)
//   --render-frames dir [lang] write sample frames as PNG and exit (CI checks the drawing)
//   --verify file sig          exit 0 if the file's signature matches the built-in public key
//   --in-call                  exit 0 if a call is going on (an app is recording from a microphone)
import Cocoa

let args = CommandLine.arguments
if let i = args.firstIndex(of: "--render-frames"), i + 1 < args.count {
    Scene.renderFrames(dir: args[i + 1], lang: i + 2 < args.count ? args[i + 2] : nil)
    WaterScene.renderFrames(dir: args[i + 1])
    exit(0)
}
if let i = args.firstIndex(of: "--verify"), i + 2 < args.count {
    guard let data = FileManager.default.contents(atPath: args[i + 1]),
          let sig = try? String(contentsOfFile: args[i + 2], encoding: .utf8) else { exit(2) }
    exit(Updater.verify(data, signatureBase64: sig) ? 0 : 1)
}

if args.contains("--in-call") { exit(CallDetector.inUse() ? 0 : 1) }

let app = NSApplication.shared
let delegate = AppDelegate(test: args.contains("--test"), preview: args.contains("--preview"), updated: args.contains("--updated"),
                           water: args.contains("--water"))
app.delegate = delegate
app.setActivationPolicy(.accessory)   // menu bar only, no Dock icon
app.run()
