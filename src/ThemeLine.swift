// Line: one line of text. It lists what matters now, and finds copies and commands as you type.

import AppKit
import SwiftUI

struct LineRow: Identifiable {
    enum Picture { case symbol(String), art, color(Color), image(NSImage) }
    var id: String
    var text: String
    var verb: String
    var said: String
    var picture: Picture
    /// After Return, this one is finished and the island can go.
    var closes = true
    var run: @MainActor () -> Void
}

@MainActor @Observable
final class LineModel {
    static let shared = LineModel()
    static let most = 5
    var query = "" { didSet { if query != oldValue { at = 0; done = nil; refresh() } } }
    var at = 0
    private(set) var done: String?
    private(set) var rows: [LineRow] = []

    func clear() { query = ""; at = 0; done = nil }
    func refresh() {
        rows = Self.find(query)
        at = min(at, max(0, rows.count - 1))
    }
    func move(_ d: Int) { guard !rows.isEmpty else { return }; at = (at + d + rows.count) % rows.count; done = nil }

    func run(_ row: LineRow, thenClose: Bool) {
        row.run()
        done = row.id
        if thenClose, row.closes {
            // Long enough to read "Copied", then the keyboard goes back to the app you were in.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { IslandController.shared?.collapse() }
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { let m = LineModel.shared; if m.done == row.id { m.done = nil }; m.refresh() }
        }
    }

    // MARK: finding

