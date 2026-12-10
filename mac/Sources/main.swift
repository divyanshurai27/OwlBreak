// OwlBreak for macOS: entry point.
//   --test           1-minute interval
//   --preview        show a break right away
//   --render-frames  dir: write sample frames as PNG and exit (used by CI to check the drawing)
import Cocoa

let args = CommandLine.arguments
if let i = args.firstIndex(of: "--render-frames"), i + 1 < args.count {
    Scene.renderFrames(dir: args[i + 1])
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate(test: args.contains("--test"), preview: args.contains("--preview"))
app.delegate = delegate
app.setActivationPolicy(.accessory)   // menu bar only, no Dock icon
app.run()
