// Records the pictures in the README from the app's own views, with made-up songs, copies and meetings.
// Nothing on this Mac is read or shown. Run scripts/pictures.sh.
import AppKit
import SwiftUI

typealias Grab = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?

@MainActor @Observable final class Stage {
    static let shared = Stage()
    var cursor = CGPoint(x: 700, y: 330)
    var pressed = false
    var caption = ""
    var hue = 0
    var seen = true
}

struct Backdrop: View {
    static let looks: [[UInt32]] = [[0x1B2250, 0x6A3FA0, 0xF0788A, 0xFFB98A], [0x0E2A4F, 0x1E6E9E, 0x7CC6D8, 0xF7DDB0], [0x1C1A17, 0x4A3A2C, 0xA8794B, 0xE6C08A],
                                    [0x12324A, 0x2F7D8C, 0x8FD0B8, 0xF2EBC4], [0x2A1746, 0x5B34A8, 0xB06BE0, 0xF7B7D8], [0x3A1230, 0x9C2F6A, 0xF06A8C, 0xFFC5A0],
                                    [0x102A5C, 0x3357C8, 0x8A7BF0, 0xF3A6D6], [0x0F1720, 0x2B4152, 0x6D8C93, 0xD9D3BE]]
    var body: some View {
        let c = Self.looks[Stage.shared.hue % Self.looks.count].map { Color(hex: $0) }
        GeometryReader { g in
            ZStack {
                LinearGradient(colors: [c[0], c[1]], startPoint: .top, endPoint: .bottom)
                Ellipse().fill(c[3]).frame(width: g.size.width * 0.9, height: g.size.height * 0.9).position(x: g.size.width * 0.82, y: g.size.height * 1.12).blur(radius: 90)
                Ellipse().fill(c[2]).frame(width: g.size.width * 0.9, height: g.size.height * 0.75).position(x: g.size.width * 0.22, y: g.size.height * 1.08).blur(radius: 100)
                Ellipse().fill(c[1]).frame(width: g.size.width * 0.5, height: g.size.height * 0.4).position(x: g.size.width * 0.5, y: g.size.height * 0.5).blur(radius: 80)
            }
        }
    }
}

struct Caption: View {
    var body: some View {
        Text(Stage.shared.caption).font(.system(size: 21, weight: .semibold)).foregroundStyle(.white).shadow(color: .black.opacity(0.35), radius: 8, y: 2)
            .transaction { $0.animation = nil }.frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 26)
    }
}

struct MenuBar: View {
    var body: some View {
        ZStack(alignment: .top) {
            HStack(spacing: 18) {
                Image(systemName: "apple.logo").font(.system(size: 14)); Text("Finder").bold(); Text("File"); Text("Edit"); Text("View")
                Spacer()
                Image(systemName: "wifi"); Image(systemName: "battery.75percent"); Text("9:41")
            }
            .font(.system(size: 13)).foregroundStyle(.white.opacity(0.92)).padding(.horizontal, 18).frame(height: 38)
            // The camera housing, which is there whether or not the app draws anything.
            UnevenRoundedRectangle(bottomLeadingRadius: 11, bottomTrailingRadius: 11, style: .continuous).fill(.black).frame(width: 200, height: 37)
        }
    }
}

struct Pointer: View {
    var body: some View {
        let s = Stage.shared
        GeometryReader { _ in
            Image(nsImage: NSCursor.arrow.image).scaleEffect(s.pressed ? 1.25 : 1.5, anchor: .topLeading)
                .animation(.easeOut(duration: 0.1), value: s.pressed).offset(x: s.cursor.x - 4, y: s.cursor.y - 4)
        }
    }
}

struct Scene: View {
    var body: some View {
        let s = Stage.shared
        ZStack(alignment: .top) {
            Backdrop()
            MenuBar()
            IslandRoot()
            Caption()
            if s.seen { Pointer() }
        }
        .environment(\.colorScheme, .dark)
    }
}

