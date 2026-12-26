// Themes: whole looks for the island, each with its own small state (the pointer is on the notch)
// and its own open island. Classic is the one with a tab bar.
//
//  • A theme draws the tabs it has a design for. Everything else (Desktops, Drop, Undo, Devices, pairing,
//    dragging files, Privacy) keeps the classic page on the theme's own background, so nothing is ever missing.
//  • `ThemeRow` puts every tab beside the notch, in the same place in every theme and on every page.
//  • What a theme shows comes from `Brief`: one fact and one action per tab. A theme only decides how it looks.
//  • Nothing runs while the island is closed. The pointer is read by IslandController, never by a theme.

import AppKit
import SwiftUI

enum IslandTheme: String, CaseIterable, Identifiable {
    case classic, daylight, dial, lens, cards, face, ribbon, line
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var detail: String {
        switch self {
        case .classic: return "Black, with a row of tabs."
        case .daylight: return "Your day under the sky. Drag the sun."
        case .dial: return "A metal knob. Turn it to switch."
        case .lens: return "Glass that magnifies what you point at."
        case .cards: return "A wallet of cards tucked in the notch."
        case .face: return "It looks at you, and talks."
        case .ribbon: return "Everything at once, in colour."
        case .line: return "One line. Type what you want."
        }
    }

    /// The tabs this theme has its own design for.
    func draws(_ tab: IslandTab) -> Bool {
        switch self {
        case .classic: return false
        case .daylight: return [.media, .clips, .today].contains(tab)
        case .dial, .line: return [.media, .clips, .link, .today, .focus].contains(tab)
        case .lens, .face: return [.media, .clips, .link, .today, .focus, .shelf].contains(tab)
        case .cards, .ribbon: return [.media, .clips, .link, .today].contains(tab)
        }
    }

    /// One page about everything, rather than a page per tab.
    var overview: Bool { [.daylight, .line, .lens].contains(self) }
    /// The button that brings that page back.
    var home: (symbol: String, title: String)? {
        switch self {
        case .daylight: return ("sun.max.fill", "Your day")
        case .line: return ("magnifyingglass", "Find or do")
        case .lens: return ("circle.grid.2x1.fill", "Lens")
        default: return nil
        }
    }

    /// The open island, for a menu bar this high.
    @MainActor func size(bar: CGFloat) -> CGSize {
        switch self {
        case .classic: return .zero
        case .daylight: return CGSize(width: 640, height: bar + 252)
        case .dial: return CGSize(width: 600, height: bar + 222)
        case .lens: return CGSize(width: 600, height: bar + 218)
        case .cards: return CGSize(width: 640, height: bar + 218)
        case .face: return CGSize(width: 580, height: bar + 60 + FaceStage.mouth(IslandModel.shared.tab))
        case .ribbon: return CGSize(width: 720, height: bar + 166)
        case .line: return CGSize(width: 620, height: bar + LineStage.height)
        }
    }

    /// The small state: how wide it is, and how far it reaches below the menu bar.
    @MainActor var glance: CGSize {
        let playing = MediaModel.shared.active && MediaModel.shared.playing
        switch self {
        case .classic: return .zero
        case .daylight: return CGSize(width: 270, height: 54)
        case .dial: return CGSize(width: 310, height: 54)
        case .lens: return CGSize(width: 280, height: 54)
        case .cards: return CGSize(width: 0, height: CGFloat(CardStrips.shown.count) * CardStrips.step + 6)
        case .face: return CGSize(width: playing ? 280 : 250, height: 78)
        case .ribbon: return CGSize(width: playing ? 440 : 340, height: 44)
        case .line: return CGSize(width: 340, height: 46)
        }
    }

    /// Where the eyes are in the small state: from the middle of the notch, and down from the menu bar.
    @MainActor var glanceEyes: CGPoint {
        switch self {
        case .face: return CGPoint(x: 0, y: 19)
        case .ribbon, .line: return CGPoint(x: -glance.width / 2 + 34, y: 22)
        default: return CGPoint(x: 0, y: 24)
        }
    }

    var radius: CGFloat {
        switch self {
        case .classic: return 32
        case .daylight, .cards: return 34
        case .dial, .ribbon: return 30
        case .lens: return 36
        case .face: return 44
        case .line: return 24
        }
    }
    var glanceRadius: CGFloat {
        switch self {
        case .face: return 26
        case .ribbon: return 17
        case .line: return 20
        case .lens: return 24
        case .cards: return 12
        default: return 22
        }
    }
    /// Classic pages inside the theme speak in its voice.
    var design: Font.Design { self == .face ? .rounded : .default }
}

