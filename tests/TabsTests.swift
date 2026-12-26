// Which tabs show, in what order, which one the island opens on, and where dragged files can go.
import AppKit
import SwiftUI

var passed = 0, failures = 0
func check(_ ok: Bool, _ what: String) { if ok { passed += 1 } else { failures += 1; print("FAIL \(what)") } }

MainActor.assumeIsolated {
    let keys = ["tabOrder", "hiddenTabs", "startTab", "lastTab", "spacesEnabled", "dropEnabled", "undoEnabled", "clipboardHistory"]
    let had = keys.map { P.defaults.object(forKey: $0) }
    keys.forEach { P.defaults.removeObject(forKey: $0) }
    defer { for (k, v) in zip(keys, had) { if let v { P.defaults.set(v, forKey: k) } else { P.defaults.removeObject(forKey: k) } } }
    let model = IslandModel.shared

    check(TabOrder.arrange([]) == IslandTab.movable, "the usual order to begin with")
    check(TabOrder.arrange(["clips", "focus"]).filter { [.clips, .focus].contains($0) } == [.clips, .focus] && TabOrder.arrange(["clips", "focus"]).first == .media, "a tab missing from a saved order goes back to its usual place")
    check(TabOrder.arrange(["focus", "nonsense", "focus", "help", "media"]).filter { $0 == .focus }.count == 1 && Set(TabOrder.arrange(["focus", "nonsense", "help"])) == Set(IslandTab.movable), "a damaged order still has every tab once")

    let all = IslandTab.movable.map(\.rawValue)
    P.set(["clips"] + all.filter { $0 != "clips" }, "tabOrder"); model.refreshTabs()
    check(model.tabs.first == .clips, "the clipboard can come first")
    P.set(["shelf"], "hiddenTabs"); model.refreshTabs()
    check(!model.tabs.contains(.shelf), "a tab can be hidden")
    P.set(all, "hiddenTabs"); check(IslandTab.bar.count == 1, "but never all of them")
    P.set([String](), "hiddenTabs"); P.set(false, "clipboardHistory"); model.refreshTabs()
    check(!model.tabs.contains(.clips), "no clipboard tab with the history off")
    P.defaults.removeObject(forKey: "clipboardHistory"); model.refreshTabs()

    // What it opens on.
    model.tab = .focus
    check(P.lastTab == .focus && model.openingTab == .focus, "the last tab by default")
    model.tab = .help; check(P.lastTab == .focus && model.openingTab == .focus, "Help doesn't count as one")
    model.tab = .devices; check(model.openingTab == .focus, "nor does a headphones card")
    P.set("first", "startTab"); check(model.openingTab == .clips, "or always the first")
    P.set("relevant", "startTab"); model.tab = .focus; check(model.openingTab == model.relevantTab, "or what matters now")
    P.set("last", "startTab"); P.set(["focus"], "hiddenTabs"); model.refreshTabs()
    check(model.tab != .focus && model.openingTab != .focus, "never a hidden one")
    P.set([String](), "hiddenTabs"); model.refreshTabs()

    // Movement follows the order on screen.
    model.tab = .media; model.select(.clips); check(!model.tabForward, "slides back to a tab on the left")
    model.select(.today); check(model.tabForward, "and forward to one on the right")

    // Every tab has room, in both sizes.
    model.mode = .expanded
    for t in IslandTab.allCases { model.tab = t; check(model.targetSize.height > 100 && model.targetSize.height <= 380 && model.targetSize.width <= 760, "\(t.title) fits: \(model.targetSize)") }
    model.mode = .compact

    // Where a dragged file can go.
    P.set(false, "dropEnabled"); check(DropZones.all == [.shelf] && !DropZones.canSend, "only the Shelf")
    P.set(true, "dropEnabled"); check(DropZones.at(10, width: 400) == .shelf && DropZones.at(390, width: 400) == .drop && DropZones.at(400, width: 400) == .drop && DropZones.at(-5, width: 400) == .shelf && DropZones.at(5, width: 0) == .shelf, "halves")

    print("\(passed) ok, \(failures) failed")
    if failures > 0 { exit(1) }
}
