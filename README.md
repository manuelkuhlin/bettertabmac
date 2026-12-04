<p align="center">
  <img src="Resources/AppIcon.png" width="128" alt="">
</p>

<h1 align="center">BetterTabMac</h1>

<p align="center">
  <b>Alt+Tab for macOS, the way Windows does it:</b> switch between all your windows <i>and</i> your recently used browser tabs, across desktops and fullscreen apps.
</p>

<p align="center">
  <a href="https://github.com/manuelkuhlin/bettertabmac/releases/latest/download/BetterTabMac.dmg"><b>⬇ Download for macOS</b></a>
  &nbsp;·&nbsp; free and open source &nbsp;·&nbsp; macOS 14 or later
</p>

<p align="center">
  <img src="docs/demo.gif" width="760" alt="Holding ⌥ and pressing Tab opens a list of all windows and recently used Safari tabs. Releasing ⌥ switches to the selected tab.">
</p>

## Why

The macOS ⌘Tab switches between apps, not windows. BetterTabMac lists every window instead:

- **Every window:** including windows on other desktops, in fullscreen and minimized ones.
- **Browser tabs, too:** your recently used tabs from Safari, Chrome, Edge, Firefox, Arc, Brave, Vivaldi and Opera show up as their own entries, like Edge tabs in the Windows Alt+Tab.
- **No keyboard hook:** it only registers its shortcut with macOS and never sees what you type.
- **Small and readable:** a menu bar app in about 1,300 lines of Swift, with no dependencies.
- **In English and German.**

## Installation

1. Download [**BetterTabMac.dmg**](https://github.com/manuelkuhlin/bettertabmac/releases/latest/download/BetterTabMac.dmg). It runs on macOS 14 or later, on Apple silicon and Intel Macs.
2. Open the file and drag **BetterTabMac** onto the **Applications** folder.
3. Start BetterTabMac from your Applications folder. macOS blocks it the first time, because the app is not notarized by Apple:
   - **macOS 15 or later:** click **Done** in the warning (not *Move to Trash*). Open **System Settings → Privacy & Security**, scroll down to **Security** and click **Open Anyway** next to the BetterTabMac message, then confirm with **Open Anyway** and your password. The button only shows for about an hour after the blocked start.
   - **macOS 14:** right-click the app, choose **Open**, then confirm with **Open**.
4. The settings window opens. Click **Allow …** and switch BetterTabMac on under **Accessibility**.

Launch at login is enabled on first start. BetterTabMac then appears under **System Settings → General → Login Items**.

> Every build gets a new ad-hoc signature. After an update, remove the old BetterTabMac entry from the Accessibility list with “–” and allow it again.

### Build it yourself

You need the Command Line Tools (`xcode-select --install`), Xcode is not needed.

```bash
git clone https://github.com/manuelkuhlin/bettertabmac.git
cd bettertabmac
./build.sh   # creates build/BetterTabMac.app and build/BetterTabMac.dmg
```

Then continue with step 2 above, using `build/BetterTabMac.dmg`.

## Usage

| Keys | Action |
|---|---|
| hold ⌥ + Tab | open the list / next entry |
| ⇧Tab, ↑ / ←  | previous entry |
| ↓ / →        | next entry |
| release ⌥, ↩ | switch to the selected window or tab |
| Esc          | cancel |

A quick ⌥Tab jumps straight to the last used window or tab. Minimized windows are listed at the end.

## Settings (click the menu bar icon)

- **Launch at login:** a regular macOS login item.
- **Keyboard Shortcut:** click the field and press the new combination. It has to include ⌘, ⌥ or ⌃. ↺ resets to ⌥ Tab. With **⌘ Tab**, the macOS app switcher is disabled while BetterTabMac is running.
- **Browser Tabs:** how many recently used tabs appear in the list, from 0 (off) to 20, default 5. Supported browsers: Safari, Edge, Chrome, Brave, Vivaldi, Opera, Arc and Firefox.
  - Only tabs you used while BetterTabMac was running are counted.
  - The visible tab of a window is not listed twice, because it is the window entry itself.
- **Accessibility:** shows whether the permission has been granted.
- **Quit BetterTabMac** and **Uninstall …**

If BetterTabMac is already running, double-clicking it in the Applications folder opens the settings too.

## Uninstall

- **Simple:** quit BetterTabMac and drag it from the Applications folder to the Trash.
- **Thorough:** Settings → **Uninstall …** also removes the login item, the settings and the Accessibility permission, then moves the app to the Trash.

## Keyboard & privacy

BetterTabMac has **no keyboard hook** and does not read your keystrokes. It only registers the configured shortcut with the system, like any global hotkey. While the list is open, it additionally registers Esc, Return and the arrow keys. All other keys never reach BetterTabMac.

The Accessibility permission is needed to list windows and bring them to the front. In browsers, BetterTabMac only reads the tab bar (titles and which tab is active), never page content. Nothing about your windows or tabs is saved to disk or sent anywhere.

## Development

```bash
./build.sh               # build app and DMG
./scripts/make-icon.sh   # only needed to change the app icon
./scripts/make-demo.sh   # renders the images in docs/, only needed when the list looks different
/Applications/BetterTabMac.app/Contents/MacOS/BetterTabMac --check   # self-test
```

| File | Purpose |
|---|---|
| `Sources/main.swift` | startup, switcher logic and panel |
| `Sources/SwitcherView.swift` | the list in the panel (also drawn by `scripts/make-demo.swift`) |
| `Sources/HotKeys.swift` | registers the shortcut with the system (Carbon hot keys) |
| `Sources/Windows.swift` | window list across all Spaces, most-recently-used order |
| `Sources/Tabs.swift` | recently used browser tabs (via the Accessibility API) |
| `Sources/Private.swift` | private macOS functions (loaded at runtime) and window focusing |
| `Sources/Settings.swift` | shortcut, launch at login, system ⌘Tab, uninstall |
| `Sources/SettingsUI.swift` | menu bar icon and settings window |
| `Resources/AppIcon.icns` | app icon, generated by `scripts/make-icon.sh` |
| `Resources/*.lproj` | German texts; the English ones are the keys in the source code |
| `docs/` | images for this README, rendered by `scripts/make-demo.sh` |

BetterTabMac relies on some private macOS functions, which a future macOS update could change or remove.

**New version:** raise `CFBundleShortVersionString` and `CFBundleVersion` in `Info.plist`, run `./build.sh`, then create a GitHub release with a tag such as `v2.1` and attach `build/BetterTabMac.dmg`. The download link always points to the newest release.

## Limitations

- Windows on other desktops appear only after the background scan after launch has finished. In Chromium browsers (Edge, Chrome), windows on other desktops show up only after they have been used once.
- No thumbnails and no search.

## Contributing

If you want to change something, go fork yourself, but please make sure to come back. 🍴

Translations are welcome: copy `Resources/de.lproj` to a folder for your language, translate the right-hand side of each line, and add the language to `CFBundleLocalizations` in `Info.plist`.

## Support

BetterTabMac is free. If it saves you some time, you can [buy me a coffee via PayPal](https://paypal.me/mkuhlin) ☕

## Acknowledgements

The technique for making a specific window the key window (see `Sources/Private.swift`) comes from [Hammerspoon issue #370](https://github.com/Hammerspoon/hammerspoon/issues/370) and is also used by [AltTab](https://github.com/lwouis/alt-tab-macos) and [yabai](https://github.com/koekeishiya/yabai).

## License

[MIT](LICENSE) © 2026 Manuel Kuhlin