extension P {
    static var theme: IslandTheme { IslandTheme(rawValue: defaults.string(forKey: "islandTheme") ?? "") ?? .classic }
}

extension IslandTab {
    /// One word, for themes that write tabs out.
    var short: String { self == .media ? "Music" : title }
}

// MARK: - What a theme remembers while it's open

@MainActor @Observable
final class ThemeState {
    static let shared = ThemeState()
    /// From the top middle of the island, y down. nil when the pointer is away.
    var pointer: CGPoint?
    /// Ribbon: the panel that's grown.
    var grown: IslandTab?
    /// Lens: the icon under the lens, which may be a tab this theme has no page for.
    var over: IslandTab?
    /// Daylight: the hour the sun was dragged to. nil means now.
    var hour: Double?
    /// The copy that was just copied.
    var copied: UUID?
    /// Touch ID said yes, so the views look again.
    var unlocks = 0

    func closed() {
        pointer = nil; grown = nil; over = nil; hour = nil; copied = nil
        LineModel.shared.clear()
    }

    func moved(_ p: CGPoint?) {
        guard let p else { if pointer != nil { pointer = nil }; return }
        if let old = pointer, abs(old.x - p.x) < 0.5, abs(old.y - p.y) < 0.5 { return }
        pointer = p
    }

    /// Where eyes at `spot` look: at the pointer, or at `rest` when it's away.
    func look(from spot: CGPoint, rest: CGPoint) -> CGPoint {
        guard let p = pointer, !Motion.reduceMotion else { return rest }
        let dx = p.x - spot.x, dy = p.y - spot.y, reach = hypot(dx, dy) + 50
        return CGPoint(x: dx / reach, y: dy / reach)
    }

    /// Privacy hides copies at the source too, not only by swapping the page.
    var clipsLocked: Bool { _ = unlocks; return Activities.shared.privacy || Unlock.Place.clips.on && !Unlock.fresh(Unlock.shared.lastYes) }
    func unlock() { Unlock.shared.open(.clips) { withAnimation(Motion.pick(Motion.morph)) { ThemeState.shared.unlocks += 1 } } }

    @discardableResult func copy(_ item: ClipItem) -> Bool {
        guard ClipboardModel.shared.copy(item) else { return false }
        haptic()
        withAnimation(Motion.pick(Motion.snappy)) { copied = item.id }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { withAnimation(Motion.pick(Motion.snappy)) { if ThemeState.shared.copied == item.id { ThemeState.shared.copied = nil } } }
        return true
    }
}

// MARK: - Songs heard today, for Daylight

/// Kept in memory only, and not while Privacy is on.
@MainActor @Observable
final class SongLog {
    static let shared = SongLog()
    struct Song: Identifiable { let id = UUID(); let title: String, artist: String, date: Date, key: String }
    private(set) var songs: [Song] = []
    func heard(_ title: String, _ artist: String, key: String, at date: Date = Date()) {
        guard !title.isEmpty, !Activities.shared.privacy, songs.last?.key != key else { return }
        songs.removeAll { !Calendar.current.isDate($0.date, inSameDayAs: date) }
        songs.append(Song(title: title, artist: artist, date: date, key: key))
        if songs.count > 80 { songs.removeFirst() }
    }
}

// MARK: - One fact and one action per tab

struct Brief {
    var figure: String? = nil
    var unit = ""
    var title: String
    var detail: String
    var symbol: String
    var action: String? = nil
    /// What the button says once it's done.
    var done = "Done"
    /// 0…1: how full, how close, how far along.
    var level: Double = 1
    var run: @MainActor () -> Void = {}
}

@MainActor
enum Facts {
    static func clock(_ s: Double) -> String {
        let n = Int(max(0, s.isFinite ? s : 0))
        return n >= 3600 ? String(format: "%d:%02d:%02d", n / 3600, n / 60 % 60, n % 60) : String(format: "%d:%02d", n / 60, n % 60)
    }
    static func time(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }

