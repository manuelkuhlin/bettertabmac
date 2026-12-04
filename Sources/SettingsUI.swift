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
        hotkeyError = HotKeys.shared.update(hk) ? nil : String(localized: "This combination could not be registered.")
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
                        Text(verbatim: "BetterTabMac").font(.title3.weight(.semibold))
                        Text("Version \(model.version) – switch windows and tabs with \(model.hotkeyDisplay)")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }

            Section {
                Toggle("Launch at login",
                       isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
                if model.loginNeedsApproval {
                    LabeledContent {
                        Button("Open Login Items …") { LoginItem.openSystemSettings() }
                    } label: {
                        Text("macOS still needs to allow launch at login.").foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                LabeledContent("Switch windows") {
                    HStack(spacing: 6) {
                        Button {
                            model.isRecording ? model.finishRecording(nil) : model.startRecording()
                        } label: {
                            Text(model.isRecording ? String(localized: "Press keys …") : model.hotkeyDisplay)
                                .frame(minWidth: 110)
                        }
                        .disabled(!model.trusted)
                        Button {
                            model.setHotkey(.standard)
                        } label: {
                            Image(systemName: "arrow.counterclockwise")
                        }
                        .help("Reset to ⌥ Tab")
                        .disabled(model.isRecording)
                    }
                }
            } header: {
                Text("Keyboard Shortcut")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Hold the combination and press the key repeatedly, with ⇧ to go back. Click to change it and press the new combination (with ⌘, ⌥ or ⌃).")
                    if let error = model.hotkeyError { Text(error).foregroundStyle(.red) }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("Recent tabs to show") {
                    HStack(spacing: 8) {
                        (model.tabCount == 0 ? Text("Off") : Text(verbatim: "\(model.tabCount)"))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Stepper("", value: $model.tabCount, in: 0...20).labelsHidden()
                    }
                }
            } header: {
                Text("Browser Tabs")
            } footer: {
                Text("Like on Windows: recently used tabs from Safari, Edge, Chrome and others appear as their own entries in the list. 0 turns this off.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("Accessibility") {
                    if model.trusted {
                        Label("Allowed", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Button("Allow …") { model.openAccessibilitySettings() }
                    }
                }
            } header: {
                Text("Permission")
            } footer: {
                Text("Needed to list windows and tabs and bring them to the front. BetterTabMac does not read your keystrokes.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                HStack {
                    Button("Quit BetterTabMac") { NSApp.terminate(nil) }
                    Spacer()
                    Button("Uninstall …", role: .destructive) { model.confirmUninstall = true }
                        .foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .alert("Uninstall BetterTabMac?", isPresented: $model.confirmUninstall) {
            Button("Uninstall", role: .destructive) { Uninstaller.run() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Removes launch at login, the settings and the Accessibility permission, then moves the app to the Trash and quits.")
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
            button.toolTip = String(localized: "BetterTabMac – Settings")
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
