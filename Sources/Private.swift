import AppKit
import ApplicationServices

// Private macOS functions, loaded at runtime via dlsym.
// Each one may be nil after an OS update; callers then fall back to public APIs.

struct PSN { var high: UInt32 = 0; var low: UInt32 = 0 }  // layout of ProcessSerialNumber

typealias AXGetWindowFn = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
typealias AXCreateWithTokenFn = @convention(c) (CFData) -> UnsafeMutableRawPointer?
typealias MainConnectionFn = @convention(c) () -> Int32
typealias CopySpacesForWindowsFn = @convention(c) (Int32, Int32, CFArray) -> UnsafeMutableRawPointer?
// PSN pointers are passed as raw pointers (Swift structs are not C-representable).
typealias SetFrontProcessFn = @convention(c) (UnsafeMutableRawPointer, CGWindowID, UInt32) -> CGError
typealias PostEventRecordFn = @convention(c) (UnsafeMutableRawPointer, UnsafeMutablePointer<UInt8>) -> CGError
typealias GetProcessForPIDFn = @convention(c) (pid_t, UnsafeMutableRawPointer) -> OSStatus
typealias SetSymbolicHotKeyEnabledFn = @convention(c) (Int32, Bool) -> CGError

enum Priv {
    private static let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)

    private static func load<T>(_ names: [String], as _: T.Type) -> T? {
        for name in names {
            if let h = skyLight, let p = dlsym(h, name) { return unsafeBitCast(p, to: T.self) }
            if let p = dlsym(rtldDefault, name) { return unsafeBitCast(p, to: T.self) }
        }
        return nil
    }

    static let axGetWindow = load(["_AXUIElementGetWindow"], as: AXGetWindowFn.self)
    static let axCreateWithToken = load(["_AXUIElementCreateWithRemoteToken"], as: AXCreateWithTokenFn.self)
    static let mainConnection = load(["SLSMainConnectionID", "CGSMainConnectionID"], as: MainConnectionFn.self)
    static let copySpacesForWindows = load(["SLSCopySpacesForWindows", "CGSCopySpacesForWindows"], as: CopySpacesForWindowsFn.self)
    static let setFrontProcess = load(["_SLPSSetFrontProcessWithOptions"], as: SetFrontProcessFn.self)
    static let postEventRecord = load(["SLPSPostEventRecordTo"], as: PostEventRecordFn.self)
    static let getProcessForPID = load(["GetProcessForPID"], as: GetProcessForPIDFn.self)
    static let setSymbolicHotKeyEnabled = load(["SLSSetSymbolicHotKeyEnabled", "CGSSetSymbolicHotKeyEnabled"],
                                               as: SetSymbolicHotKeyEnabledFn.self)
    static let connection: Int32? = mainConnection?()

    static func report() -> String {
        let all: [(String, Bool)] = [
            ("_AXUIElementGetWindow", axGetWindow != nil),
            ("_AXUIElementCreateWithRemoteToken", axCreateWithToken != nil),
            ("SLSMainConnectionID", mainConnection != nil),
            ("SLSCopySpacesForWindows", copySpacesForWindows != nil),
            ("_SLPSSetFrontProcessWithOptions", setFrontProcess != nil),
            ("SLPSPostEventRecordTo", postEventRecord != nil),
            ("GetProcessForPID", getProcessForPID != nil),
            ("SLSSetSymbolicHotKeyEnabled", setSymbolicHotKeyEnabled != nil),
        ]
        let missing = all.filter { !$0.1 }.map(\.0)
        return missing.isEmpty ? "alle privaten APIs verfügbar"
                               : "fehlende private APIs: " + missing.joined(separator: ", ")
    }
}

/// CGWindowID of an AX window element (nil if unknown).
func windowID(_ el: AXUIElement) -> CGWindowID? {
    guard let f = Priv.axGetWindow else { return nil }
    var id: CGWindowID = 0
    return f(el, &id) == .success && id != 0 ? id : nil
}

/// Whether the window sits on any Space (nil if the private API is missing).
func windowIsOnSpace(_ id: CGWindowID) -> Bool? {
    guard let f = Priv.copySpacesForWindows, let cid = Priv.connection else { return nil }
    guard let raw = f(cid, 0x7, [NSNumber(value: id)] as CFArray) else { return false }
    let spaces = Unmanaged<CFArray>.fromOpaque(raw).takeRetainedValue()
    return CFArrayGetCount(spaces) > 0
}

/// AX element for (pid, elementID) via remote token — finds windows on other Spaces.
func axElement(pid: pid_t, elementID: UInt64) -> AXUIElement? {
    guard let f = Priv.axCreateWithToken else { return nil }
    var token = Data(count: 20)
    token.replaceSubrange(0..<4, with: withUnsafeBytes(of: pid) { Data($0) })
    token.replaceSubrange(8..<12, with: withUnsafeBytes(of: Int32(0x636f636f)) { Data($0) })  // "coco"
    token.replaceSubrange(12..<20, with: withUnsafeBytes(of: elementID) { Data($0) })
    guard let raw = f(token as CFData) else { return nil }
    return Unmanaged<AXUIElement>.fromOpaque(raw).takeRetainedValue()
}

/// Bring one specific window to the front, switching Spaces if needed.
func focusWindow(_ item: WinItem) {
    if let app = NSRunningApplication(processIdentifier: item.pid), app.isHidden { app.unhide() }
    if item.minimized {
        AXUIElementSetAttributeValue(item.ax, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
    }

    if bringToFront(pid: item.pid, wid: item.wid) {
        AXUIElementPerformAction(item.ax, kAXRaiseAction as CFString)
        return
    }

    // Fallback with public APIs only (works reliably on the current Space).
    AXUIElementSetAttributeValue(item.ax, kAXMainAttribute as CFString, kCFBooleanTrue)
    AXUIElementPerformAction(item.ax, kAXRaiseAction as CFString)
    AXUIElementSetAttributeValue(AXUIElementCreateApplication(item.pid),
                                 kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    NSRunningApplication(processIdentifier: item.pid)?.activate()
}

/// Make `wid` of process `pid` the front and key window.
/// false if the private APIs are missing or the process is unknown.
@discardableResult
func bringToFront(pid: pid_t, wid: CGWindowID) -> Bool {
    guard let setFront = Priv.setFrontProcess, let post = Priv.postEventRecord,
          let getPSN = Priv.getProcessForPID else { return false }
    var psn = PSN()
    guard getPSN(pid, &psn) == noErr else { return false }
    _ = setFront(&psn, wid, 0x200)  // kCPSUserGenerated
    makeKeyWindow(&psn, wid, post)
    return true
}

// Sends the two window-server event records that make `wid` the key window
// (technique from Hammerspoon issue #370, also used by AltTab and yabai).
private func makeKeyWindow(_ psn: inout PSN, _ wid: CGWindowID, _ post: PostEventRecordFn) {
    var bytes = [UInt8](repeating: 0, count: 0xf8)
    bytes[0x04] = 0xf8
    bytes[0x3a] = 0x10
    withUnsafeBytes(of: wid) { for (i, b) in $0.enumerated() { bytes[0x3c + i] = b } }
    for i in 0x20..<0x30 { bytes[i] = 0xff }
    bytes[0x08] = 0x01
    _ = bytes.withUnsafeMutableBufferPointer { post(&psn, $0.baseAddress!) }
    bytes[0x08] = 0x02
    _ = bytes.withUnsafeMutableBufferPointer { post(&psn, $0.baseAddress!) }
}
