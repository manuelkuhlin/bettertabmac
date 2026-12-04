import AppKit
import ServiceManagement

// MARK: - Hotkey (main thread only)

var hotkey = Hotkey.load()

struct Hotkey: Equatable {
    var keyCode: Int64
    var mods: CGEventFlags   // subset of modifierMask; Shift is reserved for "backwards"
    var keyName: String

    static let modifierMask: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand]
    static let standard = Hotkey(keyCode: 48, mods: .maskAlternate, keyName: "Tab")

    var display: String {
        var s = ""
        if mods.contains(.maskControl) { s += "⌃" }
        if mods.contains(.maskAlternate) { s += "⌥" }
        if mods.contains(.maskCommand) { s += "⌘" }
        return s + " " + keyName
    }

    var isCommandTab: Bool { keyCode == 48 && mods == .maskCommand }

    static func load() -> Hotkey {
        let d = UserDefaults.standard
        guard d.object(forKey: "hotkeyKeyCode") != nil else { return .standard }
        let mods = CGEventFlags(rawValue: UInt64(d.integer(forKey: "hotkeyMods"))).intersection(modifierMask)
        guard !mods.isEmpty else { return .standard }
        return Hotkey(keyCode: Int64(d.integer(forKey: "hotkeyKeyCode")), mods: mods,
                      keyName: d.string(forKey: "hotkeyKeyName") ?? "?")
    }

    func save() {
        let d = UserDefaults.standard
        d.set(Int(keyCode), forKey: "hotkeyKeyCode")
        d.set(Int(mods.rawValue), forKey: "hotkeyMods")
        d.set(keyName, forKey: "hotkeyKeyName")
    }

    /// ⌘/⌥/⌃ of an NSEvent as CGEventFlags (Shift is ignored – it means "backwards").
    static func modifiers(of event: NSEvent) -> CGEventFlags {
        var m: CGEventFlags = []
        if event.modifierFlags.contains(.control) { m.insert(.maskControl) }
        if event.modifierFlags.contains(.option) { m.insert(.maskAlternate) }
        if event.modifierFlags.contains(.command) { m.insert(.maskCommand) }
        return m
    }

    /// Human-readable key name.
    static func keyName(_ keyCode: Int64, _ event: NSEvent?) -> String {
        let special: [Int64: String] = [
            48: "Tab", 49: String(localized: "Space"), 36: "↩", 76: "⌤", 53: "Esc", 51: "⌫", 117: "⌦",
            123: "←", 124: "→", 125: "↓", 126: "↑", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
            98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
        ]
        if let s = special[keyCode] { return s }
        if let chars = event?.charactersIgnoringModifiers,
           !chars.isEmpty, !chars.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) {
            return chars.uppercased()
        }
        return String(localized: "Key \(keyCode)")
    }
}

// MARK: - Launch at login (macOS login item, System Settings → General → Login Items)

enum LoginItem {
    static let label = "io.github.manuelkuhlin.bettertabmac"
    private static var service: SMAppService { .mainApp }

    /// LaunchAgent, only used as a fallback if macOS refuses the login item.
    private static var agentPlist: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static var isEnabled: Bool {
        service.status == .enabled || FileManager.default.fileExists(atPath: agentPlist.path)
    }
    static var needsApproval: Bool { service.status == .requiresApproval }

    static func setEnabled(_ on: Bool) {
        UserDefaults.standard.set(true, forKey: "loginItemConfigured")
        do {
            if on { try service.register() } else { try service.unregister() }
        } catch {
            NSLog("BetterTabMac: %@ login item: %@", on ? "add" : "remove", error.localizedDescription)
        }
        if !on {
            try? FileManager.default.removeItem(at: agentPlist)
        } else if service.status != .enabled && service.status != .requiresApproval {
            writeLaunchAgent()  // fallback if macOS refuses the login item
        }
    }

    /// At launch: replace a LaunchAgent that points to another copy of the app and
    /// switch autostart on once on the very first start.
    static func setUpOnLaunch() {
        if let old = NSDictionary(contentsOf: agentPlist)?["ProgramArguments"] as? [String],
           old.first != Bundle.main.executablePath {
            try? FileManager.default.removeItem(at: agentPlist)
            launchctl(["bootout", "gui/\(getuid())/\(label)"])  // stops an old copy if it still runs
            setEnabled(true)
        }
        if !UserDefaults.standard.bool(forKey: "loginItemConfigured") { setEnabled(true) }
    }

    static func openSystemSettings() { SMAppService.openSystemSettingsLoginItems() }

    static func removeAll() {
        try? service.unregister()
        try? FileManager.default.removeItem(at: agentPlist)
    }

    private static func writeLaunchAgent() {
        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": [Bundle.main.executablePath ?? CommandLine.arguments[0]],
            "RunAtLoad": true,
            "ProcessType": "Interactive",
            "LimitLoadToSessionType": "Aqua",
        ]
        try? FileManager.default.createDirectory(at: agentPlist.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        if let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
            try? data.write(to: agentPlist)
        }
    }

    private static func launchctl(_ args: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
        p.waitUntilExit()
    }
}

// MARK: - System ⌘Tab (must be switched off so ⌘Tab can be registered as our shortcut)

enum NativeCommandTab {
    private static var disabledByUs = false

    private static func set(enabled: Bool) {
        guard let f = Priv.setSymbolicHotKeyEnabled else { return }
        _ = f(1, enabled)  // ⌘Tab
        _ = f(2, enabled)  // ⌘⇧Tab
        disabledByUs = !enabled
    }

    static func apply(for hk: Hotkey) {
        if hk.isCommandTab { set(enabled: false) } else if disabledByUs { set(enabled: true) }
    }
    static func suspend() { set(enabled: false) }  // while recording, so ⌘Tab can be recorded
    static func restore() { if disabledByUs { set(enabled: true) } }
}

// MARK: - Uninstall

enum Uninstaller {
    static func run() {
        NativeCommandTab.restore()
        LoginItem.removeAll()
        UserDefaults.standard.removePersistentDomain(forName: Bundle.main.bundleIdentifier ?? LoginItem.label)
        runTool("/usr/bin/tccutil", ["reset", "Accessibility", LoginItem.label])

        // Move the app to the Trash.
        let url = Bundle.main.bundleURL
        if url.pathExtension == "app" { try? FileManager.default.trashItem(at: url, resultingItemURL: nil) }
        exit(0)
    }

    private static func runTool(_ path: String, _ args: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
        p.waitUntilExit()
    }
}