@MainActor final class Camera {
    let size: CGSize, axis: Double, top: Double, window: NSWindow, grab: Grab   // the notch is at axis, top
    var events: [(Double, @MainActor () -> Void)] = [], path: [(Double, CGPoint)] = [], frames: [(Double, CGImage)] = []
    init(_ size: CGSize, axis: Double? = nil, top: Double = 0, view: AnyView = AnyView(Scene())) {
        self.size = size; self.axis = axis ?? size.width / 2; self.top = top
        grab = unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"), to: Grab.self)
        window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -6000, y: -6000), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        window.orderFrontRegardless()
    }
    func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
    func at(_ t: Double, _ run: @escaping @MainActor () -> Void) { events.append((t, run)) }
    func move(_ t: Double, _ x: Double, _ y: Double) { path.append((t, CGPoint(x: axis + x, y: top + y))) }
    func click(_ t: Double, _ run: @escaping @MainActor () -> Void) { at(t - 0.08) { Stage.shared.pressed = true }; at(t, run); at(t + 0.1) { Stage.shared.pressed = false } }
    func spot(_ t: Double) -> CGPoint {
        guard let i = path.firstIndex(where: { $0.0 > t }) else { return path.last!.1 }
        guard i > 0 else { return path[0].1 }
        let a = path[i - 1], b = path[i], x = (t - a.0) / (b.0 - a.0), k = x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
        return CGPoint(x: a.1.x + (b.1.x - a.1.x) * k, y: a.1.y + (b.1.y - a.1.y) * k)
    }
    /// What the app's own pointer tracking does, without a real pointer.
    func point(_ at: CGPoint, shaking: Bool) {
        let p = CGPoint(x: at.x, y: at.y - top)
        let m = IslandModel.shared, dx = p.x - axis, w = m.targetSize
        Stage.shared.cursor = at
        if m.mode == .expanded, m.theme == .lens, m.native, (50...160).contains(p.y) {   // hover, by hand
            let n = m.tabs.count, step = min(108, 516 / Double(n)), i = Int((dx / step + Double(n - 1) / 2).rounded())
            if m.tabs.indices.contains(i), ThemeState.shared.over != m.tabs[i] { ThemeState.shared.over = m.tabs[i]; if m.theme.draws(m.tabs[i]) { m.tab = m.tabs[i] } }
        }
        if m.mode == .expanded { ThemeState.shared.moved(abs(dx) < w.width / 2 && p.y < w.height ? CGPoint(x: dx, y: p.y) : nil); return }
        let inside = abs(dx) < (EyesModel.shared.out ? 160 : 105) && p.y < (EyesModel.shared.out ? 110 : 38)
        if m.hovering != inside { m.hovering = inside }
        guard inside else { EyesModel.shared.hide(); return }
        let e = m.theme == .classic ? CGPoint(x: 0, y: 48) : CGPoint(x: m.theme.glanceEyes.x, y: m.theme.glanceEyes.y + 38), x = dx - e.x, y = p.y - e.y, reach = hypot(x, y) + 36
        EyesModel.shared.pose(look: CGPoint(x: x / reach, y: y / reach), dizzy: shaking)
    }
    var shaking: (Double) -> Bool = { _ in false }
    func shoot() -> CGImage? { grab(.null, 1 << 3, UInt32(window.windowNumber), 1 << 0)?.takeRetainedValue() }
    func roll(_ length: Double, fps: Double = 25) {
        point(spot(0), shaking: false); wait(0.8); events.sort { $0.0 < $1.0 }
        let start = Date(); var next = 0, n = 0.0
        while true {
            let t = Date().timeIntervalSince(start); if t >= length { break }
            while next < events.count, events[next].0 <= t { events[next].1(); next += 1 }
            point(spot(t), shaking: shaking(t))
            if let i = shoot() { frames.append((Date().timeIntervalSince(start), i)) }
            n = max(n + 1, (Date().timeIntervalSince(start) * fps).rounded(.down)); wait(max(0.002, n / fps - Date().timeIntervalSince(start)))
        }
    }
    func save(_ dir: String, length: Double) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        var list = ""
        for (i, f) in frames.enumerated() {
            let name = String(format: "%04d.png", i)
            try! NSBitmapImageRep(cgImage: f.1).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: dir + "/" + name))
            let end = i + 1 < frames.count ? frames[i + 1].0 : length
            list += "\(name) \(max(10, Int((end - f.0) * 1000)))\n"
        }
        try! list.write(toFile: dir + "/frames.txt", atomically: true, encoding: .utf8)
        print(dir, frames.count, "frames", frames.first.map { "\($0.1.width)×\($0.1.height)" } ?? "")
    }
}