    nonisolated static func away(_ date: Date, _ now: Date) -> (figure: String, unit: String) {
        let m = Int((date.timeIntervalSince(now) / 60).rounded(.up))
        if m <= 0 { return ("Now", "") }
        if m < 60 { return ("\(m)", "min") }
        if m < 1440 { let h = Int((Double(m) / 60).rounded()); return ("\(h)", h == 1 ? "hour" : "hours") }
        let d = Int((Double(m) / 1440).rounded()); return ("\(d)", d == 1 ? "day" : "days")
    }
    nonisolated static func until(_ date: Date, _ now: Date) -> String {
        let m = Int((date.timeIntervalSince(now) / 60).rounded(.up))
        if m <= 0 { return "now" }
        return "in " + span(m)
    }
    nonisolated static func span(_ m: Int) -> String {
        if m < 60 { return "\(m) min" }
        if m < 1440 { return m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min" }
        let d = Int((Double(m) / 1440).rounded()); return d == 1 ? "1 day" : "\(d) days"
    }
    nonisolated static func ago(_ date: Date, _ now: Date = Date()) -> String {
        let m = Int(now.timeIntervalSince(date) / 60)
        return m < 1 ? "just now" : span(m) + " ago"
    }

    private static var names: [String: String] = [:]
    static func appName(_ id: String?) -> String? {
        guard let id else { return nil }
        if let n = names[id] { return n.isEmpty ? nil : n }
        let n = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? ""
        names[id] = n
        return n.isEmpty ? nil : n
    }

    /// Pinned ones first: they're the ones you keep coming back for.
    static func clips(_ n: Int = 40) -> [ClipItem] {
        let all = ClipboardModel.shared.items
        return Array((all.filter(\.pinned) + all.filter { !$0.pinned }).prefix(n))
    }
    static func line(_ c: ClipItem) -> String { LinkModel.oneLine(c.text) }

    static func brief(_ tab: IslandTab, now: Date = Date()) -> Brief {
        switch tab {
        case .media: return media()
        case .clips: return clipboard(now)
        case .today: return today(now)
        case .link: return nearby()
        case .focus: return focus()
        case .shelf: return shelf()
        case .spaces: return page(tab, "Move between your desktops")
        case .drop: return page(tab, "Send files to a PC or phone")
        case .recent: return page(tab, "Bring back what you closed or moved")
        default: return page(tab, "")
        }
    }

    private static func page(_ tab: IslandTab, _ detail: String) -> Brief {
        Brief(title: tab.title, detail: detail, symbol: tab.symbol, action: "Open", done: "Open") { IslandModel.shared.showAll(tab) }
    }

    private static func media() -> Brief {
        let m = MediaModel.shared
        guard m.active else {
            return Brief(title: m.error ?? "Nothing playing", detail: "Play something in Music, Spotify or your browser", symbol: "music.note",
                         action: m.error == nil ? nil : "Reconnect", done: "Trying", level: 0) { MediaEngine.shared.retry() }
        }
        return Brief(title: m.displayTitle, detail: m.displayArtist, symbol: "music.note", action: m.playing ? "Pause" : "Play", done: m.playing ? "Pause" : "Play",
                     level: m.duration > 0 ? m.elapsed() / m.duration : 1) { MediaEngine.shared.toggle(); haptic() }
    }

    private static func clipboard(_ now: Date) -> Brief {
        let n = ClipboardModel.shared.items.count
        if Activities.shared.privacy { return Brief(title: "Copies are hidden", detail: "Privacy is on", symbol: "eye.slash", level: 0) }
        if ThemeState.shared.clipsLocked {
            return Brief(title: "Clipboard is locked", detail: "Touch ID opens it", symbol: "touchid", action: "Unlock", done: "Unlock") { ThemeState.shared.unlock() }
        }
        guard let c = ClipboardModel.shared.items.max(by: { $0.date < $1.date }) else {
            return Brief(title: "Nothing copied yet", detail: "Text, links, pictures and files you copy wait here", symbol: "doc.on.clipboard", level: 0)
        }
        let from = appName(c.appBundleID).map { "Copied from \($0), " } ?? "Copied "
        return Brief(figure: "\(n)", unit: n == 1 ? "copy" : "copies", title: line(c), detail: from + ago(c.date, now), symbol: c.symbol, action: "Copy", done: "Copied",
                     level: min(1, Double(n) / 50)) { ThemeState.shared.copy(c) }
    }

    private static func today(_ now: Date) -> Brief {
        let live = LiveCenter.shared, cal = CalendarModel.shared
        if live.alarmRinging { return Brief(title: "Time’s up", detail: "Your alarm is ringing", symbol: "alarm.fill", action: "Stop", done: "Stopped") { live.stopAlarm() } }
        if let a = live.activities.first {
            return Brief(figure: a.shortValue.isEmpty ? nil : a.shortValue, title: a.title, detail: a.detail.isEmpty ? a.app : a.detail, symbol: a.symbol, level: a.progress ?? 1)
        }
        let day = now.formatted(.dateTime.day()), month = now.formatted(.dateTime.month(.wide)), weekday = now.formatted(.dateTime.weekday(.wide))
        guard let title = cal.title, let start = cal.start else {
            if cal.connected { return Brief(figure: day, unit: month, title: "Nothing planned", detail: weekday, symbol: "calendar", level: 0) }
            return Brief(figure: day, unit: month, title: "See your next meeting here", detail: cal.denied ? "Calendar access is off" : "Connect your calendar", symbol: "calendar",
                         action: cal.denied ? "Settings" : "Connect", done: "Asking", level: 0) { connectCalendar() }
        }
        let on = start <= now, end = cal.end ?? start
        let left = away(on ? end : start, now)
        var when = time(start) + (cal.end.map { " to " + time($0) } ?? "")
        if !Calendar.current.isDate(start, inSameDayAs: now) { when = start.formatted(.dateTime.weekday(.wide)) + ", " + when }
        if let l = room(cal.location) { when += ", " + l }
        return Brief(figure: left.figure, unit: on && !left.unit.isEmpty ? left.unit + " left" : left.unit, title: title, detail: when, symbol: "calendar",
                     action: cal.joinURL == nil ? "Open" : "Join", done: cal.joinURL == nil ? "Opening" : "Joining",
                     level: on ? 1 : max(0, 1 - start.timeIntervalSince(now) / 3600)) { join(cal.joinURL, at: start) }
    }
    /// A place worth reading: not a link, and only its first line.
    nonisolated static func room(_ s: String?) -> String? {
        guard let first = s?.split(whereSeparator: \.isNewline).first.map(String.init)?.trimmingCharacters(in: .whitespaces), !first.isEmpty, !first.contains("://") else { return nil }
        return first.count > 28 ? String(first.prefix(27)) + "…" : first
    }
    static func join(_ url: URL?, at start: Date) {
        if let u = url ?? URL(string: "ical://date/\(Int(start.timeIntervalSinceReferenceDate))") { NSWorkspace.shared.open(u) }
    }
    static func connectCalendar() {
        if CalendarModel.shared.denied, let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") { NSWorkspace.shared.open(u) }
        else { CalendarEngine.shared.connect() }
    }

    private static func nearby() -> Brief {
        let m = LinkModel.shared, s = "laptopcomputer.and.iphone"
        guard m.on else { return Brief(title: "Share with your phone", detail: m.problem ?? "Copy here, paste there", symbol: s, action: "Turn on", done: "On", level: 0) { withAnimation(Motion.pick(Motion.morph)) { m.set(true) } } }
        if let t = m.transfers.first {
            return Brief(figure: "\(Int(t.fraction * 100))", unit: "%", title: t.title, detail: t.incoming ? "Receiving" : "Sending", symbol: s, action: "Stop", done: "Stopped", level: t.fraction) { m.cancel(t) }
        }
        if let p = m.ready.first {
            return Brief(figure: p.battery.map(String.init), unit: "%", title: p.name, detail: p.charging ? "Connected, charging" : "Connected", symbol: p.symbol, action: "Send clipboard", done: "Sent",
                         level: p.battery.map { Double($0) / 100 } ?? 1) { m.sendClipboard(to: p.id); haptic() }
        }
        if let p = m.peers.first(where: { $0.pairing == .paired }) {
            return Brief(title: "\(p.name) isn’t around", detail: "It connects by itself on the same Wi-Fi", symbol: p.symbol, action: "Look again", done: "Looking", level: 0) { m.look() }
        }
        return Brief(title: "No phone yet", detail: "Pair one to share text and files", symbol: s, action: "Pair", done: "Pair", level: 0) { IslandModel.shared.showAll(.link) }
    }
    static func sendFiles(to p: LinkModel.Peer) {
        let o = NSOpenPanel()
        o.allowsMultipleSelection = true; o.canChooseDirectories = true; o.prompt = "Send"; o.message = "Choose what to send to \(p.name)"
        IslandController.shared?.collapse()
        NSApp.activate(ignoringOtherApps: true)
        o.begin { r in MainActor.assumeIsolated { if r == .OK { LinkModel.shared.send(o.urls, to: p.id) } } }
    }

    private static func focus() -> Brief {
        let a = Activities.shared
        if a.completed { return Brief(title: "Session complete", detail: "Take a short break", symbol: "checkmark", action: "Again", done: "Started") { a.start(minutes: max(1, Int(a.total / 60))) } }
        if a.hasTimer {
            return Brief(figure: a.timerText, title: a.paused > 0 ? "Paused" : "Focusing", detail: a.paused > 0 ? "\(Int(ceil(a.remaining / 60))) min left" : "Ends at \(time(a.endsAt))", symbol: "timer",
                         action: a.paused > 0 ? "Resume" : "Pause", done: a.paused > 0 ? "Resume" : "Pause", level: 1 - a.progress) { a.togglePause(); haptic() }
        }
        return Brief(figure: "25", unit: "min", title: "One thing at a time", detail: "The time stays next to the notch", symbol: "timer", action: "Start", done: "Started") { withAnimation(Motion.smooth) { a.start() }; haptic() }
    }

    private static func shelf() -> Brief {
        let f = Activities.shared.files
        guard let last = f.last else { return Brief(title: "Nothing on the shelf", detail: "Drag files here to keep them close", symbol: "tray", level: 0) }
        return Brief(figure: "\(f.count)", unit: f.count == 1 ? "file" : "files", title: f.count == 1 ? last.lastPathComponent : "\(f.count) files on the shelf", detail: f.count == 1 ? "On the shelf" : "Newest: \(last.lastPathComponent)",
                     symbol: "tray.full", action: "Show", done: "Show") { IslandModel.shared.showAll(.shelf) }
    }

    /// The one thing worth saying in the small state.
    static func headline(_ now: Date = Date()) -> (title: String, detail: String, tab: IslandTab) {
        let a = Activities.shared, live = LiveCenter.shared, cal = CalendarModel.shared, m = MediaModel.shared
        if live.alarmRinging { return ("Time’s up", "Alarm", .today) }
        if let x = live.activities.first { return (x.title, x.shortValue, .today) }
        if a.hasTimer { return (a.completed ? "Session complete" : a.paused > 0 ? "Paused" : "Focusing", a.completed ? "" : a.timerText, .focus) }
        let soon = cal.start.map { $0.timeIntervalSince(now) } ?? .infinity
        if let t = cal.title, let s = cal.start, soon < 3600 { return s <= now ? (t, "now", .today) : (t, until(s, now), .today) }
        if m.active, m.playing { return (m.displayTitle, m.displayArtist, .media) }
        if let t = cal.title, let s = cal.start, Calendar.current.isDate(s, inSameDayAs: now) { return (t, time(s), .today) }
        if a.taskPinned, !a.task.isEmpty { return (a.task, "", .focus) }
        return (now.formatted(.dateTime.weekday(.wide)), now.formatted(.dateTime.day().month(.wide)), .today)
    }
}

// MARK: - The stage

/// What a theme shows when the island is open.
struct ThemeStage: View {
    var body: some View {
        switch IslandModel.shared.theme {
        case .classic: EmptyView()
        case .daylight: DaylightStage()
        case .dial: DialStage()
        case .lens: LensStage()
        case .cards: CardsStage()
        case .face: FaceStage()
        case .ribbon: RibbonStage()
        case .line: LineStage()
        }
    }
}

/// What a theme shows below the menu bar while the pointer is on the notch.
struct ThemeGlance: View {
    var body: some View {
        // Minutes pass while you look.
        TimelineView(.periodic(from: .now, by: 20)) { ctx in
            switch IslandModel.shared.theme {
            case .classic, .cards: EmptyView()
            case .daylight: DaylightGlance(now: ctx.date)
            case .dial: DialGlance(now: ctx.date)
            case .lens: LensGlance(now: ctx.date)
            case .face: FaceGlance(now: ctx.date)
            case .ribbon: RibbonGlance(now: ctx.date)
            case .line: LineGlance(now: ctx.date)
            }
        }
        .allowsHitTesting(IslandModel.shared.theme == .ribbon)
    }
}

/// The island's own background in a theme.
struct ThemeSurface: View {
    var shape: IslandShape
    var mode: IslandMode
    var body: some View {
        let model = IslandModel.shared, bar = model.geometry.barHeight
        let small = mode == .compact && model.glancing
        switch model.theme {
        case .daylight where (mode == .expanded && model.native) || small: Sky(small: small).clipShape(shape)
        case .daylight where mode == .expanded:
            shape.fill(LinearGradient(colors: [.black, Color(hex: 0x0A0D15)], startPoint: .top, endPoint: .bottom))
        case .dial where mode == .expanded || small:
            shape.fill(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.16), .init(color: Color(hex: 0x141312), location: 1)], startPoint: .top, endPoint: .bottom))
        case .lens where mode == .expanded || small: LensGlass(shape: shape, bar: bar, strong: mode == .expanded && !model.native)
        default: shape.fill(Color.black)
        }
    }
}

