// Renders the README animation (docs/demo.gif), a still image (docs/screenshot.png) and the
// GitHub social preview (docs/social-preview.png). Used by scripts/make-demo.sh.
//
// The list rows are the app's real SwitcherList (Sources/SwitcherView.swift). The desktop,
// windows and titles are sample content, so no real window titles end up in the images.
import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

let canvas = CGSize(width: 900, height: 560)
let menuBarHeight: CGFloat = 24

// MARK: - Sample windows and tabs

let safari = "/Applications/Safari.app"
let dummy = AXUIElementCreateApplication(getpid())

func entry(_ title: String, _ app: String, _ path: String, wid: CGWindowID,
           tab: Bool = false, minimized: Bool = false) -> WinItem {
    WinItem(wid: wid, pid: 0, ax: dummy, title: title, appName: app,
            icon: NSWorkspace.shared.icon(forFile: path), minimized: minimized, tab: tab ? dummy : nil)
}

let items: [WinItem] = [
    entry("Ideas for the weekend", "Notes", "/System/Applications/Notes.app", wid: 1),
    entry("Apple Developer Documentation", "Safari", safari, wid: 2),
    entry("Swift Forums", "Safari", safari, wid: 2, tab: true),
    entry("Inbox", "Mail", "/System/Applications/Mail.app", wid: 3),
    entry("~ — zsh", "Terminal", "/System/Applications/Utilities/Terminal.app", wid: 4),
    entry("Hacker News", "Safari", safari, wid: 2, tab: true),
    entry("Downloads", "Finder", "/System/Library/CoreServices/Finder.app", wid: 5),
    entry("Invoice.pdf", "Preview", "/System/Applications/Preview.app", wid: 6, minimized: true),
]

// MARK: - Scene

struct Keys: OptionSet {
    let rawValue: Int
    static let option = Keys(rawValue: 1), shift = Keys(rawValue: 2), tab = Keys(rawValue: 4)
}

struct Shot {
    var selected: Int?        // nil = switcher closed
    var keys: Keys = []
    var safariInFront = false
}

func placeholder(_ width: CGFloat, _ opacity: Double = 0.09) -> some View {
    RoundedRectangle(cornerRadius: 3).fill(Color.black.opacity(opacity)).frame(width: width, height: 8)
}

func trafficLights() -> some View {
    HStack(spacing: 8) {
        ForEach([0xFF5F57, 0xFEBC2E, 0x28C840], id: \.self) { c in
            Circle().fill(Color(hex: c)).frame(width: 12, height: 12)
        }
    }
}

func window<Content: View>(_ size: CGSize, @ViewBuilder _ content: () -> Content) -> some View {
    content()
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.black.opacity(0.15), lineWidth: 0.5))
        .compositingGroup()   // one shadow for the whole window, not one per element
        .shadow(color: .black.opacity(0.18), radius: 10, y: 5)
}

struct NotesWindow: View {
    var body: some View {
        window(CGSize(width: 500, height: 320)) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 14) {
                    trafficLights().padding(.bottom, 10)
                    RoundedRectangle(cornerRadius: 6).fill(Color(hex: 0xF7D66B).opacity(0.55))
                        .frame(height: 34)
                        .overlay(alignment: .leading) { placeholder(90, 0.2).padding(.leading, 10) }
                    ForEach([110, 80, 100, 70], id: \.self) { placeholder(CGFloat($0)).padding(.leading, 10) }
                }
                .padding(14)
                .frame(width: 170, alignment: .topLeading)
                .frame(maxHeight: .infinity, alignment: .top)
                .background(Color(white: 0.955))
                VStack(alignment: .leading, spacing: 10) {
                    Text(verbatim: "Ideas for the weekend").font(.system(size: 20, weight: .bold))
                        .padding(.top, 36).padding(.bottom, 6)
                    ForEach(["Farmers market on Saturday", "Bike ride to the lake", "Finish the photo book",
                             "Try the new pasta recipe"], id: \.self) {
                        Text(verbatim: "•  \($0)").font(.system(size: 13))
                    }
                }
                .foregroundStyle(Color(white: 0.15))
                .padding(.horizontal, 22)
            }
        }
    }
}

struct SafariWindow: View {
    var active: Int   // index of the visible tab
    let tabs = ["Apple Developer Documentation", "Swift Forums", "Hacker News"]
    let urls = ["developer.apple.com", "forums.swift.org", "news.ycombinator.com"]

