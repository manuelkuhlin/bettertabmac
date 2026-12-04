import AppKit
import ApplicationServices

struct WinItem {
    let wid: CGWindowID
    let pid: pid_t
    let ax: AXUIElement
    let title: String
    let appName: String
    let icon: NSImage
    let minimized: Bool
    var tab: AXUIElement? = nil   // set for browser-tab entries (window = the tab's window)
    var used: Int = 0             // UseClock value of the last use, 0 = unknown
}

// MARK: - AX helpers (thread-safe, used from the scan queue too)

func axValue(_ el: AXUIElement, _ attr: String) -> CFTypeRef? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success ? v : nil
}

func axElementAttr(_ el: AXUIElement, _ attr: String) -> AXUIElement? {
    guard let v = axValue(el, attr), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
    return unsafeBitCast(v, to: AXUIElement.self)
}

func isRealWindow(_ el: AXUIElement) -> Bool {
    guard let subrole = axValue(el, kAXSubroleAttribute) as? String else { return false }
    return subrole == kAXStandardWindowSubrole || subrole == kAXDialogSubrole
}

// MARK: - Window store: AX cache over all Spaces + most-recently-used order

final class WindowStore {
    static let shared = WindowStore()

    private let ownPid = getpid()
    private var cache: [CGWindowID: (pid: pid_t, el: AXUIElement)] = [:]
    private var scannedIDs: [pid_t: Set<CGWindowID>] = [:]  // CG window IDs known at the last brute-force scan
    private var scanning: Set<pid_t> = []
    private var lastScan: [pid_t: Date] = [:]
    private var used: [CGWindowID: Int] = [:]   // window → UseClock value of its last use
    private var lastFrontPid: pid_t = 0
    private var lastSwitch: (wid: CGWindowID, pid: pid_t, at: Date)?
    private let scanQueue = DispatchQueue(label: "io.github.manuelkuhlin.bettertabmac.scan", qos: .utility)

