// Ribbon: everything side by side in blocks of colour. Click one and it grows; the rest step back.

import SwiftUI

struct RibbonStage: View {
    static let ink = Color(hex: 0x0A0A0A)
    static func color(_ t: IslandTab) -> Color {
        switch t {
        case .media: return Color(hex: 0xFF9A5C)
        case .clips: return Color(hex: 0xFFE27A)
        case .today: return Color(hex: 0xC9B8FF)
        default: return Color(hex: 0x96E5C4)
        }
    }
    private static let width: CGFloat = 720, gap: CGFloat = 6, side: CGFloat = 62

    var body: some View {
        let model = IslandModel.shared, state = ThemeState.shared, bar = model.geometry.barHeight
        let tabs = model.tabs.filter { model.theme.draws($0) }
        let grown = state.grown.flatMap { tabs.contains($0) ? $0 : nil }
        let weights = tabs.map { t in grown == nil ? (t == .media || t == .clips ? 2.0 : 1.2) : t == grown ? 5 : 1 }
        let room = Self.width - 20 - Self.side - Self.gap * CGFloat(tabs.count), total = weights.reduce(0, +)
        HStack(spacing: Self.gap) {
            EyePair(size: CGSize(width: 21, height: 25), pupil: 5.5, gap: 6, look: state.look(from: CGPoint(x: -Self.width / 2 + 41, y: bar + 60), rest: CGPoint(x: 0.85, y: 0.1)))
            .frame(width: Self.side)
            ForEach(Array(tabs.enumerated()), id: \.element) { i, t in
                RibbonPanel(tab: t, size: grown == nil ? .wide : t == grown ? .grown : .narrow)
                    .frame(width: max(40, room * weights[i] / total)).frame(maxHeight: .infinity)
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Self.color(t)))
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
        }
        .padding(.top, bar + 4).padding([.horizontal, .bottom], 10)
        .frame(width: Self.width)
        .foregroundStyle(Self.ink)
        .animation(Motion.pick(.spring(response: 0.38, dampingFraction: 0.78)), value: grown)
    }
}

private struct RibbonPanel: View {
    enum Size { case wide, narrow, grown }
    let tab: IslandTab
    let size: Size
    @State private var hover = false