    /// Commands first, then copies. With nothing typed: what's on now, and your newest copies.
    static func find(_ query: String) -> [LineRow] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let locked = ThemeState.shared.clipsLocked
        if q.isEmpty {
            var out: [LineRow] = []
            if MediaModel.shared.active { out.append(song()) }
            if let m = meeting() { out.append(m) }
            if Activities.shared.privacy {}
            else if locked { out.append(LineRow(id: "unlock", text: "Unlock the clipboard", verb: "Unlock", said: "Unlock", picture: .symbol("touchid"), closes: false) { ThemeState.shared.unlock() }) }
            else { out += Facts.clips(most).map(copy) }
            if out.count < most { out += commands("").prefix(most - out.count) }
            return Array(out.prefix(most))
        }
        let words = plain(q).split(separator: " ")
        let fits = commands(q).filter { row in let t = plain(row.text); return words.allSatisfy { t.contains($0) } }
        let copies = locked ? [] : ClipboardModel.shared.find(q, most: most).map(copy)
        // A command that starts with what you typed is almost surely it; the rest wait behind the copies.
        let sure = fits.filter { plain($0.text).hasPrefix(plain(q)) }, other = fits.filter { r in !sure.contains { $0.id == r.id } }
        return Array((sure.prefix(3) + copies + other).prefix(most))
    }
    private static func plain(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }

    private static func song() -> LineRow {
        let m = MediaModel.shared
        return LineRow(id: "song", text: m.artist.isEmpty ? m.displayTitle : "\(m.displayTitle), \(m.artist)", verb: m.playing ? "Pause" : "Play", said: m.playing ? "Paused" : "Playing", picture: .art) { MediaEngine.shared.toggle() }
    }
    private static func meeting() -> LineRow? {
        let c = CalendarModel.shared
        guard let t = c.title, let s = c.start, s.timeIntervalSinceNow < 43200 else { return nil }
        return LineRow(id: "meeting", text: "\(t) \(Facts.until(s, Date()))", verb: c.joinURL == nil ? "Open" : "Join", said: c.joinURL == nil ? "Opening" : "Joining", picture: .symbol("calendar")) { Facts.join(c.joinURL, at: s) }
    }
    private static func copy(_ c: ClipItem) -> LineRow {
        var p = LineRow.Picture.symbol(c.symbol)
        if c.kind == .color { p = .color(c.tint) } else if c.kind == .image, let t = ClipboardModel.shared.thumb(for: c) { p = .image(t) }
        return LineRow(id: c.id.uuidString, text: Facts.line(c), verb: "Copy", said: "Copied", picture: p) { ThemeState.shared.copy(c) }
    }

    /// The minutes in "focus 40", if they make sense.
    nonisolated static func minutes(in q: String) -> Int? {
        q.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }.first { (1...180).contains($0) }
    }

    private static func commands(_ q: String) -> [LineRow] {
        let a = Activities.shared, link = LinkModel.shared, media = MediaModel.shared
        var out: [LineRow] = []
        func add(_ id: String, _ text: String, _ verb: String, _ said: String, _ symbol: String, closes: Bool = true, _ run: @escaping @MainActor () -> Void) {
            out.append(LineRow(id: id, text: text, verb: verb, said: said, picture: .symbol(symbol), closes: closes, run: run))
        }
        if media.active {
            add("toggle", media.playing ? "Pause the music" : "Play the music", media.playing ? "Pause" : "Play", media.playing ? "Paused" : "Playing", media.playing ? "pause.fill" : "play.fill") { MediaEngine.shared.toggle() }
            if media.canSkip {
                add("next", "Next song", "Skip", "Skipped", "forward.fill", closes: false) { MediaEngine.shared.next() }
                add("back", "Previous song", "Go back", "Back", "backward.fill", closes: false) { MediaEngine.shared.previous() }
            }
        }
        if !q.isEmpty, let m = meeting() { out.append(m) }
        for p in link.ready {
            add("clip-" + p.id, "Send clipboard to \(p.name)", "Send", "Sent", p.symbol) { link.sendClipboard(to: p.id) }
            add("file-" + p.id, "Send a file to \(p.name)", "Choose", "Choosing", "doc.badge.plus") { Facts.sendFiles(to: p) }
        }
        if a.hasTimer, !a.completed {
            add("pause", a.paused > 0 ? "Resume focus" : "Pause focus", a.paused > 0 ? "Resume" : "Pause", a.paused > 0 ? "Resumed" : "Paused", "timer") { a.togglePause() }
            add("end", "End focus", "End", "Ended", "stop.fill") { a.reset() }
        } else {
            // The number you typed is in the name, so "focus 40" finds it.
            let m = minutes(in: q) ?? 25
            add("focus", "Focus for \(m) minutes", "Start", "Started", "timer") { a.start(minutes: m) }
        }
        add("note", "Write a note", "Open", "Opening", "square.and.pencil") { NoteWindow.shared.show() }
        for t in IslandModel.shared.tabs + [.devices] { add("tab-" + t.rawValue, "\(t.title) page", "Open", "Open", t.symbol, closes: false) { IslandModel.shared.showAll(t) } }
        add("board", "Search the whole clipboard", "Open", "Open", "doc.on.clipboard") { IslandController.shared?.collapse(); ClipboardController.shared.show() }
        add("privacy", "Privacy mode", "Turn on", "On", "eye.slash.fill") { PrivacyGuard.shared.manualToggle(); withAnimation(Motion.smooth) { a.privacy = true } }
        add("settings", "Settings", "Open", "Opening", "gearshape.fill") { AppDelegate.shared?.openSettings() }
        return out
    }
}

struct LineStage: View {
    static let row: CGFloat = 42
    /// Below the menu bar: the line, its rows, and room around them.
    @MainActor static var height: CGFloat { 4 + 50 + 6 + row * CGFloat(max(1, LineModel.shared.rows.count)) + 10 }
    @FocusState private var typing: Bool

