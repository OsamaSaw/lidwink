// Themes: they fit, they reach everything, they keep Privacy's promises, and Classic is left alone.
// Kept to models and pure functions; nothing here opens a window or touches the real settings.

import AppKit
import SwiftUI

@MainActor func run() {
    var failed = 0, passed = 0
    func check(_ ok: @autoclosure () -> Bool, _ what: String) { if ok() { passed += 1 } else { failed += 1; print("FAIL \(what)") } }
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("theme-tests-\(getpid())")
    try? FileManager.default.createDirectory(at: tmp.appendingPathComponent("clips"), withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmp); print(failed == 0 ? "ok — \(passed) theme checks" : "\(failed) failed, \(passed) passed"); exit(failed == 0 ? 0 : 1) }
    P.supportRoot = tmp; ClipboardModel.testFolder = tmp.appendingPathComponent("clips")
    let saved = P.defaults.string(forKey: "islandTheme")
    defer { if let saved { P.set(saved, "islandTheme") } else { P.defaults.removeObject(forKey: "islandTheme") } }

    let m = IslandModel.shared, state = ThemeState.shared, clips = ClipboardModel.shared
    m.geometry = IslandGeometry(hasNotch: true, notchWidth: 200, barHeight: 38); m.refreshTabs()
    clips.items = (0..<30).map { ClipItem(kind: .text, text: "copy number \($0)") }

    // Every theme fits the island's window, on any menu bar, on every tab, with its own page and the full one.
    for bar in [24.0, 32, 38, 44] {
        m.geometry = IslandGeometry(hasNotch: bar > 24, notchWidth: bar > 24 ? 200 : 0, barHeight: bar)
        for t in IslandTheme.allCases {
            m.setTheme(t); LineModel.shared.refresh()
            for tab in m.tabs {
                m.mode = .expanded; m.select(tab)
                check(m.targetSize.width <= 760 && m.targetSize.height <= 380, "\(t) \(tab) fits at \(bar): \(m.targetSize)")
                m.showAll(tab); check(m.tab == tab && !m.native, "\(t) can show the full \(tab) page")
                check(m.targetSize.width <= 760 && m.targetSize.height <= 380, "\(t) full \(tab) fits")
                m.select(tab); check(m.native == t.draws(tab), "\(t) goes back to its own \(tab)")
            }
            m.mode = .compact; EyesModel.shared.pose(look: .zero)
            check(m.targetSize.width <= 760 && m.targetSize.height <= 380 && (t == .classic || m.glancing), "\(t) small state fits")
            if t != .classic { check(m.targetSize.height > m.restingHeight, "\(t) small state says something") }
            EyesModel.shared.hide(); check(!m.glancing, "\(t) tucks in")
        }
    }

    // The choice is remembered, and an unknown one is Classic.
    m.setTheme(.dial); check(P.theme == .dial, "remembers the theme")
    P.set("nonsense", "islandTheme"); check(P.theme == .classic, "an unknown theme is Classic")
    m.setTheme(.classic); check(P.theme == .classic && !m.native, "back to Classic")

    // Privacy and the clipboard lock.
    let a = Activities.shared
    clips.items = [ClipItem(kind: .text, text: "hunter2 secret")]
    for t in IslandTheme.allCases where t != .classic {
        m.setTheme(t); a.privacy = true; m.mode = .expanded; m.tab = .clips
        check(!m.native, "\(t) steps aside in Privacy")
        check(!m.glancing, "\(t) has no small state in Privacy")
        a.privacy = false
    }
    a.privacy = true
    check(state.clipsLocked, "copies are locked in Privacy")
    check(!LineModel.find("").contains { $0.text.contains("hunter2") } && !LineModel.find("hunter").contains { $0.text.contains("hunter2") }, "Line can't find a hidden copy")
    check(!Day.moments(Date()).contains { if case .clip = $0.what { return true }; return false }, "Daylight has no hidden copies")
    check(!Facts.brief(.clips, now: Date()).title.contains("hunter2"), "the one-line fact hides them too")
    a.privacy = false
    check(LineModel.find("hunter").first?.text.contains("hunter2") == true, "and finds it when it isn't hidden")

    // Line
    check(LineModel.minutes(in: "focus 40") == 40 && LineModel.minutes(in: "focus") == nil && LineModel.minutes(in: "focus 900") == nil, "minutes in a sentence")
    check(LineModel.find("focus 40").first?.text == "Focus for 40 minutes", "says how long")
    check(LineModel.find("zzqq").isEmpty, "finds nothing when there's nothing")
    check(LineModel.find("").count <= LineModel.most, "never more rows than fit")
    LineModel.shared.query = ""; LineModel.shared.refresh(); LineModel.shared.at = 0; LineModel.shared.move(-1)
    check(LineModel.shared.at == LineModel.shared.rows.count - 1, "up from the first is the last")

    // Every theme gets you to every tab from every page, and back.
    for (width, notch) in [(200.0, true), (180, false)] {
        m.geometry = IslandGeometry(hasNotch: notch, notchWidth: notch ? width : 0, barHeight: notch ? 38 : 24)
        for t in IslandTheme.allCases where t != .classic {
            m.setTheme(t); m.mode = .expanded
            for from in m.tabs + [.devices, .help] {
                for full in [false, true] {
                    func start() { if full { m.showAll(from) } else { m.select(from) } }
                    start()
                    let row = ThemeRow.items
                    // Lens's own page is a row of every tab already.
                    if !(t == .lens && m.native) {
                        check(m.tabs.allSatisfy { row.contains(.tab($0)) }, "\(t) lists every tab on \(from)")
                        check(t.home == nil || row.contains(.home), "\(t) has a way home on \(from)")
                    }
                    check(row.last == .more, "\(t) has the menu on \(from)")
                    let side = (m.targetSize.width - m.flare * 2 - m.geometry.baseWidth) / 2 - 10, s = ThemeRow.split(row, side: side)
                    check(s.left + s.right == row && s.cell >= 22 && s.cell * CGFloat(max(s.left.count, s.right.count)) <= side + 0.01, "\(t) row fits on \(from): \(s.cell)")
                    for to in m.tabs {
                        start(); m.pick(to)
                        check(m.tab == to && (t.overview ? !m.native : m.native == t.draws(to)), "\(t): \(from) to \(to)")
                        if t == .ribbon, t.draws(to) { check(state.grown == to, "ribbon grows \(to)") }
                    }
                    if t.overview { start(); m.goHome(); check(m.native, "\(t): home from \(from)") }
                }
            }
        }
    }
    m.geometry = IslandGeometry(hasNotch: true, notchWidth: 200, barHeight: 38)

    // With nothing to show, nothing is drawn over the notch.
    for t in IslandTheme.allCases {
        m.setTheme(t); m.mode = .compact; m.hovering = false; EyesModel.shared.hide()
        let files = Activities.shared.files; Activities.shared.files = []
        check(m.compactKind == .idle && m.bare, "\(t) draws nothing at rest")
        m.hovering = true; check(!m.bare, "\(t) is there under the pointer"); m.hovering = false
        m.mode = .expanded; check(!m.bare, "\(t) is there when open"); m.mode = .compact
        MediaModel.shared.active = true; MediaModel.shared.playing = true; check(!m.bare, "\(t) shows the song"); MediaModel.shared.active = false; MediaModel.shared.playing = false
        Activities.shared.files = files
    }
    m.geometry = IslandGeometry(hasNotch: false, notchWidth: 0, barHeight: 24); check(!m.bare, "a Mac without a notch keeps its island")
    m.geometry = IslandGeometry(hasNotch: true, notchWidth: 200, barHeight: 38); m.setTheme(.classic)

    // The menu bar's Theme menu
    _ = NSApplication.shared // clicks on menu items go through it
    let before = IslandModel.shared.theme, app = AppDelegate(), menu = app.themeMenu()
    let picks = menu.items.filter { $0.representedObject != nil }
    check(picks.map(\.title) == IslandTheme.allCases.map(\.title), "every theme is in the menu")
    for (i, t) in IslandTheme.allCases.enumerated() {
        menu.performActionForItem(at: menu.index(of: picks[i])); menu.update(); app.menuNeedsUpdate(menu)
        check(IslandModel.shared.theme == t, "the menu picks \(t.title)")
        check(menu.items.filter { $0.state == .on }.map(\.title) == [t.title], "only \(t.title) is ticked")
    }
    IslandModel.shared.setTheme(before)

    // Dial
    for n in 1...7 { for i in 0..<n { check(DialStage.nearest(DialStage.spot(i, of: n), of: n) == i, "dial spot \(i) of \(n)") } }

    // Daylight
    for now in [0.2, 6.0, 12.5, 23.9] {
        let arc = DayArc.around(now, [], cy: 200)
        check(arc.from <= now && now <= arc.to && arc.to <= 24, "now is on the arc at \(now)")
        for h in stride(from: arc.from + 0.1, to: arc.to, by: 0.7) { check(abs(arc.hour(x: arc.point(h).x) - h) < 0.01, "the arc goes both ways at \(h)") }
    }
    func at(_ h: Double, _ s: String) -> Moment { Moment(id: s, hour: h, end: h, what: .clip(ClipItem(kind: .text, text: s))) }
    let day = [at(9, "a"), at(11, "b"), at(15, "c")]
    check(Day.near(day, at: 9.2, now: 12)?.id == "a" && Day.near(day, at: 10.8, now: 12)?.id == "b", "the nearest one")
    check(Day.near(day, at: 14.8, now: 12)?.id == "c" && Day.near(day, at: 11.9, now: 11.95)?.id == "b", "stays on its side of now")
    check(Day.near(day, at: 7, now: 12) == nil, "nothing far away")
    for h in stride(from: 0.0, through: 24, by: 0.25) { let c = SkyColors.at(h); check([c.high.0, c.low.1, c.sun.2].allSatisfy { (0...1).contains($0) }, "sky at \(h)") }
}
MainActor.assumeIsolated { run() }