// MARK: - Shared pieces

extension Color {
    init(hex: UInt32) { self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255) }
}

/// Goes down at once, comes back on a spring.
struct PressStyle: ButtonStyle {
    var hoverLight = 0.08
    func makeBody(configuration: Configuration) -> some View { PressBody(configuration: configuration, light: hoverLight) }
}
private struct PressBody: View {
    let configuration: ButtonStyleConfiguration
    let light: Double
    @State private var hover = false
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        configuration.label
            .contentShape(Rectangle())
            .brightness(hover ? light : 0)
            .scaleEffect(configuration.isPressed ? 0.955 : 1)
            .opacity(enabled ? 1 : 0.35)
            .animation(configuration.isPressed ? .easeOut(duration: 0.09) : Motion.pick(.spring(response: 0.32, dampingFraction: 0.6)), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.15), value: hover)
            .onHover { hover = $0 && enabled }
    }
}

/// A brief's button. Says what it did for a moment.
struct ActButton<Look: View>: View {
    let brief: Brief
    @ViewBuilder var look: (String) -> Look
    @State private var done: String?
    var body: some View {
        if let action = brief.action {
            Button {
                let said = brief.done
                brief.run()
                guard said != action else { return }
                done = said
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { done = nil }
            } label: { look(done ?? action).lineLimit(1).fixedSize() }
                .buttonStyle(PressStyle())
                .onChange(of: brief.title) { _, _ in done = nil }
        }
    }
}

