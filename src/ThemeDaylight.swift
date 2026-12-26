// Daylight: the island is the sky at this hour. Your day lies along the sun's path; drag the sun back
// to a copy or a song, or ahead to what's next.

import SwiftUI

/// Something that happened, or will, at a time today.
struct Moment: Identifiable {
    enum What { case clip(ClipItem), song(SongLog.Song), event(CalendarModel.Event) }
    let id: String
    let hour: Double
    let end: Double
    let what: What
}

/// Where the hours lie on the arc.
struct DayArc: Equatable {
    static let rx = 276.0, ry = 128.0
    var from: Double, to: Double, cy: Double
    func point(_ h: Double) -> CGPoint {
        let a = Double.pi * (1 - min(1, max(0, (h - from) / (to - from))))
        return CGPoint(x: 320 + Self.rx * cos(a), y: cy - Self.ry * sin(a))
    }
    func hour(x: Double) -> Double {
        let a = acos(min(1, max(-1, (x - 320) / Self.rx)))
        return from + (1 - a / .pi) * (to - from)
    }
    /// The usual day, stretched if you're up earlier or later than that.
    static func around(_ now: Double, _ hours: [Double], cy: Double) -> DayArc {
        DayArc(from: min(7, floor(([now] + hours).min() ?? now)), to: min(24, max(21, ceil(([now] + hours).max() ?? now) + 0.5)), cy: cy)
    }
}

@MainActor
enum Day {
    static func hour(_ d: Date) -> Double {
        let c = Calendar.current.dateComponents([.hour, .minute, .second], from: d)
        return Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60 + Double(c.second ?? 0) / 3600
    }
    static func moments(_ now: Date) -> [Moment] {
        let cal = Calendar.current
        var out: [Moment] = CalendarModel.shared.today.enumerated().map { i, e in
            Moment(id: "e\(i)", hour: hour(e.start), end: cal.isDate(e.end, inSameDayAs: e.start) ? hour(e.end) : 24, what: .event(e))
        }
        if P.clipboard, !ThemeState.shared.clipsLocked {
            out += ClipboardModel.shared.items.filter { cal.isDate($0.date, inSameDayAs: now) }.prefix(60).map { let h = hour($0.date); return Moment(id: $0.id.uuidString, hour: h, end: h, what: .clip($0)) }
        }
        out += SongLog.shared.songs.filter { cal.isDate($0.date, inSameDayAs: now) }.map { let h = hour($0.date); return Moment(id: $0.id.uuidString, hour: h, end: h, what: .song($0)) }
        return out.sorted { $0.hour < $1.hour }
    }

    /// What the sun is over: the nearest thing within the hour, on the same side of now.
    nonisolated static func near(_ list: [Moment], at h: Double, now: Double) -> Moment? {
        list.filter { (h < now ? $0.hour <= now : $0.end > now) && gap($0, h) < 1 }.min { gap($0, h) < gap($1, h) }
    }
    nonisolated private static func gap(_ m: Moment, _ h: Double) -> Double { h < m.hour ? m.hour - h : h > m.end ? h - m.end : 0 }

    nonisolated static func ago(_ minutes: Int) -> String {
        minutes == 0 ? "Now" : minutes < 0 ? Facts.span(-minutes) + " ago" : "In " + Facts.span(minutes)
    }
}

/// Colours of the sky through a whole day: high up, at the horizon, and the sun (or moon).
struct SkyColors {
    typealias RGB = (Double, Double, Double)
    var high: RGB, low: RGB, sun: RGB
    private static let keys: [(Double, UInt32, UInt32, UInt32)] = [
        (0, 0x070A1C, 0x1B2148, 0xE9E4FF), (5, 0x0E1433, 0x3A3566, 0xE9E4FF), (6.5, 0x2A3768, 0xD98F86, 0xFFD2B0), (8, 0x2B4877, 0xE8B9A0, 0xFFE9C9),
        (10, 0x275C96, 0xA9CFE8, 0xFFF6E0), (13, 0x1F62A6, 0x8FC6EA, 0xFFFBEF), (16, 0x2C5A94, 0xE9CFA6, 0xFFF0CC), (18, 0x43467F, 0xF09A6A, 0xFFD49A),
        (19.2, 0x2E2857, 0xC75F6B, 0xFFB489), (20, 0x14163A, 0x5A3F78, 0xE9E4FF), (22, 0x0A0D26, 0x2A2550, 0xE9E4FF), (24, 0x070A1C, 0x1B2148, 0xE9E4FF),
    ]
    static func at(_ hour: Double) -> SkyColors {
        let h = min(24, max(0, hour)), i = max(0, (keys.firstIndex { $0.0 >= h } ?? 1) - 1), a = keys[i], b = keys[i + 1], k = (h - a.0) / (b.0 - a.0)
        func mix(_ x: UInt32, _ y: UInt32) -> RGB {
            func c(_ v: UInt32, _ s: UInt32) -> Double { Double(v >> s & 0xFF) / 255 }
            return (c(x, 16) + (c(y, 16) - c(x, 16)) * k, c(x, 8) + (c(y, 8) - c(x, 8)) * k, c(x, 0) + (c(y, 0) - c(x, 0)) * k)
        }
        return SkyColors(high: mix(a.1, b.1), low: mix(a.2, b.2), sun: mix(a.3, b.3))
    }
    static func color(_ c: RGB) -> Color { Color(.sRGB, red: c.0, green: c.1, blue: c.2) }
    static func stars(_ h: Double) -> Double { h < 5 || h > 21 ? 1 : h < 6.5 ? (6.5 - h) / 1.5 : h > 19.5 ? (h - 19.5) / 1.5 : 0 }
}

