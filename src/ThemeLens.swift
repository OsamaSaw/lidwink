// Lens: dark glass over the wallpaper. A glass lens follows the pointer along the icons, enlarges the one
// under it, and says the one thing you'd want to know about it.

import SwiftUI

struct LensStage: View {
    @State private var inRow = false

    var body: some View {
        let model = IslandModel.shared, state = ThemeState.shared, bar = model.geometry.barHeight, size = IslandTheme.lens.size(bar: bar)
        let tabs = model.tabs, picked = state.over.flatMap { tabs.contains($0) ? $0 : nil } ?? model.tab, at = tabs.firstIndex(of: picked) ?? 0
        let step = min(108, 516 / CGFloat(max(1, tabs.count))), side = min(60, step * 0.72), center = { (i: Int) in 300 + (CGFloat(i) - CGFloat(tabs.count - 1) / 2) * step }
        let px = state.pointer.map { $0.x + 300 }, live = inRow && px != nil && !Motion.reduceMotion
        // The lens leans toward the pointer without leaving its icon.
        let lensX = live ? min(size.width - 66, max(66, center(at) + (px! - center(at)) * 0.35)) : center(at)
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: side * 0.57, style: .continuous)
                .fill(RadialGradient(colors: [.white.opacity(0.42), .white.opacity(0.1), .white.opacity(0.18)], center: UnitPoint(x: 0.5, y: -0.1), startRadius: 0, endRadius: side * 2))
                .overlay(RoundedRectangle(cornerRadius: side * 0.57, style: .continuous).strokeBorder(LinearGradient(colors: [.white.opacity(0.85), .white.opacity(0.15), .white.opacity(0.4)], startPoint: .top, endPoint: .bottom), lineWidth: 1.2))
                .shadow(color: .black.opacity(0.3), radius: 13, y: 8)
                .frame(width: side * 1.8, height: side * 1.8).position(x: lensX, y: bar + 66)
                .animation(Motion.pick(.spring(response: 0.3, dampingFraction: 0.68)), value: lensX)
                .allowsHitTesting(false)
            ForEach(Array(tabs.enumerated()), id: \.element) { i, t in
                let far = live ? (px! - center(i)) / (step * 0.68) : 0
                Button { model.showAll(t) } label: { LensBead(tab: t, side: side) }
                    .buttonStyle(PressStyle(hoverLight: 0))
                    .scaleEffect(live ? 0.86 + 0.44 * exp(-far * far) : t == picked ? 1.3 : 0.86)
                    .animation(Motion.pick(.spring(response: 0.24, dampingFraction: 0.7)), value: live ? far : t == picked ? 1 : -1)
                    .onHover { if $0 { pick(t) } }
                    // The ones beside it make room.
                    .position(x: center(i) + (i == at ? 0 : (i < at ? -1 : 1) * max(0, 96 - step) * 0.55), y: bar + 66)
                    .accessibilityLabel(t.title).accessibilityHint("Opens the whole page")
            }
            LensCaption(tab: picked).frame(width: size.width - 24, height: 72).position(x: size.width / 2, y: size.height - 48)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .foregroundStyle(.white)
        .onChange(of: state.pointer) { _, p in let on = p.map { $0.y > bar + 6 && $0.y < bar + 128 } ?? false; if on != inRow { inRow = on } }
    }

    private func pick(_ t: IslandTab) {
        guard ThemeState.shared.over != t else { return }
        haptic()
        ThemeState.shared.over = t
        if IslandTheme.lens.draws(t) { IslandModel.shared.tab = t }
    }
}

private struct LensBead: View {
    let tab: IslandTab
    let side: CGFloat
    var body: some View {
        let m = MediaModel.shared
        if tab == .media, m.active, m.artwork != nil { ArtworkView(image: m.artwork, appIcon: m.appIcon, size: side, radius: side * 0.27, badge: false) }
        else {
            Image(systemName: tab.symbol).symbolRenderingMode(.monochrome).font(.system(size: side * 0.42, weight: .semibold)).foregroundStyle(Color(hex: 0x23304D))
                .frame(width: side, height: side).background(RoundedRectangle(cornerRadius: side * 0.27, style: .continuous).fill(LinearGradient(colors: [.white, Color(hex: 0xE4E8F0)], startPoint: .top, endPoint: .bottom)))
        }
    }
}