/// Previous, play or pause, next.
enum TransportKey { case back, play, next }
struct Transport<Look: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder var look: (TransportKey, String) -> Look
    var body: some View {
        let m = MediaModel.shared, skip = m.supportsSkip15
        HStack(spacing: spacing) {
            Button { skip ? m.scrub(to: max(0, m.elapsed() - 15)) : MediaEngine.shared.previous() } label: { look(.back, skip ? "gobackward.15" : "backward.fill") }
                .disabled(!m.canSkip).accessibilityLabel(skip ? "Back 15 seconds" : "Previous")
            Button { MediaEngine.shared.toggle(); haptic() } label: { look(.play, m.playing ? "pause.fill" : "play.fill").contentTransition(.symbolEffect(.replace)) }
                .keyboardShortcut(.space, modifiers: []).accessibilityLabel(m.playing ? "Pause" : "Play")
            Button { skip ? m.scrub(to: min(m.duration, m.elapsed() + 15)) : MediaEngine.shared.next() } label: { look(.next, skip ? "goforward.15" : "forward.fill") }
                .disabled(!m.canSkip).accessibilityLabel(skip ? "Forward 15 seconds" : "Next")
        }
        .buttonStyle(PressStyle())
    }
}

/// Keeps the song's clock running while something shows it.
struct Ticking<Content: View>: View {
    @ViewBuilder var content: (Double) -> Content
    var body: some View {
        content(MediaModel.shared.elapsed(at: Ticker.shared.now))
            .onAppear { Ticker.shared.acquire("theme") }
            .onDisappear { Ticker.shared.release("theme") }
    }
}