struct Sky: View {
    var small: Bool
    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { ctx in
            let hour = ThemeState.shared.hour ?? Day.hour(ctx.date), c = SkyColors.at(hour), stars = SkyColors.stars(hour)
            let bar = IslandModel.shared.geometry.barHeight
            GeometryReader { geo in
                let h = max(1, geo.size.height), at = { (y: CGFloat) in min(1, max(0, y / h)) }
                let high = SkyColors.color(c.high), low = SkyColors.color(c.low)
                ZStack {
                    LinearGradient(stops: small
                        ? [.init(color: .black, location: 0), .init(color: .black, location: at(bar - 3)), .init(color: high, location: at(bar + 14)), .init(color: low, location: at(bar + 30))]
                        : [.init(color: .black, location: 0), .init(color: .black, location: at(bar - 2)), .init(color: high, location: at(bar + 54)), .init(color: high, location: at(bar + 112)), .init(color: low, location: at(bar + 182))],
                                   startPoint: .top, endPoint: .bottom)
                    if stars > 0, !small {
                        Canvas { g, size in
                            var seed: UInt32 = 7
                            func next() -> Double { seed = seed &* 1_664_525 &+ 1_013_904_223; return Double(seed >> 8 & 0xFFFF) / 65535 }
                            for _ in 0..<46 {
                                let x = next() * size.width, y = bar + 14 + next() * 120, r = 0.5 + next() * 0.8
                                g.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity((0.25 + next() * 0.55) * stars)))
                            }
                        }
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}

struct DaylightStage: View {
    private static let dark = Color(hex: 0x0A0D15)
    @State private var felt: String?

    /// Scrolling moves the sun too.
    @MainActor static func nudge(_ hours: Double) {
        let now = Date(), n = Day.hour(now), arc = DayArc.around(n, Day.moments(now).map(\.hour), cy: 0)
        ThemeState.shared.hour = min(arc.to, max(arc.from, (ThemeState.shared.hour ?? n) + hours))
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { ctx in stage(ctx.date) }
    }

    private func stage(_ now: Date) -> some View {
        let size = IslandTheme.daylight.size(bar: IslandModel.shared.geometry.barHeight), n = Day.hour(now), list = Day.moments(now)
        let arc = DayArc.around(n, list.map(\.hour), cy: size.height - 88), hour = ThemeState.shared.hour ?? n
        let picked = ThemeState.shared.hour == nil ? nil : Day.near(list, at: hour, now: n), sun = arc.point(hour), c = SkyColors.at(hour)
        let minutes = Int(((hour - n) * 60).rounded())
        return ZStack(alignment: .topLeading) {
            Canvas { g, _ in
                var path = Path(); path.move(to: arc.point(arc.from))
                for i in 1...60 { path.addLine(to: arc.point(arc.from + (arc.to - arc.from) * Double(i) / 60)) }
                g.stroke(path, with: .color(.white.opacity(0.32)), lineWidth: 1.5)
                for m in list {
                    let lit = m.id == picked?.id
                    if case .event = m.what, m.end - m.hour > 0.05 {   // a meeting is as long as it is
                        var span = Path(); span.move(to: arc.point(m.hour))
                        for i in 1...12 { span.addLine(to: arc.point(m.hour + (m.end - m.hour) * Double(i) / 12)) }
                        g.stroke(span, with: .color(.white.opacity(lit ? 1 : 0.75)), style: StrokeStyle(lineWidth: lit ? 7 : 5, lineCap: .round))
                    } else {
                        let p = arc.point(m.hour), r: CGFloat = lit ? 5 : 3
                        g.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(lit ? 1 : 0.7)))
                    }
                }
                if ThemeState.shared.hour != nil {   // now stays marked while you look elsewhere
                    let p = arc.point(n); g.stroke(Path(ellipseIn: CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12)), with: .color(.white), lineWidth: 1.5)
                }
            }
            Circle().fill(SkyColors.color(c.sun)).frame(width: 40, height: 40)
                .shadow(color: SkyColors.color(c.sun).opacity(0.75), radius: 9).shadow(color: SkyColors.color(c.sun).opacity(0.55), radius: 34)
                .position(sun).allowsHitTesting(false)
            VStack(spacing: 0) {
                Text(Day.ago(minutes)).font(.system(size: 13.5, weight: .semibold)).contentTransition(.numericText())
                let t = clock(hour, now), digits = t.prefix { !$0.isWhitespace && !$0.isLetter }
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(digits.isEmpty ? t : String(digits)).font(.system(size: 52, weight: .light)).tracking(-1.5).monospacedDigit()
                    if !digits.isEmpty, digits.count < t.count { Text(t.dropFirst(digits.count).trimmingCharacters(in: .whitespaces)).font(.system(size: 20, weight: .regular)) }
                }
            }
            .shadow(color: .black.opacity(0.3), radius: 6)
            .frame(width: size.width).offset(y: size.height - 188).allowsHitTesting(false)
            // The whole sky can be dragged, not only the sun.
            Color.clear.contentShape(Rectangle()).frame(width: size.width, height: size.height - 84)
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag($0.location, arc, n, list) })
                .accessibilityElement().accessibilityLabel("Move through your day").accessibilityValue(clock(hour, now))
                .accessibilityAdjustableAction { Self.nudge($0 == .increment ? 0.5 : -0.5) }
            HStack {
                Spacer()
                if ThemeState.shared.hour != nil {
                    Button { withAnimation(Motion.pick(.spring(response: 0.5, dampingFraction: 0.85))) { ThemeState.shared.hour = nil } } label: {
                        Text("Now").font(.system(size: 12, weight: .semibold)).padding(.horizontal, 10).frame(height: 24).background(Capsule().fill(.white.opacity(0.18)))
                    }.buttonStyle(PressStyle()).transition(.opacity)
                }
            }
            .padding(.trailing, 14).frame(width: size.width).offset(y: IslandModel.shared.geometry.barHeight + 4)
            ground(picked, now, n, hour).frame(width: size.width, height: 84).background(Self.dark).offset(y: size.height - 84)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .foregroundStyle(.white)
    }

    private func drag(_ p: CGPoint, _ arc: DayArc, _ now: Double, _ list: [Moment]) {
        let h = arc.hour(x: p.x)
        // Now holds on a little, so it's easy to come back to.
        let new = abs(arc.point(now).x - p.x) < 7 ? nil : h
        let over = new.flatMap { Day.near(list, at: $0, now: now)?.id } ?? "now"
        if felt != nil, felt != over { haptic() }
        felt = over
        ThemeState.shared.hour = new
    }

    private func clock(_ h: Double, _ now: Date) -> String {
        let m = min(1439, Int((h * 60).rounded(.down)))
        return Facts.time(Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: now) ?? now)
    }

    // MARK: what's under the sun

    @ViewBuilder private func ground(_ m: Moment?, _ now: Date, _ n: Double, _ hour: Double) -> some View {
        let playing = MediaModel.shared.active && MediaModel.shared.playing
        HStack(spacing: 16) {
            if let m { moment(m, now) }
            else if ThemeState.shared.hour != nil {
                let known = hour < n || CalendarModel.shared.connected, next = CalendarModel.shared.today.filter { Day.hour($0.start) > hour && $0.start > now }.min { $0.start < $1.start }
                let b = Brief(title: hour < n ? "Nothing here" : known ? "Nothing planned" : "See your meetings here", detail: hour < n ? "Copies, songs and meetings show up as the day goes" : known ? (next.map { "Free until \(Facts.time($0.start))" } ?? "Free for the rest of the day") : "Connect your calendar",
                              symbol: "calendar", action: known ? nil : CalendarModel.shared.denied ? "Settings" : "Connect", done: "Asking") { Facts.connectCalendar() }
                words(b); act(b)
            } else if let start = CalendarModel.shared.start, start.timeIntervalSince(now) < (playing ? 900 : 43200) || LiveCenter.shared.alarmRinging {
                let b = Facts.brief(.today, now: now); words(b); act(b)
            } else if MediaModel.shared.active { song() }
            else if let b = latest(now) { words(b); act(b) }
            else { let b = Facts.brief(.today, now: now); words(b); act(b) }
        }
        .padding(.leading, 24).padding(.trailing, 20).padding(.bottom, 4)
    }

    private func latest(_ now: Date) -> Brief? {
        ThemeState.shared.clipsLocked || ClipboardModel.shared.items.isEmpty ? nil : Facts.brief(.clips, now: now)
    }

    @ViewBuilder private func moment(_ m: Moment, _ now: Date) -> some View {
        switch m.what {
        case .clip(let c):
            if c.kind == .color { tile { c.tint } }
            else if c.kind == .image, let t = ClipboardModel.shared.thumb(for: c) { tile { Image(nsImage: t).resizable().scaledToFill() } }
            let b = Brief(title: Facts.line(c), detail: "Copied " + (Facts.appName(c.appBundleID).map { "from \($0) " } ?? "") + "at " + Facts.time(c.date), symbol: c.symbol, action: "Copy", done: "Copied") { ThemeState.shared.copy(c) }
            words(b).onDrag { c.dragProvider }; act(b)
        case .song(let s):
            if s.key == MediaModel.shared.trackKey, MediaModel.shared.active { song() }
            else {
                let name = s.artist.isEmpty ? s.title : "\(s.title), \(s.artist)"
                let b = Brief(title: s.title, detail: (s.artist.isEmpty ? "" : s.artist + ", ") + "at " + Facts.time(s.date), symbol: "music.note", action: "Copy name", done: "Copied") {
                    let pb = NSPasteboard.general; pb.clearContents(); pb.setString(name, forType: .string); haptic()
                }
                words(b); act(b)
            }
        case .event(let e):
            let b = Brief(title: e.title.isEmpty ? "Meeting" : e.title, detail: Facts.time(e.start) + " to " + Facts.time(e.end) + (Facts.room(e.location).map { ", " + $0 } ?? ""), symbol: "calendar",
                          action: e.joinURL == nil || e.end < now ? "Open" : "Join", done: e.joinURL == nil || e.end < now ? "Opening" : "Joining") { Facts.join(e.end < now ? nil : e.joinURL, at: e.start) }
            words(b); act(b)
        }
    }

    @ViewBuilder private func song() -> some View {
        let m = MediaModel.shared
        tile { ArtworkView(image: m.artwork, appIcon: m.appIcon, size: 48, radius: 10, badge: false) }
        Ticking { t in words(Brief(title: m.displayTitle, detail: m.displayArtist + (m.duration > 0 ? ", \(Facts.clock(m.duration - t)) left" : ""), symbol: "")) }
        Transport(spacing: 4) { key, symbol in
            Image(systemName: symbol).font(.system(size: key == .play ? 16 : 14, weight: .bold)).foregroundStyle(key == .play ? Self.dark : .white)
                .frame(width: key == .play ? 44 : 34, height: 44).background { if key == .play { Circle().fill(.white) } }
        }
    }

    private func tile<V: View>(@ViewBuilder _ v: () -> V) -> some View { v().frame(width: 48, height: 48).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous)) }
    private func words(_ b: Brief) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(b.title).font(.system(size: 17, weight: .semibold)).lineLimit(1)
            Text(b.detail).font(.system(size: 13.5)).foregroundStyle(Color(hex: 0xAEB6C6)).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
    }
    private func act(_ b: Brief) -> some View {
        ActButton(brief: b) { Text($0).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(Self.dark).padding(.horizontal, 20).frame(height: 40).background(Capsule().fill(.white)) }
    }
}

struct DaylightGlance: View {
    let now: Date
    var body: some View {
        let h = Facts.headline(now), size = IslandTheme.daylight.glance, sun = SkyColors.color(SkyColors.at(Day.hour(now)).sun)
        ZStack(alignment: .bottom) {
            Circle().fill(sun).frame(width: 34, height: 34).shadow(color: sun.opacity(0.7), radius: 16).frame(maxHeight: .infinity, alignment: .top).padding(.top, 8)
            HStack(spacing: 10) {
                Text(h.title).fontWeight(.semibold).lineLimit(1)
                Spacer(minLength: 0)
                Text(h.detail).lineLimit(1).layoutPriority(h.tab == .media ? 0 : 1)
            }
            .font(.system(size: 12.5)).padding(.horizontal, 18).frame(maxWidth: .infinity).frame(height: 26)
            .background(Color(hex: 0x0A0D15).padding(.horizontal, -80))
        }
        .frame(width: size.width, height: size.height).foregroundStyle(.white)
    }
}
