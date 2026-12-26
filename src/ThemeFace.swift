// Face: the notch is a forehead. Two eyes look at what you point at, and the mouth says what's going on.

import SwiftUI

struct FaceStage: View {
    static let pink = Color(hex: 0xFF9DB5)
    @MainActor static func mouth(_ tab: IslandTab) -> CGFloat { tab == .clips ? 176 : 138 }

    var body: some View {
        let model = IslandModel.shared, bar = model.geometry.barHeight
        let words = model.tabs.filter { model.theme.draws($0) }, half = (words.count + 1) / 2
        VStack(spacing: 6) {
            HStack(spacing: 0) {
                HStack(spacing: 0) { ForEach(words.prefix(half)) { word($0, model) } }.frame(maxWidth: .infinity)
                EyePair(size: CGSize(width: 31, height: 36), pupil: 8.5, gap: 9, look: ThemeState.shared.look(from: CGPoint(x: 0, y: bar + 22), rest: rest(words, half, model.tab)))
                    .frame(width: 84)
                HStack(spacing: 0) { ForEach(words.dropFirst(half)) { word($0, model) } }.frame(maxWidth: .infinity)
            }
            .frame(height: 44)
            FaceMouth(tab: model.tab)
                .frame(maxWidth: .infinity).frame(height: Self.mouth(model.tab))
                .background(UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 34, bottomTrailingRadius: 34, topTrailingRadius: 16, style: .continuous).fill(Self.pink))
        }
        .padding(.top, bar).padding([.horizontal, .bottom], 10)
        .frame(width: 580)
        .fontDesign(.rounded)
    }

    private func word(_ t: IslandTab, _ model: IslandModel) -> some View {
        Button { model.select(t) } label: {
            Text(t.short).font(.system(size: 14.5, weight: .medium)).lineLimit(1).fixedSize().foregroundStyle(model.tab == t ? .white : Color(hex: 0x969DAB)).frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(PressStyle(hoverLight: 0.25)).accessibilityAddTraits(model.tab == t ? .isSelected : [])
    }

    /// With nobody around, they look at the word that's picked.
    private func rest(_ words: [IslandTab], _ half: Int, _ tab: IslandTab) -> CGPoint {
        guard let i = words.firstIndex(of: tab) else { return CGPoint(x: 0, y: 0.6) }
        let side: Double = i < half ? -1 : 1, near = Double(i < half ? half - 1 - i : i - half)
        return CGPoint(x: side * min(0.95, 0.72 + near * 0.12), y: max(0, 0.2 - near * 0.1))
    }
}

private struct FaceMouth: View {
    let tab: IslandTab
    var body: some View {
        let m = MediaModel.shared
        Group {
            if tab == .media, m.active { song(m) }
            else if tab == .clips {
                ClipLines(look: .init(font: .system(size: 14.5, weight: .medium), height: 38, radius: 14, pad: 14, ink: .black, dim: .black.opacity(0.7), hover: .black.opacity(0.09), lit: .black, litInk: .white))
                    .padding(8)
            } else { said }
        }
        .foregroundStyle(.black)
        .id(tab == .media || tab == .clips ? tab.rawValue : "said")
        .transition(.opacity)
    }

    private func song(_ m: MediaModel) -> some View {
        HStack(spacing: 18) {
            Button { m.openApp() } label: { ArtworkView(image: m.artwork, appIcon: m.appIcon, size: 98, radius: 22, badge: false) }.buttonStyle(PressStyle(hoverLight: 0.03)).help("Open \(m.appName)")
            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(m.displayTitle).font(.system(size: 19, weight: .semibold)).lineLimit(1)
                        Text(m.displayArtist).font(.system(size: 14.5)).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Transport(spacing: 4) { key, symbol in
                        if key == .play { Image(systemName: symbol).font(.system(size: 19, weight: .bold)).foregroundStyle(.white).frame(width: 48, height: 48).background(Circle().fill(.black)) }
                        else { Image(systemName: symbol).font(.system(size: 16, weight: .bold)).frame(width: 34, height: 44) }
                    }
                }
                HStack(spacing: 10) {
                    Ticking { Text(Facts.clock($0)) }
                    SongBar(track: .black.opacity(0.18), fill: .black)
                    if m.duration > 0 { Text(Facts.clock(m.duration)) }
                }
                .font(.system(size: 12.5, weight: .medium)).monospacedDigit()
            }
        }
        .padding(.horizontal, 20)
    }

    private var said: some View {
        TimelineView(.periodic(from: .now, by: 15)) { ctx in
            let b = Facts.brief(tab, now: ctx.date)
            HStack(spacing: 20) {
                if let f = b.figure.map({ b.unit == "%" ? $0 + "%" : $0 }) {
                    Text(f).font(.system(size: f.count > 3 ? 42 : 58, weight: .semibold)).monospacedDigit().contentTransition(.numericText()).fixedSize()
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(headline(b)).font(.system(size: 19, weight: .semibold)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    Text(b.detail).font(.system(size: 14.5)).lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                ActButton(brief: b) { Text($0).font(.system(size: 15.5, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 22).frame(height: 48).background(Capsule().fill(.black)) }
            }
            .padding(.horizontal, 24)
        }
    }

    /// The figure and the words read as one sentence.
    private func headline(_ b: Brief) -> String {
        switch b.unit {
        case "min", "hour", "hours", "day", "days" where tab == .today: return (b.unit == "min" ? (b.figure == "1" ? "minute" : "minutes") : b.unit) + (tab == .today ? " to " : ", ") + (tab == .today ? b.title : b.title.lowercased())
        case "%": return "left on \(b.title)"
        default: return b.unit.isEmpty ? b.title : "\(b.unit). \(b.title)"
        }
    }
}

struct FaceGlance: View {
    let now: Date
    var body: some View {
        let h = Facts.headline(now), size = IslandTheme.face.glance
        VStack(spacing: 0) {
            EyePair(size: CGSize(width: 26, height: 30), pupil: 7, gap: 8, look: EyesModel.shared.look).frame(height: 38)
            Spacer(minLength: 0)
            Text(line(h)).font(.system(size: 14, weight: .medium)).lineLimit(1).foregroundStyle(.black).padding(.horizontal, 14)
                .frame(maxWidth: .infinity).frame(height: 32)
                .background(UnevenRoundedRectangle(topLeadingRadius: 9, bottomLeadingRadius: 19, bottomTrailingRadius: 19, topTrailingRadius: 9, style: .continuous).fill(FaceStage.pink))
        }
        .padding([.horizontal, .bottom], 7)
        .frame(width: size.width, height: size.height)
        .fontDesign(.rounded)
    }
    private func line(_ h: (title: String, detail: String, tab: IslandTab)) -> String {
        h.detail.isEmpty || h.tab == .media ? h.title : h.title + (h.detail.hasPrefix("in ") || h.detail == "now" ? " " : ", ") + h.detail
    }
}
