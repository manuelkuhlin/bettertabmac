import AppKit
import SwiftUI

// BetterTabMac – hold ⌥ and press Tab to switch between windows (all Spaces, fullscreen included).

// MARK: - UI

final class SwitcherModel: ObservableObject {
    @Published var items: [WinItem] = []
    @Published var selected = 0
}

let rowHeight: CGFloat = 36
let listPadding: CGFloat = 8

struct SwitcherView: View {
    @ObservedObject var model: SwitcherModel

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    ForEach(model.items.indices, id: \.self) { i in
                        row(model.items[i], selected: i == model.selected).id(i)
                    }
                }
                .padding(listPadding)
            }
            .onChange(of: model.selected) { _, i in proxy.scrollTo(i) }
            .onChange(of: model.items.map(\.wid)) { _, _ in proxy.scrollTo(model.selected) }
        }
    }

    private func row(_ item: WinItem, selected: Bool) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: item.icon).resizable().frame(width: 24, height: 24)
            Text(item.title).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 12)
            if item.minimized { Image(systemName: "minus.circle").opacity(0.6) }
            Text(item.tab != nil ? "Tab · \(item.appName)" : item.appName).lineLimit(1).opacity(0.6)
        }
        .font(.system(size: 13))
        .foregroundStyle(selected ? Color.white : Color.primary)
        .padding(.horizontal, 10)
        .frame(height: rowHeight)
        .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.accentColor : Color.clear))
    }
}

// MARK: - Switcher state (main thread only)

final class Switcher {
    static let shared = Switcher()
    let model = SwitcherModel()
    private(set) var isActive = false
    private var releaseTimer: Timer?

    private lazy var panel: NSPanel = {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: true)
        p.level = .popUpMenu
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false

        let fx = NSVisualEffectView()
        fx.material = .popover
        fx.state = .active
        fx.blendingMode = .behindWindow
        fx.wantsLayer = true
        fx.layer?.cornerRadius = 14
        fx.layer?.masksToBounds = true

        let host = NSHostingView(rootView: SwitcherView(model: model))
        host.sizingOptions = []
        host.autoresizingMask = [.width, .height]
        fx.addSubview(host)
        p.contentView = fx
        return p
    }()

    func open(reverse: Bool) {
        guard !isActive else { move(reverse ? -1 : 1); return }
        isActive = true
        HotKeys.shared.registerNavigation(for: hotkey)
        let items = WindowStore.shared.fetch()
        model.items = items
        model.selected = items.isEmpty ? 0 : (reverse ? items.count - 1 : min(1, items.count - 1))

        // Only show the panel if the modifier is still held – a quick ⌥Tab switches without flicker.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self, self.isActive, !self.model.items.isEmpty else { return }
            self.showPanel()
        }
        // Switch as soon as the modifier is released. Polled only while the list is open –
        // there is no keyboard hook.
        let t = Timer(timeInterval: 0.02, repeats: true) { [weak self] _ in
            if !CGEventSource.flagsState(.combinedSessionState).contains(hotkey.mods) { self?.confirm() }
        }
        RunLoop.main.add(t, forMode: .common)
        releaseTimer = t
    }

    func move(_ delta: Int) {
        guard isActive, !model.items.isEmpty else { return }
        let n = model.items.count
        model.selected = ((model.selected + delta) % n + n) % n
    }

    func confirm() {
        guard isActive else { return }
        let item = model.items.indices.contains(model.selected) ? model.items[model.selected] : nil
        close()
        if let item {
            if let tab = item.tab { TabTracker.select(tab) }  // pick the tab first, then raise its window
            WindowStore.shared.didSwitch(to: item)
            focusWindow(item)
        }
    }

    func cancel() {
        guard isActive else { return }
        close()
    }

    private func close() {
        isActive = false
        HotKeys.shared.unregisterNavigation()
        releaseTimer?.invalidate()
        releaseTimer = nil
        panel.orderOut(nil)
        model.items = []
    }

    private func showPanel() {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main
        else { return }
        let vf = screen.visibleFrame
        let w = min(640, vf.width - 40)
        let h = min(CGFloat(model.items.count) * rowHeight + 2 * listPadding, vf.height * 0.6)
        panel.setFrame(NSRect(x: vf.midX - w / 2, y: vf.midY - h / 2, width: w, height: h), display: true)
        panel.orderFrontRegardless()
        panel.invalidateShadow()
    }
}

// MARK: - Start
//
// Keyboard: BetterTabMac has NO keyboard hook. Only the configured shortcut is registered with
// the system (see HotKeys.swift); all other keystrokes never reach BetterTabMac.

if CommandLine.arguments.contains("--check") {
    print("BetterTabMac: \(Priv.report())")
    print("BetterTabMac: Bedienungshilfen erlaubt: \(AXIsProcessTrusted() ? "ja" : "nein")")
    print("BetterTabMac: Tastenkombination: \(hotkey.display)")
    exit(0)
}

// Only one instance (e.g. started manually while the LaunchAgent copy is running).
// Wait up to 2 s in case an old instance is just shutting down (reinstall).
let ownBundleID = Bundle.main.bundleIdentifier ?? LoginItem.label
for attempt in 1...20 {
    let others = NSRunningApplication.runningApplications(withBundleIdentifier: ownBundleID)
        .filter { $0.processIdentifier != getpid() && !$0.isTerminated }
    if others.isEmpty { break }
    if attempt == 20 { NSLog("BetterTabMac läuft bereits – beende diese Instanz"); exit(0) }
    usleep(100_000)
}

let app = NSApplication.shared
let appDelegate = AppDelegate()  // NSApplication.delegate is weak – keep a strong reference
app.delegate = appDelegate
app.setActivationPolicy(.accessory)

// No App Nap: a throttled background app would react to the shortcut with a delay.
let appNapBlocker = ProcessInfo.processInfo.beginActivity(
    options: .userInitiatedAllowingIdleSystemSleep, reason: "BetterTabMac reagiert auf die Tastenkombination")

NSLog("BetterTabMac: %@", Priv.report())

// launchctl bootout / logout send SIGTERM: switch the system ⌘Tab back on before quitting.
signal(SIGTERM, SIG_IGN)
let sigtermSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
sigtermSource.setEventHandler { NativeCommandTab.restore(); exit(0) }
sigtermSource.resume()

HotKeys.shared.installHandler()
var switcherStarted = false

/// Activates the shortcut as soon as the Accessibility permission (needed to list and focus
/// windows) is granted; keeps the settings UI in sync.
func checkPermission() {
    let trusted = AXIsProcessTrusted()
    if SettingsModel.shared.trusted != trusted { SettingsModel.shared.trusted = trusted }
    guard trusted, !switcherStarted else { return }
    switcherStarted = true
    WindowStore.shared.start()
    NativeCommandTab.apply(for: hotkey)
    if HotKeys.shared.enable(hotkey) {
        NSLog("BetterTabMac: aktiv – %@ wechselt Fenster", hotkey.display)
    } else {
        NSLog("BetterTabMac: Tastenkombination %@ konnte nicht registriert werden", hotkey.display)
        SettingsModel.shared.hotkeyError = "Diese Kombination konnte nicht registriert werden."
    }
}

if !AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) {
    NSLog("BetterTabMac: warte auf Bedienungshilfen-Berechtigung …")
}
checkPermission()
Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in checkPermission() }

app.run()