    func start() {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.25)

        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [unowned self] n in
            guard let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            let prev = lastFrontPid, pid = app.processIdentifier
            lastFrontPid = pid
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                if prev != 0 && prev != pid { self.touchFocused(of: prev) }  // last window of the app we left
                self.touchFocused(of: pid)
            }
        }
        nc.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [unowned self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                for app in self.regularApps().values { self.quickScan(app.processIdentifier) }
                self.noteFrontmost()
            }
        }
        nc.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [unowned self] n in
            guard let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.scan(app.processIdentifier) }
        }
        nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [unowned self] n in
            guard let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            let pid = app.processIdentifier
            cache = cache.filter { $0.value.pid != pid }
            scannedIDs[pid] = nil
            lastScan[pid] = nil
            TabTracker.shared.appTerminated(pid)
        }

        let apps = regularApps()
        for pid in apps.keys { quickScan(pid) }
        noteFrontmost()
        lastFrontPid = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
        for pid in apps.keys { scan(pid) }
    }

    /// Called by the switcher after it focused a window.
    func didSwitch(to item: WinItem) {
        lastSwitch = (item.wid, item.pid, Date())
        if let tab = item.tab { TabTracker.shared.touch(tab, wid: item.wid, pid: item.pid) }
        touch(item.wid)
    }

    /// The app's focused window (and, for browsers, its visible tab) is in use right now.
    func noteFocusedWindow(of pid: pid_t) { touchFocused(of: pid) }

    /// All switchable windows (+ recent browser tabs), most recently used first, minimized last.
    func fetch() -> [WinItem] {
        let apps = regularApps()
        var slowPids: Set<pid_t> = []
        for pid in apps.keys where !quickScan(pid) { slowPids.insert(pid) }
        noteFrontmost()

        let infos = (CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID)
                     as? [[String: Any]]) ?? []
        var zOrder: [CGWindowID: Int] = [:]
        var onScreen: Set<CGWindowID> = []
        var idsByPid: [pid_t: Set<CGWindowID>] = [:]
        for (i, info) in infos.enumerated() {
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  apps[pid] != nil else { continue }
            zOrder[id] = i
            idsByPid[pid, default: []].insert(id)
            if (info[kCGWindowIsOnscreen as String] as? Bool) == true { onScreen.insert(id) }
        }

        // Forget closed windows; background-scan apps owning windows we cannot resolve yet.
        cache = cache.filter { zOrder[$0.key] != nil }
        used = used.filter { zOrder[$0.key] != nil }
        for (pid, ids) in idsByPid {
            let unknown = ids.subtracting(cache.keys).subtracting(scannedIDs[pid] ?? [])
            if !unknown.isEmpty { scan(pid) }
        }

        var items: [WinItem] = []
        for (id, entry) in cache {
            guard let app = apps[entry.pid], !slowPids.contains(entry.pid) else { continue }
            let minimized = (axValue(entry.el, kAXMinimizedAttribute) as? Bool) ?? false
            if !minimized && !app.isHidden && !(windowIsOnSpace(id) ?? onScreen.contains(id)) {
                continue  // e.g. inactive native tabs or ordered-out windows
            }
            let appName = app.localizedName ?? ""
            var title = (axValue(entry.el, kAXTitleAttribute) as? String) ?? ""
            if title.isEmpty { title = appName }
            items.append(WinItem(wid: id, pid: entry.pid, ax: entry.el, title: title, appName: appName,
                                 icon: app.icon ?? NSImage(), minimized: minimized, used: used[id] ?? 0))
        }

        // Recently used browser tabs as extra entries.
        var byWindow: [CGWindowID: WinItem] = [:]
        for item in items { byWindow[item.wid] = item }
        items += TabTracker.shared.tabItems(windows: byWindow)

        items.sort { a, b in
            if a.minimized != b.minimized { return !a.minimized }
            if a.used != b.used { return a.used > b.used }
            return (zOrder[a.wid] ?? .max) < (zOrder[b.wid] ?? .max)
        }
        return items
    }

    // MARK: private

    private func regularApps() -> [pid_t: NSRunningApplication] {
        var apps: [pid_t: NSRunningApplication] = [:]
        for app in NSWorkspace.shared.runningApplications
        where app.activationPolicy == .regular && app.processIdentifier != ownPid {
            apps[app.processIdentifier] = app
        }
        return apps
    }

    /// Windows the app reports itself (current Space + minimized), plus its focused and main
    /// window – Chromium browsers report those even when they sit on another Space.
    /// Returns false if the app did not answer.
    @discardableResult
    private func quickScan(_ pid: pid_t) -> Bool {
        let appEl = AXUIElementCreateApplication(pid)
        var v: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(appEl, kAXWindowsAttribute as CFString, &v)
        if err == .cannotComplete { return false }
        var windows = (v as? [AXUIElement]) ?? []
        for attr in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
            if let w = axElementAttr(appEl, attr) { windows.append(w) }
        }
        for w in windows where isRealWindow(w) {
            if let id = windowID(w) { cache[id] = (pid, w) }
        }
        return true
    }

    /// Brute-force AX elements of one app in the background to find windows on other Spaces / fullscreen.
    /// Gentle on the scanned app: only when windows are missing, at most every 30 s per app,
    /// with short pauses, and it stops as soon as all missing windows are found.
    private func scan(_ pid: pid_t) {
        guard Priv.axCreateWithToken != nil, !scanning.contains(pid) else { return }
        if let last = lastScan[pid], Date().timeIntervalSince(last) < 30 { return }
        let knownIDs = cgWindowIDs(of: pid)
        let missing = knownIDs.subtracting(cache.keys)
        guard !missing.isEmpty else { scannedIDs[pid] = knownIDs; return }
        lastScan[pid] = Date()
        scanning.insert(pid)
        scanQueue.async {
            var found: [(CGWindowID, AXUIElement)] = []
            var stillMissing = missing
            let deadline = Date().addingTimeInterval(1)
            for eid in UInt64(0)..<1000 {
                if stillMissing.isEmpty || Date() > deadline { break }
                if eid % 50 == 49 { usleep(2_000) }  // let the app breathe
                guard let el = axElement(pid: pid, elementID: eid), isRealWindow(el),
                      let id = windowID(el) else { continue }
                found.append((id, el))
                stillMissing.remove(id)
            }
            DispatchQueue.main.async {
                for (id, el) in found { self.cache[id] = (pid, el) }
                self.scannedIDs[pid] = knownIDs
                self.scanning.remove(pid)
            }
        }
    }

    private func cgWindowIDs(of pid: pid_t) -> Set<CGWindowID> {
        let infos = (CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID)
                     as? [[String: Any]]) ?? []
        var ids: Set<CGWindowID> = []
        for info in infos where (info[kCGWindowOwnerPID as String] as? pid_t) == pid
                                && (info[kCGWindowLayer as String] as? Int) == 0 {
            if let id = info[kCGWindowNumber as String] as? CGWindowID { ids.insert(id) }
        }
        return ids
    }

    private func noteFrontmost() {
        if let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier { touchFocused(of: pid) }
    }

    private func touchFocused(of pid: pid_t) {
        guard pid != ownPid else { return }
        // Right after our own switch the app may still report its old focused window.
        if let s = lastSwitch, s.pid == pid, Date().timeIntervalSince(s.at) < 1 { touch(s.wid); return }
        guard let w = axElementAttr(AXUIElementCreateApplication(pid), kAXFocusedWindowAttribute),
              let id = windowID(w) else { return }
        if cache[id] == nil, isRealWindow(w) { cache[id] = (pid, w) }
        TabTracker.shared.noteActiveTab(window: w, wid: id, pid: pid)  // tab first, so it sorts right behind the window
        touch(id)
    }

    private func touch(_ id: CGWindowID) {
        used[id] = UseClock.next()
    }
}