/// How far the song is. Drag it to move.
struct SongBar: View {
    var height: CGFloat = 8
    var radius: CGFloat = 4
    var track: Color
    var fill: Color
    @State private var drag: Double?
    var body: some View {
        let m = MediaModel.shared
        Ticking { elapsed in
            GeometryReader { geo in
                let at = drag ?? (m.duration > 0 ? elapsed / m.duration : 0)
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: radius).fill(track)
                    RoundedRectangle(cornerRadius: radius).fill(fill).frame(width: max(height, geo.size.width * min(1, max(0, at))))
                }
                .frame(height: height).frame(maxHeight: .infinity).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { drag = min(1, max(0, $0.location.x / max(1, geo.size.width))) }
                    .onEnded { g in m.scrub(to: min(1, max(0, g.location.x / max(1, geo.size.width))) * m.duration); drag = nil })
            }
        }
        .frame(height: max(16, height))
        .opacity(m.duration > 0 ? 1 : 0.4).allowsHitTesting(m.duration > 0)
        .accessibilityElement().accessibilityLabel("Playback position").accessibilityValue("\(Int(m.duration > 0 ? m.elapsed() / m.duration * 100 : 0)) percent")
    }
}

/// A pair of eyes that blinks by itself. `tab: nil` follows the pointer the way the small state does.
struct EyePair: View {
    var size: CGSize
    var pupil: CGFloat
    var gap: CGFloat
    var look: CGPoint
    @State private var shut = false
    var body: some View {
        let dizzy = EyesModel.shared.dizzy
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !dizzy)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2 * .pi / 13) * 13
            HStack(spacing: gap) {
                eye(dizzy ? CGPoint(x: cos(t) * 0.85, y: sin(t) * 0.85) : look, dizzy)
                eye(dizzy ? CGPoint(x: -cos(t) * 0.85, y: -sin(t) * 0.85) : look, dizzy)
            }
        }
        .fixedSize()
        .task {
            while !Task.isCancelled, !Motion.reduceMotion {
                try? await Task.sleep(for: .seconds(Double.random(in: 1.8...4.8)))
                guard !Task.isCancelled else { return }
                shut = true
                try? await Task.sleep(for: .seconds(0.11))
                shut = false
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
    private func eye(_ at: CGPoint, _ dizzy: Bool) -> some View {
        Eye(look: at, size: size, pupil: pupil)
            .animation(dizzy ? nil : .spring(response: 0.2, dampingFraction: 0.72), value: at)
            .scaleEffect(y: shut ? 0.08 : 1)
            .animation(.easeInOut(duration: 0.07), value: shut)
    }
}

/// Your copies in a theme's own colours. Click to copy, or drag one out.
struct ClipLines: View {
    struct Look {
        var font: Font, height: CGFloat, radius: CGFloat, pad: CGFloat
        var ink: Color, dim: Color, hover: Color, lit: Color, litInk: Color
    }
    var look: Look
    var body: some View {
        let state = ThemeState.shared, list = Facts.clips()
        if state.clipsLocked || list.isEmpty {
            let b = Facts.brief(.clips)
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) { Text(b.title).fontWeight(.semibold); Text(b.detail).foregroundStyle(look.dim).lineLimit(2) }
                Spacer(minLength: 0)
                ActButton(brief: b) { Text($0).fontWeight(.semibold).foregroundStyle(look.litInk).padding(.horizontal, 18).frame(height: 38).background(Capsule().fill(look.lit)) }
            }
            .font(look.font).foregroundStyle(look.ink).padding(.horizontal, look.pad).frame(maxHeight: .infinity)
        } else {
            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 0) { ForEach(list) { ClipLine(item: $0, look: look, copied: state.copied == $0.id) } }
            }
        }
    }
}

