# Changelog

## 0.1.0

The first Lidwink.

**New**
- The island opens on a click, or when the pointer holds still on it for as long as you choose. Passing by never opens it.
- **Nearby**: share the clipboard, text, links and files both ways with an Android phone, a Linux or Windows computer
  (through the KDE Connect app) or another Mac running this. Off until you turn it on.
- **Themes**: seven new looks in Settings › Island, each with its own small state when you point at the notch.
  Daylight, Dial, Lens, Cards, Face, Ribbon and Line. Classic comes in three styles.
  The menu bar icon has them too, under Theme.
  Every theme has the same row beside the notch: all your tabs, and the way back.
- The island no longer slides across the screen when you move between desktops and full-screen apps. What sits beside
  the notch steps out until you've arrived, and with nothing to show nothing is drawn at all.
- **Clipboard tab** in the island, with your latest copies one click away.
- **Your tabs, your order**: drag them around in Settings › Island, hide the ones you don't use, and choose whether the
  island opens on the tab you used last, always the first one, or whatever matters now.
- When a nearby device sends something, light runs round the edge of the island instead of it popping out. Settings › Nearby has both.
- On Macs with a notch, the island can be reached while an app is full screen: point at the notch.
- `lidwink://` links for Shortcuts and scripts.
- Eyes peek out under the notch, follow the pointer, blink, bob to music and get dizzy when you shake the pointer.

**Security and privacy**
- No usage counting. The updater is off for now, so new versions are installed by hand.
- Developer URLs, which could send and write files, exist only in debug builds.
- `lidwink://drop` asks before adding files. Drop is off until you turn it on.
- Copied links load a preview only when you click, unless you choose otherwise.
- Clipboard history is readable only by your account.
- Undo passes file names to AppleScript safely; malformed lengths from a receiver can't crash the app.

**Build**
- Signed builds may ask for your calendar; before, macOS refused without asking.
- No CMake needed, and App Intents work with Xcode 26.5.
