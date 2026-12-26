// Which tabs the island has, in what order, and which one it opens on.

import AppKit
import SwiftUI

enum StartTab: String, CaseIterable, Identifiable {
    case last, first, relevant
    var id: String { rawValue }
    var title: String {
        switch self {
        case .last: return "The tab I used last"
        case .first: return "Always the first tab"
        case .relevant: return "Whatever matters right now"
        }
    }
}

extension P {
    static var startTab: StartTab { StartTab(rawValue: defaults.string(forKey: "startTab") ?? "") ?? .last }
    static var lastTab: IslandTab {
        let tab = IslandTab(rawValue: defaults.string(forKey: "lastTab") ?? "") ?? .media
        return IslandTab.movable.contains(tab) ? tab : .media
    }
    static var tabOrder: [String] { defaults.stringArray(forKey: "tabOrder") ?? [] }
    static var hiddenTabs: Set<String> { Set(defaults.stringArray(forKey: "hiddenTabs") ?? []) }
}

enum TabOrder {
    /// The saved order, plus any tab it doesn't mention (one added by an update) at its usual place.
    static func arrange(_ saved: [String]) -> [IslandTab] {
        var out: [IslandTab] = []
        for name in saved { if let t = IslandTab(rawValue: name), IslandTab.movable.contains(t), !out.contains(t) { out.append(t) } }
        for (i, t) in IslandTab.movable.enumerated() where !out.contains(t) {
            let before = IslandTab.movable[..<i].last { out.contains($0) }
            out.insert(t, at: before.flatMap { out.firstIndex(of: $0) }.map { $0 + 1 } ?? 0)
        }
        return out
    }
}

/// The Tabs section of Settings › Island: drag to reorder, or use the arrows.
struct TabSettings: View {
    @AppStorage("startTab") private var start = StartTab.last.rawValue
    @State private var order = TabOrder.arrange(P.tabOrder)
    @State private var hidden = P.hiddenTabs
    private var shown: [IslandTab] { order.filter(\.switchedOn) }

    var body: some View {
        Section {
            Picker("When it opens, show", selection: $start) { ForEach(StartTab.allCases) { Text($0.title).tag($0.rawValue) } }
            List {
                ForEach(shown) { row($0) }.onMove { from, to in var s = shown; s.move(fromOffsets: from, toOffset: to); save(s) }
            }
            .listStyle(.plain).scrollDisabled(true).scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, 30)
            .frame(height: CGFloat(shown.count) * 30 + 8)
        } header: { Text("Tabs") } footer: {
            Text("Drag to change the order. A feature that's switched off has no tab.").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func row(_ tab: IslandTab) -> some View {
        let i = shown.firstIndex(of: tab) ?? 0, on = !hidden.contains(tab.rawValue)
        return HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
            Image(systemName: tab.symbol).frame(width: 22).foregroundStyle(on ? .primary : .tertiary)
            Text(tab.title).foregroundStyle(on ? .primary : .secondary)
            Spacer()
            Button { move(i, by: -1) } label: { Image(systemName: "chevron.up") }.disabled(i == 0).accessibilityLabel("Move \(tab.title) earlier")
            Button { move(i, by: 1) } label: { Image(systemName: "chevron.down") }.disabled(i == shown.count - 1).accessibilityLabel("Move \(tab.title) later")
            Toggle("Show \(tab.title)", isOn: Binding(get: { on }, set: { show(tab, $0) })).labelsHidden().toggleStyle(.switch).controlSize(.mini)
                .disabled(on && shown.filter { !hidden.contains($0.rawValue) }.count == 1)
        }
        .buttonStyle(.borderless)
    }

    private func move(_ i: Int, by d: Int) {
        var s = shown
        guard s.indices.contains(i), s.indices.contains(i + d) else { return }
        s.swapAt(i, i + d); withAnimation { save(s) }
    }
    /// Tabs that are switched off keep a place at the end.
    private func save(_ visible: [IslandTab]) {
        order = visible + order.filter { !visible.contains($0) }
        P.set(order.map(\.rawValue), "tabOrder"); IslandModel.shared.refreshTabs()
    }
    private func show(_ tab: IslandTab, _ on: Bool) {
        if on { hidden.remove(tab.rawValue) } else { hidden.insert(tab.rawValue) }
        P.set(Array(hidden), "hiddenTabs"); IslandModel.shared.refreshTabs()
    }
}