    var body: some View {
        @Bindable var line = LineModel.shared
        let bar = IslandModel.shared.geometry.barHeight
        let q = Double(line.query.count), rest = CGPoint(x: min(0.95, 0.35 + q * 0.04), y: q > 0 ? 0 : 0.55)
        VStack(spacing: 6) {
            HStack(spacing: 14) {
                // While you type they follow the words.
                EyePair(size: CGSize(width: 18, height: 22), pupil: 5, gap: 5, look: q > 0 ? rest : ThemeState.shared.look(from: CGPoint(x: -270, y: bar + 29), rest: rest))
                TextField("", text: $line.query, prompt: Text("Find a copy, or say what to do").foregroundStyle(Color(hex: 0x8F8F8F)))
                    .textFieldStyle(.plain).font(.system(size: 22, weight: .medium)).focused($typing)
                    .onSubmit { if line.rows.indices.contains(line.at) { line.run(line.rows[line.at], thenClose: true) }; typing = true }
                    .onKeyPress(.downArrow) { line.move(1); return .handled }
                    .onKeyPress(.upArrow) { line.move(-1); return .handled }
                    .onExitCommand { if line.query.isEmpty { IslandController.shared?.collapse() } else { line.query = "" } }
                    .accessibilityLabel("Find or do something")
            }
            .padding(.horizontal, 14).frame(height: 50)
            VStack(spacing: 0) {
                ForEach(Array(line.rows.enumerated()), id: \.element.id) { i, r in LineRowView(row: r, on: i == line.at, done: line.done == r.id) { line.at = i } }
                if line.rows.isEmpty {
                    Text("Nothing called that. Try a word from something you copied.").font(.system(size: 14.5)).foregroundStyle(Color(hex: 0xA6A6A6)).padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: Self.row, alignment: .leading)
                }
            }
        }
        .padding(.top, bar + 4).padding(.horizontal, 8).padding(.bottom, 10)
        .frame(width: 620).foregroundStyle(.white)
        .onAppear { line.refresh(); DispatchQueue.main.async { typing = true } }
        .onChange(of: MediaModel.shared.playing) { _, _ in line.refresh() }
        .onChange(of: MediaModel.shared.title) { _, _ in line.refresh() }
        .onChange(of: ClipboardModel.shared.items.map(\.id)) { _, _ in line.refresh() }
        .onChange(of: LinkModel.shared.ready.map(\.id)) { _, _ in line.refresh() }
        .onChange(of: CalendarModel.shared.minutesAway) { _, _ in line.refresh() }
        .onChange(of: ThemeState.shared.unlocks) { _, _ in line.refresh() }
        .animation(Motion.pick(Motion.morph), value: line.rows.count)
    }
}

private struct LineRowView: View {
    let row: LineRow
    let on: Bool
    let done: Bool
    let point: () -> Void
    var body: some View {
        Button { point(); LineModel.shared.run(row, thenClose: false) } label: {
            HStack(spacing: 12) {
                picture.frame(width: 28, height: 28)
                Text(row.text).font(.system(size: 14.5, weight: .medium)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                Text(done ? row.said : row.verb).font(.system(size: 13)).foregroundStyle(on ? .black : Color(hex: 0x8F8F8F)).contentTransition(.opacity)
            }
            .foregroundStyle(on ? .black : .white)
            .padding(.horizontal, 14).frame(height: LineStage.row)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(on ? .white : .clear))
        }
        .buttonStyle(PressStyle(hoverLight: 0))
        .onHover { if $0 { point() } }
        .accessibilityAddTraits(on ? .isSelected : [])
    }
    @ViewBuilder private var picture: some View {
        switch row.picture {
        case .symbol(let s):
            // As text, so it's drawn together with the words and never ends up under the white row.
            Text(Image(systemName: s)).font(.system(size: 14.5, weight: .medium)).foregroundStyle(on ? Color.black : Color.white)
        case .art: ArtworkView(image: MediaModel.shared.artwork, appIcon: MediaModel.shared.appIcon, size: 28, radius: 7, badge: false)
        case .color(let c): RoundedRectangle(cornerRadius: 7).fill(c).frame(width: 24, height: 24)
        case .image(let i): Image(nsImage: i).resizable().scaledToFill().frame(width: 28, height: 28).clipShape(RoundedRectangle(cornerRadius: 7))
        }
    }
}

struct LineGlance: View {
    let now: Date
    var body: some View {
        let h = Facts.headline(now), size = IslandTheme.line.glance
        HStack(spacing: 10) {
            EyePair(size: CGSize(width: 18, height: 22), pupil: 5, gap: 5, look: EyesModel.shared.look)
            HStack(spacing: 10) {
                Text(h.title).font(.system(size: 14, weight: .medium)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                Text(h.detail).font(.system(size: 13)).lineLimit(1).frame(maxWidth: 120, alignment: .trailing).fixedSize(horizontal: true, vertical: false)
            }
            .foregroundStyle(.black).padding(.horizontal, 12).frame(height: 34).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white))
        }
        .padding(.leading, 14).padding(.trailing, 6).padding(.top, 5).padding(.bottom, 7)
        .frame(width: size.width, height: size.height)
    }
}