    var body: some View {
        window(CGSize(width: 560, height: 380)) {
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    trafficLights()
                    RoundedRectangle(cornerRadius: 7).fill(Color.white)
                        .overlay(Text(verbatim: urls[active]).font(.system(size: 12)).foregroundStyle(.secondary))
                        .frame(height: 26)
                        .padding(.horizontal, 40)
                }
                .padding(.horizontal, 14).frame(height: 44)
                HStack(spacing: 4) {
                    ForEach(tabs.indices, id: \.self) { i in
                        Text(verbatim: tabs[i]).font(.system(size: 11)).lineLimit(1)
                            .foregroundStyle(i == active ? Color.primary : Color.secondary)
                            .padding(.horizontal, 10)
                            .frame(maxWidth: .infinity, minHeight: 26)
                            .background(RoundedRectangle(cornerRadius: 6)
                                .fill(i == active ? Color.white : Color.black.opacity(0.05)))
                    }
                }
                .padding(.horizontal, 8).padding(.bottom, 6)
                VStack(alignment: .leading, spacing: 12) {
                    Text(verbatim: tabs[active]).font(.system(size: 22, weight: .bold)).padding(.bottom, 4)
                    ForEach([420, 380, 440, 300, 410, 350, 220], id: \.self) { placeholder(CGFloat($0)) }
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Color.white)
            }
            .background(Color(white: 0.93))
        }
    }
}

struct MailWindow: View {
    var body: some View {
        window(CGSize(width: 330, height: 300)) {
            VStack(alignment: .leading, spacing: 16) {
                trafficLights().padding(.bottom, 8)
                ForEach(0..<5, id: \.self) { i in
                    HStack(spacing: 10) {
                        Circle().fill(Color(hex: 0x3E8BF7).opacity(i < 2 ? 1 : 0)).frame(width: 8, height: 8)
                        VStack(alignment: .leading, spacing: 6) { placeholder(120, 0.18); placeholder(220) }
                    }
                }
            }
            .padding(14)
        }
    }
}

struct MenuBar: View {
    var app: String
    var body: some View {
        HStack(spacing: 18) {
            Image(systemName: "apple.logo")
            Text(verbatim: app).fontWeight(.bold)
            ForEach(app == "Safari" ? ["File", "Edit", "View", "History", "Bookmarks", "Window", "Help"]
                                    : ["File", "Edit", "Format", "View", "Window", "Help"], id: \.self) { Text(verbatim: $0) }
            Spacer()
            Image(systemName: "macwindow.on.rectangle")   // BetterTabMac's menu bar icon
            Image(systemName: "wifi")
            Image(systemName: "battery.75percent")
            Text(verbatim: "Fri 9:41")
        }
        .font(.system(size: 13))
        .foregroundStyle(Color.black.opacity(0.85))
        .padding(.horizontal, 14)
        .frame(height: menuBarHeight)
        .background(Color.white.opacity(0.55))
    }
}

struct KeyCap: View {
    var symbol: String, name: String, down: Bool
    var body: some View {
        VStack(spacing: 1) {
            Text(verbatim: symbol).font(.system(size: 16, weight: .semibold))
            Text(verbatim: name).font(.system(size: 9, weight: .medium))
        }
        .foregroundStyle(down ? Color.black : Color.white.opacity(0.75))
        .frame(width: 66, height: 40)
        .background(RoundedRectangle(cornerRadius: 7).fill(down ? Color.white : Color.white.opacity(0.14)))
        .offset(y: down ? 1.5 : 0)
    }
}

/// The switcher panel as the app shows it: the real list on a rounded, light material.
struct Panel: View {
    var items: [WinItem]
    var selected: Int
    var body: some View {
        SwitcherList(items: items, selected: selected)
            .frame(width: 640)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color(white: 0.975).opacity(0.96)))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.black.opacity(0.12), lineWidth: 0.5))
            .compositingGroup()
            .shadow(color: .black.opacity(0.3), radius: 24, y: 10)
    }
}

struct Wallpaper: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x8FB4F2), Color(hex: 0x9C8DE8)], startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [Color(hex: 0xF5C3D8).opacity(0.7), .clear], center: .bottomLeading, startRadius: 10, endRadius: 520)
        }
    }
}

struct Scene: View {
    var shot: Shot

