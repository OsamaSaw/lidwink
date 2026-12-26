// Every tab, beside the notch. The same row in the same place in every theme and on every page, so
// there's always a way to Music, the clipboard, your files and the rest, and a way back.

import SwiftUI

struct ThemeRow: View {
    /// Of the whole island.
    let width: CGFloat

    enum Item: Hashable { case home, tab(IslandTab), more }
    /// Lens already is a row of every tab, so its own page only needs the menu.
    @MainActor static var items: [Item] {
        let m = IslandModel.shared
        if m.theme == .lens, m.native { return [.more] }
        return (m.theme.home == nil ? [] : [.home]) + m.tabs.map(Item.tab) + [.more]
    }
    /// Left of the notch, right of it, and how wide each button can be.
    nonisolated static func split(_ items: [Item], side: CGFloat) -> (left: [Item], right: [Item], cell: CGFloat) {
        let n = items.count == 1 ? 0 : (items.count + 1) / 2
        return (Array(items.prefix(n)), Array(items.dropFirst(n)), min(32, side / CGFloat(max(1, n, items.count - n))))
    }

    var body: some View {
        let model = IslandModel.shared, gap = model.geometry.baseWidth, side = max(0, (width - model.flare * 2 - gap) / 2 - 10)
        let row = Self.split(Self.items, side: side)
        HStack(spacing: gap) {
            HStack(spacing: 0) { ForEach(row.left, id: \.self) { cell($0, row.cell) } }.frame(width: side, alignment: .leading)
            HStack(spacing: 0) { ForEach(row.right, id: \.self) { cell($0, row.cell) } }.frame(width: side, alignment: .trailing)
        }
        .frame(height: model.geometry.barHeight)
    }

    @ViewBuilder private func cell(_ item: Item, _ width: CGFloat) -> some View {
        let model = IslandModel.shared, theme = model.theme
        switch item {
        case .home: if let h = theme.home { RowButton(symbol: h.symbol, title: h.title, on: model.native, look: look(nil), width: width) { model.goHome() } }
        case .tab(let t):
            let on = model.tab == t && !(model.native && (theme.overview || theme == .ribbon && ThemeState.shared.grown != t))
            RowButton(symbol: t.symbol, title: t.title, on: on, look: look(t), badge: t.badge, width: width) { model.pick(t); haptic() }
        case .more: MoreMenu(tint: Color(hex: 0xA9AFBC), size: min(26, width)).frame(width: width)
        }
    }

    private func look(_ t: IslandTab?) -> (fill: Color, ink: Color) {
        switch IslandModel.shared.theme {
        case .face: return (FaceStage.pink, .black)
        case .line: return (.white, .black)
        case .dial: return (DialStage.cream, Color(hex: 0x1B1916))
        case .ribbon: return (t.map { RibbonStage.color($0) } ?? .white, RibbonStage.ink)
        default: return (.white.opacity(0.22), .white)
        }
    }
}

private struct RowButton: View {
    let symbol: String, title: String
    let on: Bool
    let look: (fill: Color, ink: Color)
    var badge: Color?
    let width: CGFloat
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        let high = min(26, IslandModel.shared.geometry.barHeight - 2)
        Button(action: action) {
            // As text, or some symbols (the timer) keep their own colour and vanish on a light button.
            Text(Image(systemName: symbol)).font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(on ? look.ink : hover ? .white : Color(hex: 0xA9AFBC))
                .frame(width: width - 2, height: high)
                .background(Capsule().fill(on ? look.fill : .white.opacity(hover ? 0.12 : 0)))
                .overlay(alignment: .topTrailing) { if !on, let badge { Circle().fill(badge).frame(width: 5, height: 5).offset(x: -3, y: 3) } }
                .frame(width: width, height: IslandModel.shared.geometry.barHeight).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(hoverLight: 0))
        .overlay(alignment: .bottom) {
            // Its name, straight away, so nobody has to guess what an icon means.
            if hover {
                Text(title).font(.system(size: 11, weight: .semibold)).fixedSize().foregroundStyle(.black)
                    .padding(.horizontal, 8).frame(height: 19).background(Capsule().fill(.white.opacity(0.96)).shadow(color: .black.opacity(0.4), radius: 4, y: 2))
                    .offset(y: 18).allowsHitTesting(false).transition(.opacity)
            }
        }
        .zIndex(hover ? 1 : 0)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
        .accessibilityLabel(title).accessibilityAddTraits(on ? .isSelected : [])
    }
}
