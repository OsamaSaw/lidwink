# Working on Lidwink

Plain Swift, compiled with `swiftc`. There is no Xcode project and nothing to install except Xcode 26 or its Command Line Tools.

```sh
./scripts/build.sh          # universal app and disk image: build/Lidwink.app, Lidwink.dmg
NO_DMG=1 ./scripts/build.sh # only the app
./scripts/test.sh           # every test suite (Nearby's needs python3 and openssl)
```

If you cloned without `--recurse-submodules`, the build fetches the one submodule itself.

## Before you send a change

- Run `./scripts/test.sh`. `GlassTests` skips itself unless your terminal may record the screen.
- Try it on the real notch: pointing, clicking, a full-screen app, and a swipe between desktops.
- Anything that leaves the Mac must be off until someone turns it on.
- Keep it still when closed: no timers and no drawing while there's nothing to show.

## Adding a theme

1. Add a case to `IslandTheme` in `src/Themes.swift`: its size, its small state, and which tabs it draws itself.
2. Write its views in `src/ThemeYours.swift`. What to show comes from `Facts.brief(tab)`, so a theme only decides how it looks.
3. Tabs it doesn't draw get the classic page on your background, and `ThemeRow` puts every tab beside the notch. Nothing goes missing.
4. `tests/ThemeTests.swift` checks that everything fits, is reachable and hides copies in Privacy.

## The README's pictures

`./scripts/pictures.sh` records them from the app's own views with made-up data (needs `brew install webp`).
Name one to redo just that: `./scripts/pictures.sh dial`. `swift scripts/icon.swift assets/AppIcon.png` draws the icon.

## Signing

`build.sh` uses `LIDWINK_SIGN_IDENTITY` when set, then a certificate named "Lidwink Self-Signed" if your keychain has one, and otherwise signs ad hoc.
Set `LIDWINK_NOTARY_PROFILE` as well (a profile saved with `xcrun notarytool store-credentials`) to notarise the app and the disk image.

## Source map

| File | What's in it |
|---|---|
| `src/Design.swift` | Motion springs, colours, the island shape, buttons, slider, waveform |
| `src/Models.swift` | Island, media, system and calendar models; island sizing |
| `src/Island.swift` | The island window, positioning, hover, gestures, full-screen handling |
| `src/IslandViews.swift` | Compact, peek and expanded views, header and tabs |
| `src/Cards.swift` | Now Playing, Today, Focus and Shelf cards |
| `src/Devices.swift` | AirPods and Bluetooth devices, battery rings, Devices card |
| `src/Clipboard.swift`, `ClipboardBoard.swift` | Clipboard history, its window and keyboard handling |
| `src/Notes.swift`, `NoteWindow.swift` | Floating notes, saving to Apple Notes, the note window |
| `src/Spaces.swift`, `SpaceMap.swift`, `SpacePictures.swift`, `WindowDrag.swift` | The Desktops tab: reading and changing desktops, its card, pictures, carrying windows |
| `src/Privacy.swift` | Automatic privacy mode |
| `src/IPhoneActivities.swift` | iPhone Live Activities bridge |
| `src/AudioOutputs.swift` | Output device list and switching |
| `src/Engines.swift` | Now-playing stream, volume/brightness/battery, calendar |
| `src/LockCards.swift` | Lock-screen widget |
| `src/Live.swift` | Alerts, alarms, live activities and notification mirroring |
| `src/Activities.swift` | Focus, note and shelf model; App Intents |
| `src/Tabs.swift`, `ClipsCard.swift` | Tab order and which tab opens; the Clipboard tab |
| `src/LinkWire.swift` | Nearby: KDE Connect packets, this Mac's certificate, the encrypted channel |
| `src/LinkEngine.swift` | Nearby: discovery (broadcast and Bonjour), connections, file transfer |
| `src/Link.swift`, `LinkViews.swift` | Nearby: pairing, clipboard sync, what arrives; its tab and settings |
| `src/LinkGlow.swift` | Nearby: the light round the island when something arrives |
| `src/DropWire.swift` | Drop: MS-CDP framing, Bond/ValueSet, session crypto, device certificate |
| `src/DropNearShare.swift` | Drop: network discovery, TCP link, CDP session, Nearby sharing sender |
| `src/DropQuickShareWire.swift` | Drop: Quick Share messages, UKEY2 key exchange, encryption, adverts, QR invites |
| `src/DropQuickShare.swift` | Drop: finds Android phones (Bonjour) and sends to them |
| `src/DropBluetooth.swift` | Drop: Bluetooth LE beacons, RFCOMM link, OBEX Object Push |
| `src/DropServer.swift` | Drop: expiring download links (local HTTP server, QR) |
| `src/DropEngine.swift` | Drop: devices, transport choice, transfers, history |
| `src/DropViews.swift` | Drop: island card, drag targets, compact progress, settings |
| `src/Settings.swift` | Settings window |
| `src/App.swift` | App lifecycle, menu-bar item, shortcuts, URL actions |
| `src/Updater.swift` | Built-in updater: GitHub Releases, Ed25519-verified, swaps the app on restart |
| `src/Eyes.swift` | Opening on purpose (click or rest), and the eyes that follow the pointer |
| `src/Themes.swift`, `ThemeRow.swift` | Themes: what they share, and the row of tabs beside the notch |
| `src/ThemeDaylight.swift`, `ThemeDial.swift`, … | One file per theme |

## Looking inside a running build

Build with `DEBUG=1`, then:

```sh
defaults write dev.lidwink.mac debugURLs -bool YES
open "lidwink://debug/demo"
open "lidwink://debug/snapshot?mode=expanded&tab=media&path=/tmp/island.png"
```