    var body: some View {
        ZStack(alignment: .topLeading) {
            Wallpaper()
            MailWindow().offset(x: 540, y: 58)
            if shot.safariInFront {
                NotesWindow().offset(x: 330, y: 140)
                SafariWindow(active: 1).offset(x: 40, y: 64)
            } else {
                SafariWindow(active: 0).offset(x: 40, y: 64)
                NotesWindow().offset(x: 330, y: 140)
            }
            MenuBar(app: shot.safariInFront ? "Safari" : "Notes").frame(width: canvas.width)
            if let selected = shot.selected {
                // Same placement as the app: centered on the screen below the menu bar.
                let height = CGFloat(items.count) * rowHeight + 2 * listPadding
                Panel(items: items, selected: selected)
                    .offset(x: (canvas.width - 640) / 2,
                            y: menuBarHeight + (canvas.height - menuBarHeight - height) / 2)
            }
            HStack(spacing: 8) {
                KeyCap(symbol: "⌥", name: "option", down: shot.keys.contains(.option))
                KeyCap(symbol: "⇧", name: "shift", down: shot.keys.contains(.shift))
                KeyCap(symbol: "⇥", name: "tab", down: shot.keys.contains(.tab))
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.55)))
            .frame(width: canvas.width)
            .offset(y: canvas.height - 66)
        }
        .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
        .clipped()
        .environment(\.colorScheme, .light)
    }
}

struct SocialPreview: View {
    var body: some View {
        HStack(spacing: 44) {
            VStack(alignment: .leading, spacing: 18) {
                Image(nsImage: NSImage(contentsOfFile: "Resources/AppIcon.png") ?? NSImage())
                    .resizable().frame(width: 150, height: 150).padding(.leading, -14)
                Text(verbatim: "BetterTabMac").font(.system(size: 62, weight: .bold))
                Text(verbatim: "Alt+Tab for macOS: every window and your recent browser tabs.")
                    .font(.system(size: 27, weight: .medium)).opacity(0.9)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(.white)
            .frame(width: 470, alignment: .leading)
            Panel(items: Array(items.prefix(6)), selected: 2)
        }
        .frame(width: 1280, height: 640)
        .background(LinearGradient(colors: [Color(hex: 0x6A9BFF), Color(hex: 0x3340D6)], startPoint: .top, endPoint: .bottom))
        .environment(\.colorScheme, .light)
    }
}

extension Color {
    init(hex: Int) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255)
    }
}

// MARK: - Output

@MainActor
func render<V: View>(_ view: V, scale: CGFloat) -> CGImage {
    let renderer = ImageRenderer(content: view)
    renderer.scale = scale
    guard let image = renderer.cgImage else { fatalError("rendering failed") }
    // ImageRenderer may return a 16-bit HDR image; browsers expect plain 8-bit sRGB.
    let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                              bytesPerRow: 0, space: srgb, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { fatalError("rendering failed") }
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return ctx.makeImage()!
}

func write(_ frames: [(CGImage, Double)], as type: UTType, to url: URL) {
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, frames.count, nil)
    else { fatalError("cannot write \(url.path)") }
    if type == .gif {
        CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
    }
    for (image, delay) in frames {
        let props = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay,
                                                     kCGImagePropertyGIFUnclampedDelayTime: delay]]
        CGImageDestinationAddImage(dest, image, type == .gif ? props as CFDictionary : nil)
    }
    guard CGImageDestinationFinalize(dest) else { fatalError("cannot write \(url.path)") }
    print("✓ \(url.path)")
}

@main
struct MakeDemo {
    @MainActor static func main() {
        _ = NSApplication.shared
        let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "docs")
        let scale = 1.5

        // Hold ⌥, press Tab three times (each press moves down), ⇧Tab once (back), release ⌥.
        let script: [(Shot, Double)] = [
            (Shot(selected: nil), 1.6),
            (Shot(selected: 1, keys: [.option, .tab]), 0.3),
            (Shot(selected: 1, keys: [.option]), 0.6),
            (Shot(selected: 2, keys: [.option, .tab]), 0.3),
            (Shot(selected: 2, keys: [.option]), 0.6),
            (Shot(selected: 3, keys: [.option, .tab]), 0.3),
            (Shot(selected: 3, keys: [.option]), 0.6),
            (Shot(selected: 2, keys: [.option, .shift, .tab]), 0.3),
            (Shot(selected: 2, keys: [.option, .shift]), 0.3),
            (Shot(selected: 2, keys: [.option]), 0.8),
            (Shot(selected: nil, safariInFront: true), 2.6),
        ]
        write(script.map { (render(Scene(shot: $0.0), scale: scale), $0.1) }, as: .gif, to: out.appendingPathComponent("demo.gif"))
        write([(render(Scene(shot: Shot(selected: 2, keys: [.option])), scale: 2), 0)], as: .png,
              to: out.appendingPathComponent("screenshot.png"))
        write([(render(SocialPreview(), scale: 1), 0)], as: .png, to: out.appendingPathComponent("social-preview.png"))
    }
}
