// Dial: a machined knob, like the one on good audio gear. Turn it, scroll, or click a name.

import SwiftUI

struct DialStage: View {
    static let cream = Color(hex: 0xF4EEE2), sand = Color(hex: 0xB8AFA0)
    private static let knob: CGFloat = 134
    @State private var free: Double?
    @State private var held: (from: Double, base: Double)?

    @MainActor static var tabs: [IslandTab] { IslandModel.shared.tabs.filter { IslandTheme.dial.draws($0) } }
    /// The knob's angle for each place, even both sides of the top.
    nonisolated static func spot(_ i: Int, of n: Int) -> Double { n < 2 ? 0 : (Double(i) / Double(n - 1) - 0.5) * min(224, Double(n - 1) * 56) }
    nonisolated static func nearest(_ angle: Double, of n: Int) -> Int { (0..<max(1, n)).min { abs(spot($0, of: n) - angle) < abs(spot($1, of: n) - angle) } ?? 0 }
    @MainActor static func step(_ d: Int) {
        let t = tabs
        guard let i = t.firstIndex(of: IslandModel.shared.tab), t.indices.contains(i + d) else { return }
        IslandModel.shared.select(t[i + d]); haptic()
    }

    var body: some View {
        let model = IslandModel.shared, bar = model.geometry.barHeight, size = IslandTheme.dial.size(bar: bar)
        let tabs = Self.tabs, at = tabs.firstIndex(of: model.tab) ?? 0, mid = CGPoint(x: 120, y: bar + 110)
        ZStack(alignment: .topLeading) {
            DialRing(tab: model.tab, radius: 80, length: 9, count: 55, width: 2).frame(width: 200, height: 200).position(mid).allowsHitTesting(false)
            Knob(size: Self.knob, mark: 4, angle: free ?? Self.spot(at, of: tabs.count), sheen: Double(ThemeState.shared.pointer?.x ?? 0) * 0.12)
                .animation(free == nil ? Motion.pick(.spring(response: 0.4, dampingFraction: 0.62)) : nil, value: free ?? Self.spot(at, of: tabs.count))
                .contentShape(Circle().inset(by: -14))
                .gesture(DragGesture(minimumDistance: 0).onChanged { turn($0, tabs, at) }.onEnded { _ in held = nil; free = nil })
                .position(mid)
                .accessibilityElement().accessibilityLabel("Dial").accessibilityValue(model.tab.title)
                .accessibilityAdjustableAction { Self.step($0 == .increment ? 1 : -1) }
            DialPage(tab: model.tab).frame(width: 324, height: 148).position(x: 250 + 162, y: bar + 14 + 74)
            HStack(spacing: 0) {
                ForEach(tabs) { t in
                    Button { model.select(t) } label: {
                        Text(t.short).font(.system(size: 13.5, weight: .medium)).fixedSize().foregroundStyle(t == model.tab ? Self.cream : Color(hex: 0x928A7D)).padding(.vertical, 6)
                    }
                    .buttonStyle(PressStyle(hoverLight: 0.2)).accessibilityAddTraits(t == model.tab ? .isSelected : [])
                    if t != tabs.last { Spacer(minLength: 4) }
                }
            }
            .frame(width: 332).position(x: 250 + 166, y: size.height - 30)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .foregroundStyle(Self.cream)
    }

    private func turn(_ g: DragGesture.Value, _ tabs: [IslandTab], _ at: Int) {
        func angle(_ p: CGPoint) -> Double { atan2(p.y - Self.knob / 2, p.x - Self.knob / 2) * 180 / .pi + 90 }
        let a = angle(g.location)
        guard let h = held else { held = (angle(g.startLocation), Self.spot(at, of: tabs.count)); return }
        let d = (a - h.from + 540).truncatingRemainder(dividingBy: 360) - 180, end = Self.spot(tabs.count - 1, of: tabs.count) + 14
        let t = max(-end, min(end, h.base + d))
        held = (a, t)       // measured from the last point, so it never jumps the long way round
        free = t
        let i = Self.nearest(t, of: tabs.count)
        if tabs.indices.contains(i), tabs[i] != IslandModel.shared.tab { IslandModel.shared.select(tabs[i]); haptic() }
    }
}

/// Ticks round the knob, lit as far as the fact goes: the song, the battery, the time left.
struct DialRing: View {
    var tab: IslandTab
    var radius: CGFloat, length: CGFloat, count: Int, width: CGFloat
    var now: Date?
    var body: some View {
        if tab == .media, MediaModel.shared.active { Ticking { t in ring(MediaModel.shared.duration > 0 ? t / MediaModel.shared.duration : 1) } }
        else { TimelineView(.periodic(from: .now, by: 15)) { ctx in ring(Facts.brief(tab, now: ctx.date).level) } }
    }
    private func ring(_ level: Double) -> some View { DialTicks(level: level, radius: radius, length: length, count: count, width: width).animation(Motion.pick(.spring(response: 0.5, dampingFraction: 0.9)), value: level) }
}

private struct DialTicks: View, Animatable {
    var level: Double
    var radius: CGFloat, length: CGFloat, count: Int, width: CGFloat
    nonisolated var animatableData: Double { get { level } set { level = newValue } }
    var body: some View {
        Canvas { g, s in
            for i in 0..<count {
                let k = Double(i) / Double(count - 1), a = (-135 + 270 * k - 90) * .pi / 180, on = min(1, max(0, (level - k) * Double(count - 1) + 1))
                var p = Path()
                p.move(to: CGPoint(x: s.width / 2 + radius * cos(a), y: s.height / 2 + radius * sin(a)))
                p.addLine(to: CGPoint(x: s.width / 2 + (radius + length) * cos(a), y: s.height / 2 + (radius + length) * sin(a)))
                g.stroke(p, with: .color(Color(hex: 0x45413B)), style: StrokeStyle(lineWidth: width, lineCap: .round))
                if on > 0, level > 0 { g.stroke(p, with: .color(DialStage.cream.opacity(on)), style: StrokeStyle(lineWidth: width, lineCap: .round)) }
            }
        }
    }
}

/// Turned metal: the light stays where it is, and moves a little with the pointer.
struct Knob: View {
    var size: CGFloat, mark: CGFloat
    var angle: Double
    var sheen: Double = 0
    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [Color(hex: 0xF6EEDF), Color(hex: 0x6E6557)], startPoint: UnitPoint(x: 0.35, y: 0), endPoint: UnitPoint(x: 0.6, y: 0.85)))
                .shadow(color: .black.opacity(0.75), radius: size * 0.1, y: size * 0.1).shadow(color: .black.opacity(0.6), radius: 1.5, y: 1.5)
            metal(20 + sheen, 0xEFE4CF, 0xC6B9A2, 0x94897A).padding(max(1.5, size * 0.02))
            Circle().fill(LinearGradient(colors: [Color(hex: 0x8F8472), Color(hex: 0xEFE5D2)], startPoint: .top, endPoint: .bottom)).padding(size * 0.13)
            metal(50 + sheen, 0xE3D8C4, 0xCFC3AE, 0xB3A794).padding(size * 0.14)
            RoundedRectangle(cornerRadius: 2).fill(Color(hex: 0x1B1916)).frame(width: mark, height: size * 0.07).offset(y: -size / 2 + size * 0.07).rotationEffect(.degrees(angle))
        }
        .frame(width: size, height: size)
    }
    private func metal(_ from: Double, _ a: UInt32, _ b: UInt32, _ c: UInt32) -> some View {
        let x = Color(hex: a), y = Color(hex: b), z = Color(hex: c)
        return Circle().fill(AngularGradient(colors: [x, y, z, y, x, y, z, y, x], center: .center, angle: .degrees(from - 90)))
    }
}