private struct ClipLine: View {
    let item: ClipItem
    let look: ClipLines.Look
    let copied: Bool
    @State private var hover = false
    var body: some View {
        let peers = LinkModel.shared.ready
        HStack(spacing: 10) {
            Text(Facts.line(item)).lineLimit(1).truncationMode(item.kind == .file ? .middle : .tail).frame(maxWidth: .infinity, alignment: .leading)
            if item.kind == .color { RoundedRectangle(cornerRadius: 5).fill(item.tint).frame(width: 30, height: 16).overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(look.ink.opacity(0.35), lineWidth: 1)) }
            if item.kind == .image, let t = ClipboardModel.shared.thumb(for: item) { Image(nsImage: t).resizable().scaledToFill().frame(width: 30, height: 22).clipShape(RoundedRectangle(cornerRadius: 5)) }
            if copied { Text("Copied") }
            else if hover, let p = peers.first {
                Button { LinkModel.shared.send(item, to: p.id); haptic() } label: { Image(systemName: "paperplane.fill").imageScale(.small).frame(width: 22, height: 22) }
                    .buttonStyle(PressStyle()).help("Send to \(p.name)").accessibilityLabel("Send to \(p.name)")
            } else if item.pinned { Image(systemName: "pin.fill").imageScale(.small).foregroundStyle(look.dim) }
        }
        .font(look.font).foregroundStyle(copied ? look.litInk : look.ink)
        .padding(.horizontal, look.pad).frame(height: look.height)
        .background(RoundedRectangle(cornerRadius: look.radius, style: .continuous).fill(copied ? look.lit : hover ? look.hover : .clear))
        .contentShape(Rectangle())
        .onTapGesture { ThemeState.shared.copy(item) }
        .onDrag { item.dragProvider }
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
        .contextMenu {
            Button("Copy") { ThemeState.shared.copy(item) }
            Button(item.pinned ? "Unpin" : "Pin") { ClipboardModel.shared.togglePin(item) }
            ForEach(peers) { p in Button("Send to \(p.name)") { LinkModel.shared.send(item, to: p.id) } }
            Divider()
            Button("Delete", role: .destructive) { ClipboardModel.shared.delete(item) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.title): \(item.text.prefix(80))").accessibilityHint("Copies it").accessibilityAddTraits(.isButton)
        .accessibilityAction { ThemeState.shared.copy(item) }
    }
}