    var body: some View {
        if size == .grown { grown.transition(.opacity) }
        else {
            Button {
                IslandModel.shared.tab = tab
                ThemeState.shared.grown = tab
                haptic()
            } label: { closed.padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).background(Color.white.opacity(hover ? 0.18 : 0)) }
                .buttonStyle(PressStyle(hoverLight: 0)).onHover { hover = $0 }.accessibilityLabel(tab.title).transition(.opacity)
        }
    }

    private func big(_ s: String) -> some View {
        Text(s).font(.system(size: s.count > 3 ? 27 : 38, weight: .heavy).width(.condensed)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).contentTransition(.numericText())
    }

    @ViewBuilder private var closed: some View {
        let m = MediaModel.shared, wide = size == .wide
        TimelineView(.periodic(from: .now, by: 20)) { ctx in
            let b = Facts.brief(tab, now: ctx.date)
            VStack(alignment: .leading, spacing: 2) {
                if tab == .media, m.active { ArtworkView(image: m.artwork, appIcon: m.appIcon, size: 44, radius: 8, badge: false) }
                else if let f = b.figure { big(f) }
                else { Image(systemName: b.symbol).font(.system(size: 26, weight: .bold)).frame(height: 40) }
                Spacer(minLength: 0)
                if tab == .media {
                    if wide {
                        Text(b.title).font(.system(size: 20, weight: .bold).width(.condensed)).lineLimit(2)
                        if m.active { Ticking { Text("\(b.detail)" + (m.duration > 0 ? ", \(Facts.clock(m.duration - $0)) left" : "")).font(.system(size: 13)).lineLimit(1) } }
                    }
                } else if b.figure == nil {
                    if wide { Text(b.title).font(.system(size: 13.5, weight: .bold)).lineLimit(3) }
                } else {
                    Text(unit(b, wide)).font(.system(size: 13.5, weight: .bold)).lineLimit(1)
                    if wide { Text(b.title).font(.system(size: 13.5)).lineLimit(1) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    private func unit(_ b: Brief, _ wide: Bool) -> String {
        guard wide else { return tab == .clips ? "" : b.unit.count > 5 ? String(b.unit.prefix(3)) : b.unit }
        switch tab {
        case .clips: return b.unit + ", newest first"
        case .link: return "percent left"
        case .today where ["min", "hour", "hours", "day", "days"].contains(b.unit): return (b.unit == "min" ? "minutes" : b.unit) + " to"
        default: return b.unit
        }
    }

    @ViewBuilder private var grown: some View {
        let m = MediaModel.shared
        if tab == .media, m.active {
            HStack(spacing: 16) {
                Button { m.openApp() } label: { ArtworkView(image: m.artwork, appIcon: m.appIcon, size: 124, radius: 10, badge: false) }.buttonStyle(PressStyle(hoverLight: 0.03)).help("Open \(m.appName)")
                VStack(alignment: .leading, spacing: 0) {
                    Text(m.displayTitle).font(.system(size: 22, weight: .bold).width(.condensed)).lineLimit(2)
                    Text(m.displayArtist).font(.system(size: 13.5)).lineLimit(1)
                    Spacer(minLength: 4)
                    Transport { key, symbol in
                        if key == .play { Image(systemName: symbol).font(.system(size: 17, weight: .bold)).foregroundStyle(.white).frame(width: 58, height: 38).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(RibbonStage.ink)) }
                        else { Image(systemName: symbol).font(.system(size: 16, weight: .bold)).frame(width: 38, height: 38) }
                    }
                    Spacer(minLength: 4)
                    SongBar(height: 4, radius: 0, track: .black.opacity(0.22), fill: RibbonStage.ink)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(14)
        } else if tab == .clips {
            ClipLines(look: .init(font: .system(size: 13.5, weight: .semibold), height: 34, radius: 12, pad: 12, ink: RibbonStage.ink, dim: RibbonStage.ink.opacity(0.7), hover: .black.opacity(0.08), lit: RibbonStage.ink, litInk: .white)).padding(8)
        } else {
            TimelineView(.periodic(from: .now, by: 15)) { ctx in
                let b = Facts.brief(tab, now: ctx.date)
                VStack(alignment: .leading, spacing: 0) {
                    if let f = b.figure { Text(f + (b.unit == "%" ? "%" : " " + b.unit)).font(.system(size: 54, weight: .heavy).width(.condensed)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5) }
                    else { Text(b.title).font(.system(size: 26, weight: .bold).width(.condensed)).lineLimit(2) }
                    Spacer(minLength: 4)
                    HStack(alignment: .bottom, spacing: 8) {
                        VStack(alignment: .leading, spacing: 0) {
                            if b.figure != nil { Text(b.title).fontWeight(.bold).lineLimit(1) }
                            Text(b.detail).lineLimit(2)
                        }
                        .font(.system(size: 13.5)).frame(maxWidth: .infinity, alignment: .leading)
                        if tab == .link, let p = LinkModel.shared.ready.first {
                            Button { Facts.sendFiles(to: p) } label: { key("Send a file", filled: false) }.buttonStyle(PressStyle(hoverLight: 0))
                        }
                        ActButton(brief: b) { key($0, filled: true) }
                    }
                }
                .padding(.horizontal, 18).padding(.vertical, 14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
    }
    private func key(_ s: String, filled: Bool) -> some View {
        Text(s).font(.system(size: 13.5, weight: .bold)).lineLimit(1).fixedSize().foregroundStyle(filled ? .white : RibbonStage.ink).padding(.horizontal, 14).frame(height: 38)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(filled ? RibbonStage.ink : .clear))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(RibbonStage.ink, lineWidth: filled ? 0 : 2))
    }
}

/// The ribbon rolled up: one chip per block. Clicking a chip opens it already grown.
struct RibbonGlance: View {
    let now: Date
    var body: some View {
        let size = IslandTheme.ribbon.glance, model = IslandModel.shared, m = MediaModel.shared
        HStack(spacing: 4) {
            EyePair(size: CGSize(width: 18, height: 21), pupil: 5, gap: 5, look: EyesModel.shared.look).padding(.trailing, 6)
            ForEach(model.tabs.filter { IslandTheme.ribbon.draws($0) && ($0 != .media || (m.active && m.playing)) }) { t in
                Button { IslandController.shared?.open(t) } label: {
                    Text(word(t)).font(.system(size: 14, weight: .bold).width(.condensed)).lineLimit(1).foregroundStyle(RibbonStage.ink).padding(.horizontal, 8)
                        .frame(maxWidth: .infinity).frame(height: 30).background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(RibbonStage.color(t)))
                }
                .buttonStyle(PressStyle()).frame(width: t == .media ? 132 : nil)
            }
        }
        .padding(.leading, 12).padding(.trailing, 7).padding(.top, 6).padding(.bottom, 8)
        .frame(width: size.width, height: size.height)
    }
    private func word(_ t: IslandTab) -> String {
        let b = Facts.brief(t, now: now)
        switch t {
        case .media: return b.title
        case .today: return CalendarModel.shared.title == nil && LiveCenter.shared.activities.isEmpty ? (b.figure.map { "\(b.unit.prefix(3)) \($0)" } ?? b.title) : [b.figure ?? b.title, b.unit].joined(separator: " ")
        case .link: return b.figure.map { $0 + "%" } ?? "Nearby"
        default: return b.figure.map { "\($0) \(b.unit)" } ?? "Clipboard"
        }
    }
}