private struct DialPage: View {
    let tab: IslandTab
    var body: some View {
        let m = MediaModel.shared
        Group {
            if tab == .media, m.active {
                HStack(spacing: 18) {
                    Button { m.openApp() } label: { ArtworkView(image: m.artwork, appIcon: m.appIcon, size: 84, radius: 8, badge: false).shadow(color: .black.opacity(0.7), radius: 8, y: 6) }.buttonStyle(PressStyle(hoverLight: 0.03)).help("Open \(m.appName)")
                    VStack(alignment: .leading, spacing: 1) {
                        Text(m.displayTitle).font(.system(size: 21, weight: .medium)).tracking(-0.3).lineLimit(1)
                        Ticking { Text(m.displayArtist + (m.duration > 0 ? ", \(Facts.clock(m.duration - $0)) left" : "")).font(.system(size: 14)).foregroundStyle(DialStage.sand).lineLimit(1) }
                        Transport { key, symbol in Image(systemName: symbol).font(.system(size: 14, weight: .bold)).frame(width: key == .play ? 64 : 44, height: 34).background(DialKey(radius: 9)) }.padding(.top, 10)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else if tab == .clips {
                ClipLines(look: .init(font: .system(size: 15, weight: .medium), height: 34, radius: 8, pad: 8, ink: Color(hex: 0xD5CCBC), dim: DialStage.sand, hover: .white.opacity(0.07), lit: DialStage.cream, litInk: Color(hex: 0x1B1916)))
            } else {
                TimelineView(.periodic(from: .now, by: 15)) { ctx in
                    let b = Facts.brief(tab, now: ctx.date)
                    VStack(alignment: .leading, spacing: 0) {
                        if let f = b.figure {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(f).font(.system(size: 62, weight: .light)).tracking(-2.5).monospacedDigit().contentTransition(.numericText())
                                Text(b.unit).font(.system(size: 19)).foregroundStyle(DialStage.sand)
                            }
                            .lineLimit(1)
                        } else { Image(systemName: b.symbol).font(.system(size: 34, weight: .light)).frame(height: 54) }
                        HStack(alignment: .center, spacing: 14) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(b.title).font(.system(size: 15.5, weight: .medium)).lineLimit(1)
                                Text(b.detail).font(.system(size: 13)).foregroundStyle(DialStage.sand).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            ActButton(brief: b) { Text($0).font(.system(size: 14, weight: .semibold)).padding(.horizontal, 16).frame(height: 38).background(DialKey(radius: 10)) }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .id(tab)
        .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: IslandModel.shared.tabForward ? 14 : -14)), removal: .opacity.animation(.easeOut(duration: 0.08))))
    }
}

private struct DialKey: View {
    var radius: CGFloat
    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous).fill(LinearGradient(colors: [Color(hex: 0x2E2D2B), Color(hex: 0x1D1C1B)], startPoint: .top, endPoint: .bottom))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(LinearGradient(colors: [.white.opacity(0.16), .clear], startPoint: .top, endPoint: .center), lineWidth: 1))
            .shadow(color: .black.opacity(0.6), radius: 2.5, y: 2)
    }
}

struct DialGlance: View {
    let now: Date
    var body: some View {
        let h = Facts.headline(now), size = IslandTheme.dial.glance, tabs = DialStage.tabs, at = tabs.firstIndex(of: h.tab) ?? 0
        ZStack {
            DialRing(tab: h.tab, radius: 20, length: 4, count: 25, width: 1.6).frame(width: 52, height: 52)
            Knob(size: 32, mark: 2, angle: DialStage.spot(at, of: tabs.count), sheen: EyesModel.shared.look.x * 30)
                .animation(Motion.pick(.easeOut(duration: 0.2)), value: EyesModel.shared.look.x)
            HStack(spacing: 64) {
                Text(h.title).font(.system(size: 13, weight: .semibold)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                Text(h.detail).font(.system(size: 13)).foregroundStyle(Color(hex: 0xC9C0B0)).lineLimit(1).frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.horizontal, 18)
        }
        .frame(width: size.width, height: size.height).foregroundStyle(DialStage.cream)
    }
}
