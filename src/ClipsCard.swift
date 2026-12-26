// The Clipboard tab: your latest copies, one click from being copied again.
// The full history, with search and previews, is still ⌃⌥V.

import AppKit
import SwiftUI

struct ClipsCard: View {
    static let height: CGFloat = 178
    @State private var unlocked = !Unlock.Place.clips.on || Unlock.fresh(Unlock.shared.lastYes)
    @State private var copied: UUID?

    var body: some View {
        let clips = ClipboardModel.shared
        // Pinned ones first: they're the ones you keep coming back for.
        let list = Array((clips.items.filter(\.pinned) + clips.items.filter { !$0.pinned }).prefix(40))
        VStack(spacing: Space.s) {
            if !unlocked { locked } else if list.isEmpty { empty } else {
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 3) { ForEach(list) { ClipTabRow(item: $0, copied: copied == $0.id, action: copy) } }
                }
                .frame(height: Self.height - 34)
            }
            HStack {
                Text("Click to copy, or drag it out").font(.system(size: 11)).foregroundStyle(Ink.secondary).opacity(unlocked && !list.isEmpty ? 1 : 0)
                Spacer(minLength: 0)
                Button { IslandController.shared?.collapse(); ClipboardController.shared.show() } label: {
                    HStack(spacing: 6) { Text("Search All"); Text("⌃⌥V").fontWeight(.medium).foregroundStyle(Ink.secondary) }
                }.buttonStyle(ChipButtonStyle())
            }
        }
    }

    private func copy(_ item: ClipItem) {
        guard ClipboardModel.shared.copy(item) else { return }
        haptic()
        withAnimation(Motion.pick(Motion.snappy)) { copied = item.id }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { withAnimation(Motion.pick(Motion.snappy)) { if copied == item.id { copied = nil } } }
    }

    private var locked: some View {
        VStack(spacing: 8) {
            Image(systemName: "touchid").font(.system(size: 24)).foregroundStyle(Ink.secondary)
            Button("Unlock") { Unlock.shared.open(.clips) { withAnimation(Motion.pick(Motion.morph)) { unlocked = true } } }.buttonStyle(ChipButtonStyle())
        }
        .frame(maxWidth: .infinity).frame(height: Self.height - 34)
    }

    private var empty: some View {
        VStack(spacing: 5) {
            Image(systemName: "doc.on.clipboard").font(.system(size: 20)).foregroundStyle(Ink.secondary)
            Text("Nothing copied yet").font(.system(size: 13, weight: .semibold))
            Text("Text, links, pictures and files you copy wait here.").font(.system(size: 12)).foregroundStyle(Ink.secondary)
        }
        .frame(maxWidth: .infinity).frame(height: Self.height - 34)
    }
}

private struct ClipTabRow: View {
    let item: ClipItem
    let copied: Bool
    let action: (ClipItem) -> Void
    @State private var hover = false

    var body: some View {
        let peers = LinkModel.shared.ready
        HStack(spacing: Space.m) {
            picture.frame(width: 26, height: 26).clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            Text(item.text.split(whereSeparator: \.isNewline).joined(separator: " ")).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
            Spacer(minLength: 4)
            if copied {
                Label("Copied", systemImage: "checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.focus).fixedSize()
            } else if hover {
                if let peer = peers.first {
                    icon("paperplane.fill", "Send to \(peer.name)") { LinkModel.shared.send(item, to: peer.id) }
                }
                icon(item.pinned ? "pin.fill" : "pin", item.pinned ? "Unpin" : "Pin") { ClipboardModel.shared.togglePin(item) }
                icon("xmark", "Delete") { ClipboardModel.shared.delete(item) }
            } else {
                if item.pinned { Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(Ink.tertiary) }
                Text(ago).font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.tertiary).fixedSize()
            }
        }
        .padding(.horizontal, 8).frame(height: 33)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(hover ? Ink.fillHover : Ink.well))
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onTapGesture { action(item) }
        .onDrag { item.dragProvider }
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
        .contextMenu {
            Button("Copy") { action(item) }
            Button(item.pinned ? "Unpin" : "Pin") { ClipboardModel.shared.togglePin(item) }
            if !peers.isEmpty { Divider(); ForEach(peers) { p in Button("Send to \(p.name)") { LinkModel.shared.send(item, to: p.id) } } }
            Divider()
            Button("Delete", role: .destructive) { ClipboardModel.shared.delete(item) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.title): \(item.text.prefix(80))").accessibilityHint("Copies it").accessibilityAddTraits(.isButton)
        .accessibilityAction { action(item) }
    }

    private func icon(_ name: String, _ help: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Image(systemName: name).font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.secondary) }
            .buttonStyle(IconButtonStyle(size: 22)).help(help).accessibilityLabel(help)
    }

    @ViewBuilder private var picture: some View {
        if item.kind == .image, let t = ClipboardModel.shared.thumb(for: item) { Image(nsImage: t).resizable().scaledToFill() }
        else if item.kind == .file, let path = item.filePaths.first { Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable() }
        else { ZStack { item.tint.opacity(item.kind == .color ? 1 : 0.18); if item.kind != .color { Image(systemName: item.symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(item.tint) } } }
    }
    private var ago: String {
        let s = Date().timeIntervalSince(item.date)
        return s < 60 ? "Now" : s < 3600 ? "\(Int(s / 60))m" : s < 86_400 ? "\(Int(s / 3600))h" : "\(Int(s / 86_400))d"
    }
}
