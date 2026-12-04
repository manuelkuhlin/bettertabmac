import AppKit
import SwiftUI

// MARK: - Model

final class SettingsModel: ObservableObject {
    static let shared = SettingsModel()

    @Published var launchAtLogin = LoginItem.isEnabled
    @Published var loginNeedsApproval = LoginItem.needsApproval
    @Published var tabCount = browserTabCount {
        didSet {
            browserTabCount = tabCount
            UserDefaults.standard.set(tabCount, forKey: "browserTabCount")
        }
    }
    @Published var hotkeyDisplay = hotkey.display
    @Published var hotkeyError: String?
    @Published var isRecording = false
    @Published var trusted = AXIsProcessTrusted()
    @Published var confirmUninstall = false  // (no @State: its macro plugin is missing without Xcode)

    private var recordMonitor: Any?

    var version: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "–"
    }

    func refresh() {
        launchAtLogin = LoginItem.isEnabled
        loginNeedsApproval = LoginItem.needsApproval
        trusted = AXIsProcessTrusted()
    }

    func setLaunchAtLogin(_ on: Bool) {
        LoginItem.setEnabled(on)
        refresh()
    }

    /// Records the next key press in the settings window only (local monitor – no global hook).
    func startRecording() {
        guard !isRecording else { return }
        Switcher.shared.cancel()
        HotKeys.shared.suspend()     // so pressing the current shortcut is recorded, not executed
        NativeCommandTab.suspend()   // so ⌘Tab reaches the window and can be recorded
        isRecording = true
        recordMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.record(event)
            return nil
        }
    }

    private func record(_ event: NSEvent) {
        let mods = Hotkey.modifiers(of: event)
        let key = Int64(event.keyCode)
        if key == 53 && mods.isEmpty { finishRecording(nil); return }   // Esc = cancel
        guard !mods.isEmpty else { NSSound.beep(); return }             // needs ⌘, ⌥ or ⌃
        finishRecording(Hotkey(keyCode: key, mods: mods, keyName: Hotkey.keyName(key, event)))
    }

    /// nil = recording cancelled
    func finishRecording(_ hk: Hotkey?) {
        guard isRecording else { return }
        isRecording = false
        if let m = recordMonitor { NSEvent.removeMonitor(m) }
        recordMonitor = nil
        setHotkey(hk ?? hotkey)
    }

    func setHotkey(_ hk: Hotkey) {
        hotkey = hk
        hk.save()
        hotkeyDisplay = hk.display
        NativeCommandTab.apply(for: hk)
        hotkeyError = HotKeys.shared.update(hk) ? nil : "Diese Kombination konnte nicht registriert werden."
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

// MARK: - View (System Settings style)

struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 52, height: 52)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("BetterTabMac").font(.title3.weight(.semibold))
                        Text("Version \(model.version) – Fenster und Tabs wechseln mit \(model.hotkeyDisplay)")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }

            Section {
                Toggle("Beim Anmelden automatisch starten",
                       isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
                if model.loginNeedsApproval {
                    LabeledContent {
                        Button("Anmeldeobjekte öffnen …") { LoginItem.openSystemSettings() }
                    } label: {
                        Text("macOS muss den Autostart noch erlauben.").foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                LabeledContent("Fenster wechseln") {
                    HStack(spacing: 6) {
                        Button {
                            model.isRecording ? model.finishRecording(nil) : model.startRecording()
                        } label: {
                            Text(model.isRecording ? "Tasten drücken …" : model.hotkeyDisplay)
                                .frame(minWidth: 110)
                        }
                        .disabled(!model.trusted)
                        Button {
                            model.setHotkey(.standard)
                        } label: {
                            Image(systemName: "arrow.counterclockwise")
                        }
                        .help("Auf ⌥ Tab zurücksetzen")
                        .disabled(model.isRecording)
                    }
                }
            } header: {
                Text("Tastenkombination")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Kombination halten und die Taste mehrmals drücken, mit ⇧ rückwärts. "
                         + "Zum Ändern klicken und die neue Kombination drücken (mit ⌘, ⌥ oder ⌃).")
                    if let error = model.hotkeyError { Text(error).foregroundStyle(.red) }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("Zuletzt genutzte Tabs anzeigen") {
                    HStack(spacing: 8) {
                        Text(model.tabCount == 0 ? "Aus" : "\(model.tabCount)")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Stepper("", value: $model.tabCount, in: 0...20).labelsHidden()
                    }
                }
            } header: {
                Text("Browser-Tabs")
            } footer: {
                Text("Wie unter Windows: Die zuletzt benutzten Tabs aus Safari, Edge, Chrome & Co. "
                     + "erscheinen als eigene Einträge in der Liste. 0 schaltet die Funktion aus.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("Bedienungshilfen") {
                    if model.trusted {
                        Label("Erlaubt", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Button("Erlauben …") { model.openAccessibilitySettings() }
                    }
                }
            } header: {
                Text("Berechtigung")
            } footer: {
                Text("Wird gebraucht, um Fenster und Tabs aufzulisten und nach vorne zu holen. "
                     + "BetterTabMac liest keine Tastatureingaben mit.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                HStack {
                    Button("BetterTabMac beenden") { NSApp.terminate(nil) }
                    Spacer()
                    Button("Deinstallieren …", role: .destructive) { model.confirmUninstall = true }
                        .foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .alert("BetterTabMac deinstallieren?", isPresented: $model.confirmUninstall) {
            Button("Deinstallieren", role: .destructive) { Uninstaller.run() }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Autostart, Einstellungen und die Bedienungshilfen-Freigabe werden entfernt, "
                 + "die App wird in den Papierkorb gelegt und beendet.")
        }
    }
}

// MARK: - Menu bar icon + settings window

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var previousApp: NSRunningApplication?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "macwindow.on.rectangle", accessibilityDescription: "BetterTabMac")
                ?? NSImage(systemSymbolName: "rectangle.stack", accessibilityDescription: "BetterTabMac")
            button.toolTip = "BetterTabMac – Einstellungen"
            button.target = self
            button.action = #selector(showSettings)
        }
        statusItem = item

        LoginItem.setUpOnLaunch()
        // First start (or permission missing): show the settings so the user sees what to do.
        let firstLaunch = !UserDefaults.standard.bool(forKey: "didLaunchBefore")
        UserDefaults.standard.set(true, forKey: "didLaunchBefore")
        if firstLaunch || !AXIsProcessTrusted() { showSettings() }
    }

    // Double-click on BetterTabMac.app while it is already running
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        NativeCommandTab.restore()
    }

    @objc func showSettings() {
        if settingsWindow == nil {
            let controller = NSHostingController(rootView: SettingsView(model: .shared))
            controller.sizingOptions = .preferredContentSize
            let window = NSWindow(contentViewController: controller)
            window.title = "BetterTabMac"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.collectionBehavior = [.moveToActiveSpace]
            window.delegate = self
            window.center()
            settingsWindow = window
        }
        if !(settingsWindow?.isVisible ?? false) {
            let front = NSWorkspace.shared.frontmostApplication
            previousApp = front?.processIdentifier == getpid() ? nil : front
        }
        SettingsModel.shared.refresh()
        guard let window = settingsWindow else { return }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        // Since macOS 14, activate() is only a request. If it is ignored, the window would open
        // behind the other apps, so force it to the front like any window picked in the switcher.
        window.orderFrontRegardless()
        bringToFront(pid: getpid(), wid: CGWindowID(window.windowNumber))
    }

    // Recording only works while the settings window has focus.
    func windowDidResignKey(_ notification: Notification) {
        SettingsModel.shared.finishRecording(nil)
    }

    func windowWillClose(_ notification: Notification) {
        SettingsModel.shared.finishRecording(nil)
        // Give focus back to the app that was in front before.
        if let prev = previousApp {
            NSApp.yieldActivation(to: prev)
            prev.activate()
        }
        previousApp = nil
    }
}