/// What isn't a tab: the full page of this one, and the island's own buttons. It's at the end of `ThemeRow`.
struct MoreMenu: View {
    var tint: Color = Ink.secondary
    var size: CGFloat = 26
    @State private var hover = false
    var body: some View {
        let model = IslandModel.shared
        Menu {
            if model.native, !model.theme.overview { Button("Full \(model.tab.title) Page") { model.showAll(model.tab) } }
            Section {
                Button { model.select(.devices) } label: { Label("Devices", systemImage: "headphones") }
                Button { model.select(.help) } label: { Label("Shortcuts", systemImage: "questionmark") }
            }
            Section {
                Button("Floating Note") { NoteWindow.shared.show() }
                Button("Search the Clipboard") { IslandController.shared?.collapse(); ClipboardController.shared.show() }
                Toggle("Keep Open", isOn: Binding(get: { model.pinned }, set: { model.pinned = $0 }))
            }
            Section {
                Picker("Theme", selection: Binding(get: { model.theme }, set: { model.setTheme($0) })) { ForEach(IslandTheme.allCases) { Text($0.title).tag($0) } }
                Button("Settings…") { AppDelegate.shared?.openSettings() }
            }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 13, weight: .bold)).foregroundStyle(tint)
                .frame(width: size, height: size).background(Circle().fill(tint.opacity(hover ? 0.18 : 0))).contentShape(Circle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .onHover { hover = $0 }
        .help("More").accessibilityLabel("More")
    }
}

// MARK: - Scrolling

@MainActor
enum ThemeGestures {
    private static var sum: CGFloat = 0
    private static var last = 0.0

    /// True when the theme used the scroll itself, or when a list under the pointer needs it.
    static func took(_ e: NSEvent) -> Bool {
        let model = IslandModel.shared, state = ThemeState.shared
        let sideways = abs(e.scrollingDeltaX) >= abs(e.scrollingDeltaY)
        switch model.theme {
        case .classic, .lens: return false
        case .face, .ribbon, .cards: return model.tab == .clips && !sideways
        case .line: return true
        case .daylight:
            let d = sideways ? e.scrollingDeltaX : e.scrollingDeltaY
            if d != 0 { DaylightStage.nudge(Double(d) * (e.hasPreciseScrollingDeltas ? -0.012 : -0.25)) }
            return true
        case .dial:
            if sideways { return false }
            if model.tab == .clips, let p = state.pointer, p.x > -60 { return true }
            if e.phase == .began { sum = 0 }
            guard e.momentumPhase.isEmpty else { return true }
            sum += e.scrollingDeltaY
            let need: CGFloat = e.hasPreciseScrollingDeltas ? 34 : 0.9
            guard abs(sum) >= need, e.timestamp - last > 0.13 else { return true }
            DialStage.step(sum < 0 ? 1 : -1); sum = 0; last = e.timestamp
            return true
        }
    }
}