private struct LensCaption: View {
    let tab: IslandTab
    var body: some View {
        let m = MediaModel.shared
        TimelineView(.periodic(from: .now, by: 15)) { ctx in
            let b = Facts.brief(tab, now: ctx.date)
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title(b)).font(.system(size: 17, weight: .semibold)).tracking(-0.2).lineLimit(1)
                    Group {
                        if tab == .media, m.active, m.duration > 0 { Ticking { Text("\(m.displayArtist), \(Facts.clock(m.duration - $0)) left") } } else { Text(detail(b)) }
                    }
                    .font(.system(size: 13.5)).foregroundStyle(Color(hex: 0xE3E7F0)).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if tab == .media, m.active {
                    Transport(spacing: 6) { key, symbol in Image(systemName: symbol).font(.system(size: key == .play ? 17 : 14, weight: .bold)).frame(width: key == .play ? 60 : 44, height: 44).background(GlassKey()) }
                } else {
                    ActButton(brief: b) { Text($0).font(.system(size: 14.5, weight: .semibold)).padding(.horizontal, 20).frame(height: 44).background(GlassKey()) }
                }
            }
            .padding(.leading, 20).padding(.trailing, 14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color(hex: 0x080C18).opacity(0.62))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(LinearGradient(colors: [.white.opacity(0.2), .clear], startPoint: .top, endPoint: .center), lineWidth: 1)))
    }
    private func title(_ b: Brief) -> String {
        guard tab == .today, let s = CalendarModel.shared.start, CalendarModel.shared.title != nil, LiveCenter.shared.activities.isEmpty, !LiveCenter.shared.alarmRinging else { return b.title }
        return "\(b.title) \(Facts.until(s, Date()))"
    }
    private func detail(_ b: Brief) -> String {
        if tab == .link, let f = b.figure, b.unit == "%", LinkModel.shared.transfers.isEmpty { return "\(b.detail), \(f)% battery" }
        if tab == .focus, let f = b.figure, Activities.shared.hasTimer { return "\(f) left. \(b.detail)" }
        return b.detail
    }
}

private struct GlassKey: View {
    var body: some View {
        Capsule().fill(.white.opacity(0.16))
            .overlay(Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.6), .white.opacity(0.1), .white.opacity(0.16)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .shadow(color: .black.opacity(0.22), radius: 8, y: 5)
    }
}

/// The panel: real glass, black at the top so it melts into the notch, and dark enough to read on any wallpaper.
struct LensGlass: View {
    var shape: IslandShape
    var bar: CGFloat
    /// A full page has small text all over it, so it gets a darker pane.
    var strong: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var body: some View {
        ZStack {
            if reduceTransparency || DebugFlags.solidGlass { shape.fill(Color(hex: 0x1B2236)) }
            else if #available(macOS 26, *) { Color.clear.glassEffect(.clear, in: shape) }
            else { shape.fill(.ultraThinMaterial) }
            GeometryReader { geo in
                let h = max(1, geo.size.height)
                shape.fill(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: min(1, max(0, (bar - 6) / h))),
                                                  .init(color: Color(hex: 0x060914).opacity(strong ? 0.86 : 0.74), location: min(1, (bar + 20) / h)), .init(color: Color(hex: 0x0E1224).opacity(strong ? 0.8 : 0.36), location: 1)],
                                          startPoint: .top, endPoint: .bottom))
            }
        }
    }
}

struct LensRim: View {
    var shape: IslandShape
    var body: some View {
        shape.stroke(LinearGradient(stops: [.init(color: .clear, location: 0.1), .init(color: .white.opacity(0.14), location: 0.45), .init(color: .white.opacity(0.42), location: 1)], startPoint: .top, endPoint: .bottom), lineWidth: 1.2)
    }
}

struct LensGlance: View {
    let now: Date
    var body: some View {
        let h = Facts.headline(now), m = MediaModel.shared, size = IslandTheme.lens.glance, song = m.active && m.playing
        HStack(spacing: 10) {
            LensBead(tab: song ? .media : h.tab, side: 36)
            VStack(alignment: .leading, spacing: 0) {
                Text(song ? m.displayTitle : h.title).font(.system(size: 13.5, weight: .semibold))
                Text(song ? (h.tab == .media ? h.detail : "\(h.title) \(h.detail)") : h.detail).font(.system(size: 12.5))
            }
            .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            if song { Waveform(playing: true, color: .white).frame(width: 18, height: 15) }
        }
        .padding(.leading, 10).padding(.trailing, 16).padding(.top, 6).padding(.bottom, 10)
        .frame(width: size.width, height: size.height).foregroundStyle(.white)
    }
}
