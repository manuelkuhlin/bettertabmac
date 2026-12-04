import AppKit
import ApplicationServices

// Recently used browser tabs (Safari, Edge, Chrome, …) as extra entries in the switcher –
// like Windows' Alt+Tab with Edge tabs. Read via the Accessibility API: no browser
// extension, no extra permission. Only the browser's tab bar is read, never page content.

let browserBundleIDs: Set<String> = [
    "com.apple.Safari", "com.apple.SafariTechnologyPreview",
    "com.microsoft.edgemac", "com.microsoft.edgemac.Beta", "com.microsoft.edgemac.Dev", "com.microsoft.edgemac.Canary",
    "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.dev", "com.google.Chrome.canary",
    "org.chromium.Chromium", "com.brave.Browser", "com.vivaldi.Vivaldi", "com.operasoftware.Opera",
    "company.thebrowser.Browser", "org.mozilla.firefox",
]

/// Number of recent tabs shown in the switcher (0 = off). Main thread only.
var browserTabCount: Int = UserDefaults.standard.object(forKey: "browserTabCount") as? Int ?? 5

/// Monotonic "last used" counter shared by windows and tabs, so both can be sorted together.
enum UseClock {
    private static var now = 0
    static func next() -> Int { now += 1; return now }
}

final class TabTracker {
    static let shared = TabTracker()

    private struct Recent { let tab: AXUIElement; let wid: CGWindowID; let pid: pid_t; let used: Int }

    private var recent: [Recent] = []                     // most recently used first
    private var browserPids: [pid_t: Bool] = [:]
    private var observers: [pid_t: AXObserver] = [:]
    private var observedWindows: [CGWindowID: pid_t] = [:]
    private var pendingCheck: Set<pid_t> = []

    var enabled: Bool { browserTabCount > 0 }

    func isBrowser(_ pid: pid_t) -> Bool {
        if let known = browserPids[pid] { return known }
        let result = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier.map(browserBundleIDs.contains) ?? false
        browserPids[pid] = result
        return result
    }

    /// `window` is the focused window of a browser: remember its visible tab as used now.
    func noteActiveTab(window: AXUIElement, wid: CGWindowID, pid: pid_t) {
        guard enabled, isBrowser(pid) else { return }
        watch(pid: pid, window: window, wid: wid)
        guard let tab = tabs(in: window).first(where: { (axValue($0, kAXValueAttribute) as? Int) == 1 }) else { return }
        touch(tab, wid: wid, pid: pid)
    }

    func touch(_ tab: AXUIElement, wid: CGWindowID, pid: pid_t) {
        recent.removeAll { CFEqual($0.tab, tab) }
        recent.insert(Recent(tab: tab, wid: wid, pid: pid, used: UseClock.next()), at: 0)
        if recent.count > 100 { recent.removeLast(recent.count - 100) }
    }

    /// Up to `browserTabCount` recently used tabs that are not the visible tab of their window
    /// (the visible one is already represented by the window entry).
    func tabItems(windows: [CGWindowID: WinItem]) -> [WinItem] {
        guard enabled else { return [] }
        var items: [WinItem] = []
        var dead: [Int] = []
        for (i, r) in recent.enumerated() {
            if items.count >= browserTabCount { break }
            guard let win = windows[r.wid] else { continue }
            var value: CFTypeRef?
            let err = AXUIElementCopyAttributeValue(r.tab, kAXValueAttribute as CFString, &value)
            if err == .invalidUIElement { dead.append(i); continue }  // tab was closed
            guard err == .success, (value as? Int) != 1 else { continue }
            var title = (axValue(r.tab, kAXTitleAttribute) as? String) ?? ""
            if title.isEmpty { title = "Tab" }
            items.append(WinItem(wid: r.wid, pid: r.pid, ax: win.ax, title: title, appName: win.appName,
                                 icon: win.icon, minimized: win.minimized, tab: r.tab, used: r.used))
        }
        for i in dead.reversed() { recent.remove(at: i) }
        return items
    }

    func appTerminated(_ pid: pid_t) {
        recent.removeAll { $0.pid == pid }
        observers[pid] = nil
        observedWindows = observedWindows.filter { $0.value != pid }
        browserPids[pid] = nil
    }

    /// Bring a tab to the front inside its (not yet focused) window.
    static func select(_ tab: AXUIElement) {
        AXUIElementPerformAction(tab, kAXPressAction as CFString)
    }

    // MARK: private

    /// Tab buttons of a browser window. Walks only through container elements of the window
    /// chrome (never into the web page) with a fixed budget, so it stays cheap (~3 ms).
    private func tabs(in window: AXUIElement) -> [AXUIElement] {
        var result: [AXUIElement] = []
        var budget = 400
        collectTabs(window, parentRole: "", depth: 0, into: &result, budget: &budget)
        return result
    }

    private static let containerRoles: Set<String> = ["AXGroup", "AXTabGroup", "AXToolbar", "AXSplitGroup", "AXLayoutArea"]

    private func collectTabs(_ element: AXUIElement, parentRole: String, depth: Int,
                             into result: inout [AXUIElement], budget: inout Int) {
        for child in (axValue(element, kAXChildrenAttribute) as? [AXUIElement]) ?? [] {
            budget -= 1
            if budget < 0 { return }
            let role = (axValue(child, kAXRoleAttribute) as? String) ?? ""
            if role == "AXRadioButton" {
                if parentRole == "AXTabGroup" || (axValue(child, kAXSubroleAttribute) as? String) == "AXTabButton" {
                    result.append(child)
                }
            } else if TabTracker.containerRoles.contains(role) && depth < 8 {
                collectTabs(child, parentRole: role, depth: depth + 1, into: &result, budget: &budget)
            }
        }
    }

    /// Get notified when the user switches tabs (window title changes) or browser windows.
    private func watch(pid: pid_t, window: AXUIElement, wid: CGWindowID) {
        if observers[pid] == nil {
            var observer: AXObserver?
            guard AXObserverCreate(pid, tabObserverCallback, &observer) == .success, let observer else { return }
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            AXObserverAddNotification(observer, AXUIElementCreateApplication(pid),
                                      kAXFocusedWindowChangedNotification as CFString, nil)
            observers[pid] = observer
        }
        if observedWindows[wid] == nil, let observer = observers[pid],
           AXObserverAddNotification(observer, window, kAXTitleChangedNotification as CFString, nil) == .success {
            observedWindows[wid] = pid
        }
    }

    fileprivate func changed(pid: pid_t) {
        guard enabled, !pendingCheck.contains(pid) else { return }
        pendingCheck.insert(pid)
        // Titles change several times while a page loads – check once after things settle.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            self.pendingCheck.remove(pid)
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
            WindowStore.shared.noteFocusedWindow(of: pid)
        }
    }
}

private func tabObserverCallback(_ observer: AXObserver, _ element: AXUIElement,
                                 _ notification: CFString, _ refcon: UnsafeMutableRawPointer?) {
    var pid: pid_t = 0
    guard AXUIElementGetPid(element, &pid) == .success else { return }
    TabTracker.shared.changed(pid: pid)
}
