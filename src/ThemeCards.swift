// Cards: they sit in the notch like in a wallet. Point at it and their edges peek out; click and they fan
// out. The front one leans toward the pointer and catches the light.

import SwiftUI

private extension IslandTab {
    var paper: (back: Color, ink: Color) {
        switch self {
        case .media: return (Color(hex: 0x24345F), .white)
        case .clips: return (Color(hex: 0xE9ECF1), Color(hex: 0x151A24))
        case .today: return (Color(hex: 0x5B1E2C), Color(hex: 0xFFF1EC))
        default: return (Color(hex: 0x1C4438), Color(hex: 0xEFFBF5))
        }
    }
}

struct CardsStage: View {
    var body: some View {
        let model = IslandModel.shared, bar = model.geometry.barHeight, size = IslandTheme.cards.size(bar: bar)
        let tabs = model.tabs.filter { IslandTheme.cards.draws($0) }, front = tabs.firstIndex(of: model.tab) ?? 0
        let p = Motion.reduceMotion ? nil : ThemeState.shared.pointer
        let tilt = p.map { CGPoint(x: max(-1, min(1, $0.x / 220)), y: max(-1, min(1, ($0.y - bar - 108) / 110))) } ?? .zero
        ZStack {
            ForEach(Array(tabs.enumerated()), id: \.element) { i, t in
                // Round and round, so there's always a card on either side.
                let n = tabs.count, d = (i - front + n + n / 2) % n - n / 2, far = CGFloat(abs(d)), way: CGFloat = d < 0 ? -1 : 1, top = d == 0
                Card(tab: t, front: top)
                    .overlay {
                        if top { RadialGradient(colors: [.white.opacity(0.2), .clear], center: UnitPoint(x: 0.5 + tilt.x * 0.6, y: 0.3 + tilt.y * 0.6), startRadius: 0, endRadius: 190).blendMode(.plusLighter).allowsHitTesting(false) }
                        else { Color.black.opacity(0.12 + far * 0.13).allowsHitTesting(false) }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
                    .shadow(color: .black.opacity(0.55), radius: 17, y: 12)
                    .overlay {
                        // A card at the back is one big button.
                        if !top { Color.clear.contentShape(Rectangle()).onTapGesture { model.select(t); haptic() }.accessibilityElement().accessibilityLabel(t.title).accessibilityAddTraits(.isButton).accessibilityAction { model.select(t) } }
                    }
                    .scaleEffect(1 - far * 0.07)
                    .rotationEffect(.degrees(top ? 0 : Double(way * (2 + far * 2.5))))
                    .rotation3DEffect(.degrees(top ? Double(tilt.x * 7) : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
                    .rotation3DEffect(.degrees(top ? Double(-tilt.y * 6) : 0), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
                    .offset(x: top ? 0 : way * (74 + far * 40), y: top ? 0 : 10 + far * 8)
                    .zIndex(10 - Double(far))
                    .animation(Motion.pick(.spring(response: 0.42, dampingFraction: 0.74)), value: front)
                    .animation(.easeOut(duration: 0.18), value: tilt)
            }
        }
        .frame(width: size.width, height: 176).position(x: size.width / 2, y: bar + 22 + 88)
        .frame(width: size.width, height: size.height)
    }
}

private struct CardButton: View {
    let symbol: String
    let main: Bool
    var body: some View {
        Image(systemName: symbol).font(.system(size: main ? 16 : 14, weight: .bold)).foregroundStyle(main ? Color(hex: 0x141D3B) : Color.white)
            .frame(width: main ? 44 : 34, height: 44).background(Circle().fill(main ? Color(hex: 0xF4E7C1) : Color.clear))
    }
}

private struct Card: View {
    let tab: IslandTab
    let front: Bool
    var body: some View {
        let m = MediaModel.shared, paper = tab.paper
        Group {
            if tab == .media, m.active { song(m) }
            else if tab == .clips {
                ClipLines(look: .init(font: .system(size: 13.5, weight: .medium), height: 38, radius: 9, pad: 10, ink: paper.ink, dim: paper.ink.opacity(0.65), hover: .black.opacity(0.05), lit: Color(hex: 0xCDD4DF), litInk: paper.ink)).padding(.horizontal, 8).padding(.vertical, 10)
            } else { fact }
        }
        .foregroundStyle(paper.ink)
        .frame(width: 300, height: 176).background(paper.back)
        .allowsHitTesting(front)
    }

    private func song(_ m: MediaModel) -> some View {
        ZStack(alignment: .bottom) {
            if let art = m.artwork, !m.artworkIsIcon { Image(nsImage: art).resizable().interpolation(.high).scaledToFill().frame(width: 300, height: 176).clipped() }
            LinearGradient(stops: [.init(color: Color(hex: 0x0C1124).opacity(0), location: 0.2), .init(color: Color(hex: 0x0C1124).opacity(0.88), location: 0.76)], startPoint: .top, endPoint: .bottom)
            HStack(alignment: .bottom, spacing: 4) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(m.displayTitle).font(.system(size: 18, weight: .semibold)).lineLimit(1)
                    Text(m.displayArtist).font(.system(size: 13.5)).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Transport(spacing: 0) { key, symbol in CardButton(symbol: symbol, main: key == .play) }
            }
            .padding(.leading, 18).padding(.trailing, 10).padding(.bottom, 14)
        }
    }

    private var fact: some View {
        TimelineView(.periodic(from: .now, by: 15)) { ctx in
            let b = Facts.brief(tab, now: ctx.date)
            VStack(alignment: .leading, spacing: 0) {
                if tab == .link || b.figure == nil {
                    Text(b.title).font(.system(size: 23, weight: .semibold)).lineLimit(2)
                    Text(b.detail).font(.system(size: 13.5)).lineLimit(2)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(b.figure ?? "").font(.system(size: 56, weight: .medium)).tracking(-2.5).monospacedDigit().contentTransition(.numericText())
                        Text(b.unit).font(.system(size: 26, weight: .medium)).tracking(-0.8)
                    }
                    .lineLimit(1).minimumScaleFactor(0.6)
                }
                Spacer(minLength: 4)
                HStack(alignment: .bottom, spacing: 10) {
                    if tab == .link || b.figure == nil {
                        if let f = b.figure {
                            Capsule().fill(.white.opacity(0.2)).frame(width: 54, height: 10).overlay(alignment: .leading) { Capsule().fill(Color(hex: 0xA9E8CB)).frame(width: max(10, 54 * b.level)) }
                            Text("\(f)%").font(.system(size: 14, weight: .semibold)).monospacedDigit()
                        }
                        Spacer(minLength: 0)
                    } else {
                        VStack(alignment: .leading, spacing: 1) { Text(b.title).font(.system(size: 16, weight: .semibold)); Text(b.detail).font(.system(size: 13)) }
                            .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ActButton(brief: b) { Text($0).font(.system(size: 14, weight: .semibold)).foregroundStyle(tab == .link ? Color(hex: 0x10322A) : Color(hex: 0x4A1522)).padding(.horizontal, 18).frame(height: 38).background(Capsule().fill(tab == .link ? Color(hex: 0xC9F3DF) : Color(hex: 0xFFE3DA))) }
                }
            }
            .padding(.leading, 20).padding(.trailing, 16).padding(.vertical, 16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

/// The edges that slide out under the notch while the pointer is on it. They sit behind the island.
struct CardStrips: View {
    static let step: CGFloat = 25
    /// Next to the notch first: what's soonest.
    @MainActor static var shown: [IslandTab] {
        let m = MediaModel.shared, on = IslandModel.shared.tabs
        return [IslandTab.today, .media, .clips, .link].filter { on.contains($0) && ($0 != .media || m.active) }
    }

    var body: some View {
        let model = IslandModel.shared, out = model.glancing, tabs = Self.shown
        TimelineView(.periodic(from: .now, by: 20)) { ctx in
            ZStack(alignment: .top) {
                ForEach(Array(tabs.enumerated()), id: \.element) { i, t in
                    CardStrip(tab: t, now: ctx.date, width: max(150, model.geometry.baseWidth - 8) - CGFloat(i) * 12)
                        .offset(y: out ? model.restingHeight - 44 + CGFloat(i + 1) * Self.step : model.restingHeight - 48)
                        .zIndex(-Double(i))
                        .animation(Motion.pick(.spring(response: 0.36, dampingFraction: 0.72).delay(out ? Double(i) * 0.025 : 0)), value: out)
                }
            }
        }
        .opacity(out ? 1 : 0).animation(out ? nil : .easeIn(duration: 0.1).delay(0.14), value: out)
        .allowsHitTesting(out)
    }
}

private struct CardStrip: View {
    let tab: IslandTab
    let now: Date
    let width: CGFloat
    @State private var hover = false
    var body: some View {
        let words = said, paper = tab.paper
        Button { IslandController.shared?.open(tab) } label: {
            HStack(alignment: .bottom, spacing: 8) {
                Text(words.0).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                Text(words.1).lineLimit(1).fixedSize()
            }
            .font(.system(size: 12.5, weight: .semibold)).monospacedDigit().foregroundStyle(paper.ink)
            .padding(.horizontal, 12).padding(.bottom, 5).frame(width: width, height: 44, alignment: .bottom)
            .background(UnevenRoundedRectangle(bottomLeadingRadius: 12, bottomTrailingRadius: 12, style: .continuous).fill(paper.back).brightness(hover ? 0.06 : 0))
            .overlay(UnevenRoundedRectangle(bottomLeadingRadius: 12, bottomTrailingRadius: 12, style: .continuous).strokeBorder(LinearGradient(colors: [.clear, .white.opacity(0.2)], startPoint: .center, endPoint: .bottom), lineWidth: 1))
            .shadow(color: .black.opacity(0.35), radius: 6, y: 4)
        }
        .buttonStyle(.plain).onHover { hover = $0 }
        .offset(y: hover ? 3 : 0).animation(Motion.pick(Motion.snappy), value: hover)
        .accessibilityLabel(tab.title)
    }
    private var said: (String, String) {
        let b = Facts.brief(tab, now: now)
        switch tab {
        case .media: return (b.title, "")
        case .clips: return (b.figure.map { "\($0) \(b.unit)" } ?? b.title, "")
        case .today: return (b.title, [b.figure ?? "", b.unit == "hours" || b.unit == "hour" ? "h" : String(b.unit.prefix(3))].joined(separator: " "))
        default: return (b.title, b.figure.map { $0 + "%" } ?? "")
        }
    }
}