MainActor.assumeIsolated {
    let out = CommandLine.arguments[1], what = CommandLine.arguments[2]
    NSApplication.shared.setActivationPolicy(.prohibited)
    let tmp = NSTemporaryDirectory() + "pictures-\(getpid())"; try? FileManager.default.createDirectory(atPath: tmp + "/clips", withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    P.supportRoot = URL(fileURLWithPath: tmp + "/support"); ClipboardModel.testFolder = URL(fileURLWithPath: tmp + "/clips")
    let theme = IslandTheme(rawValue: what) ?? .classic
    P.defaults.setVolatileDomain(["tips": false, "haptics": false, "eyes": true, "linkShow": "glow", "islandTheme": theme.rawValue], forName: UserDefaults.argumentDomain)
    DebugFlags.solidGlass = true
    let m = IslandModel.shared, media = MediaModel.shared, cal = CalendarModel.shared, now = Date()
    m.geometry = IslandGeometry(hasNotch: true, notchWidth: 200, barHeight: 38); m.setTheme(theme); m.refreshTabs(); m.tab = .media

    func clip(_ k: ClipItem.Kind, _ s: String, _ h: Double) -> ClipItem { var c = ClipItem(kind: k, text: s); c.date = now.addingTimeInterval(-h * 3600); return c }
    ClipboardModel.shared.items = [clip(.text, "Dinner at 8, the place by the harbour", 0.1), clip(.link, "https://kdeconnect.kde.org", 0.7), clip(.color, "#FF8A5C", 1.1), clip(.text, "git push origin main", 1.6)]
    let art = NSImage(size: NSSize(width: 300, height: 300), flipped: false) { r in
        NSGradient(colors: [NSColor(red: 1, green: 0.62, blue: 0.38, alpha: 1), NSColor(red: 0.85, green: 0.3, blue: 0.5, alpha: 1), NSColor(red: 0.22, green: 0.18, blue: 0.5, alpha: 1)])!.draw(in: r, angle: 90)
        NSColor(red: 1, green: 0.93, blue: 0.8, alpha: 1).setFill(); NSBezierPath(ovalIn: CGRect(x: 85, y: 105, width: 130, height: 130)).fill()
        NSColor(red: 0.2, green: 0.13, blue: 0.4, alpha: 0.92).setFill(); NSBezierPath(rect: CGRect(x: 0, y: 0, width: 300, height: 110)).fill()
        NSColor(red: 1, green: 0.75, blue: 0.55, alpha: 0.75).setFill()
        for (i, w) in [110.0, 78, 46].enumerated() { NSBezierPath(roundedRect: CGRect(x: 150 - w / 2, y: 82 - Double(i) * 24, width: w, height: 7), xRadius: 3.5, yRadius: 3.5).fill() }
        return true
    }
    media.active = true; media.playing = true; media.title = "Paper Lanterns"; media.artist = "Night Ferry"; media.duration = 244; media.elapsedBase = 95; media.artwork = art; media.appName = "Music"; media.trackKey = "k"
    media.accent = Color(red: 1, green: 0.6, blue: 0.45); media.accentNS = NSColor(red: 1, green: 0.6, blue: 0.45, alpha: 1)
    SongLog.shared.heard("Slow Tide", "Harbour Lights", key: "a", at: now.addingTimeInterval(-3000)); SongLog.shared.heard("Paper Lanterns", "Night Ferry", key: "k")
    cal.connected = true; cal.title = "Design review"; cal.start = now.addingTimeInterval(24 * 60 + 20); cal.end = now.addingTimeInterval(84 * 60); cal.location = "Room 4"; cal.joinURL = URL(string: "https://meet.google.com/abc")
    cal.today = [.init(title: "Design review", start: cal.start!, end: cal.end!, location: "Room 4", joinURL: cal.joinURL)]
    LinkModel.shared.demo([.init(id: "p", name: "Pixel 9", type: "phone", pairing: .paired, online: true, battery: 64, charging: false, accepts: [])])

    @MainActor func open() { m.mode = .expanded; if m.theme == .line { LineModel.shared.refresh() } }
    @MainActor func close() { m.mode = .compact; m.hovering = false; m.themed(); ThemeState.shared.closed() }

    if what.hasPrefix("android-") { phoneClip(what, out: out, open: open, close: close); return }

    if what == "stills" {
        let c = Camera(CGSize(width: 720, height: 330)), s = Stage.shared; s.seen = false
        let files = ["Holiday.heic", "Invoice.pdf", "Notes.md"].map { URL(fileURLWithPath: tmp + "/" + $0) }
        for f in files { try? Data("demo".utf8).write(to: f) }
        Activities.shared.files = files
        LinkModel.shared.demo([.init(id: "p", name: "Pixel 9", type: "phone", pairing: .paired, online: true, battery: 64, charging: false, accepts: []),
                               .init(id: "l", name: "Studio PC", type: "desktop", pairing: .paired, online: true, battery: nil, charging: false, accepts: []),
                               .init(id: "m", name: "MacBook Air", type: "laptop", pairing: .paired, online: true, battery: 88, charging: true, accepts: [])])
        m.mode = .expanded
        for (i, t) in [IslandTab.media, .clips, .link, .today, .focus, .shelf].enumerated() {
            s.hue = i; m.tab = t; c.wait(0.9)
            if let img = c.shoot() { try! NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out + "/\(t.rawValue).png")); print(t.rawValue, img.width, img.height) }
        }
        return
    }

    let hero = what == "hero", c = Camera(hero ? CGSize(width: 960, height: 440) : CGSize(width: 760, height: 370)), s = Stage.shared
    var length = 7.0
    let hour = Day.hour(now), arc = DayArc.around(hour, Day.moments(now).flatMap { [$0.hour, $0.end] }, cy: 0)
    @MainActor func sun(_ keys: [(Double, Double)]) {   // drags it, pointer and all
        for k in keys { let q = arc.point(k.1); c.move(k.0, q.x - 320, 38 + 144 + q.y) }
        for i in 0..<Int((keys.last!.0 - keys[0].0) / 0.04) { let t = keys[0].0 + Double(i) * 0.04; c.at(t) {
            let j = keys.firstIndex { $0.0 > t } ?? keys.count - 1, a = keys[j - 1], b = keys[j], x = min(1, (t - a.0) / (b.0 - a.0)), k = x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
            ThemeState.shared.hour = a.1 + (b.1 - a.1) * k } }
    }
    if !hero {
        s.hue = IslandTheme.allCases.firstIndex(of: theme)!
        // In from the side, a look round, a click.
        c.move(0, 300, 330); c.move(0.25, 300, 330); c.move(0.95, 50, 26); c.move(1.35, -60, 30); c.move(1.9, 10, 60); c.click(2.1) { open() }
        c.at(length - 0.75) { close() }
        @MainActor func leave(_ from: Double) { c.move(from, c.path.last!.1.x - c.axis, c.path.last!.1.y); c.move(length - 0.6, 300, 330) }
        @MainActor func pick(_ t: Double, _ tab: IslandTab) { c.click(t) { m.pick(tab) } }
        switch theme {
        case .classic: c.move(2.6, 10, 60); c.move(3.0, -117, 58); c.click(3.15) { m.select(.clips) }; c.move(3.8, -117, 58); c.move(4.05, -72, 58); c.click(4.2) { m.select(.today) }; c.move(4.8, -72, 58); c.move(5.05, -44, 58); c.click(5.2) { m.select(.focus) }; leave(5.8)
        case .daylight:
            length = 8; c.events.removeAll { $0.0 > 6 }; c.at(length - 0.75) { close() }
            sun([(3.0, hour), (4.0, hour - 0.75), (4.5, hour - 0.75), (5.6, 18.6), (6.0, 19.0), (6.7, 19.3)])
            leave(6.9)
        case .dial: c.move(2.9, -190, 110); for (i, t) in [IslandTab.clips, .link, .today, .focus].enumerated() { let at = 3.1 + Double(i) * 0.75; c.at(at) { m.select(t) }; c.move(at, -178 + Double(i % 2) * 14, 104 + Double(i) * 12) }; leave(5.9)
        case .lens: length = 7.4; c.events.removeAll { $0.0 > 6 }; c.at(length - 0.75) { close() }; c.move(2.8, -200, 104); c.move(6.0, 215, 104); leave(6.2)
        case .cards: c.move(2.8, -120, 120); c.move(3.4, 130, 180); pick(3.6, .clips); c.move(4.3, -100, 170); pick(4.5, .link); c.move(5.2, 110, 130); pick(5.35, .today); leave(5.9)
        case .face: c.move(2.8, -150, 150); pick(3.1, .clips); c.move(3.9, 160, 170); pick(4.1, .link); c.move(4.8, -120, 210); pick(5.0, .today); leave(5.8)
        case .ribbon: c.move(2.9, -150, 130); c.click(3.1) { ThemeState.shared.grown = .media }; c.move(3.9, 20, 130); c.click(4.1) { m.tab = .clips; ThemeState.shared.grown = .clips }; c.move(4.9, 230, 130); c.click(5.1) { m.tab = .today; ThemeState.shared.grown = .today }; leave(5.8)
        case .line:
            c.move(2.8, 180, 260); let q = "focus 40"; for i in 1...q.count { c.at(2.8 + Double(i) * 0.13) { LineModel.shared.query = String(q.prefix(i)) } }
            c.at(4.9) { LineModel.shared.query = "" }; let r = "pix"; for i in 1...r.count { c.at(4.95 + Double(i) * 0.13) { LineModel.shared.query = String(r.prefix(i)) } }; leave(6.0)
        }
    } else {
                c.move(0, 330, 380); c.move(0.4, 330, 380); c.move(1.2, 60, 30); c.move(1.7, -80, 26); c.move(2.2, 80, 60)
        for i in 0..<7 { c.move(2.45 + Double(i) * 0.09, i % 2 == 0 ? -40 : 40, 34) }
        c.shaking = { $0 > 2.8 && $0 < 3.9 }
        c.move(3.2, 0, 60); c.move(4.0, 0, 62); c.click(4.2) { open(); s.caption = "Classic" }
        let show: [(IslandTheme, Double)] = [(.daylight, 2.2), (.dial, 1.8), (.lens, 2.2), (.cards, 2), (.face, 1.7), (.ribbon, 1.8), (.line, 2)]
        var t = 5.6
        for (x, d) in show {
            c.at(t) { s.caption = x.title; m.setTheme(x); m.tab = .media; if x == .line { LineModel.shared.refresh() } }
            switch x {
            case .daylight: sun([(t + 0.45, hour), (t + 1.6, 18.7), (t + d - 0.1, 19)])
            case .dial: c.move(t + 0.4, -178, 108); c.at(t + 0.7) { m.select(.link) }; c.at(t + 1.1) { m.select(.focus) }; c.move(t + 1.2, -160, 150)
            case .lens: c.move(t + 0.35, -215, 104); c.move(t + d - 0.15, 150, 104)
            case .cards: c.move(t + 0.4, -90, 130); c.move(t + 0.9, 90, 170); c.click(t + 1) { m.select(.clips) }; c.move(t + d, 40, 150)
            case .face: c.move(t + 0.5, 180, 160); c.click(t + 0.7) { m.select(.clips) }; c.move(t + d, -120, 190)
            case .ribbon: c.move(t + 0.5, -120, 130); c.click(t + 0.6) { ThemeState.shared.grown = .media }; c.move(t + d, 60, 150)
            default: c.move(t + 0.4, 190, 270); let q = "focus 40"; for n in 1...q.count { c.at(t + 0.4 + Double(n) * 0.12) { LineModel.shared.query = String(q.prefix(n)) } }
            }
            t += d
        }
        length = t + 3.4
        c.move(t, 120, 200); c.at(t) { s.caption = ""; close() }; c.move(t + 0.7, 330, 380)
        c.at(t + 0.5) { m.setTheme(.classic) }
        c.at(t + 0.75) { s.caption = "Something arrived from your phone"; LinkGlow.shared.flash() }
        c.at(length - 0.4) { s.caption = "" }
    }
    c.roll(length); c.save(out + "/" + what, length: length)
}
exit(0)
