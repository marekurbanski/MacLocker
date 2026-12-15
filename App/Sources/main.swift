import AppKit

// MacLocker: menu bar app (no Dock icon, see LSUIElement in Info.plist).
//   MacLocker.app/Contents/MacOS/MacLocker --version   prints the version
//   MacLocker.app/Contents/MacOS/MacLocker --folder    prints the .credentials folder

let args = CommandLine.arguments
if args.contains("--version") {
    let info = Bundle.main.infoDictionary ?? [:]
    print("MacLocker \(info["CFBundleShortVersionString"] as? String ?? "?") (build \(info["CFBundleVersion"] as? String ?? "?"))")
    exit(0)
}
if args.contains("--folder") {
    print(Store.folder.path)
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
