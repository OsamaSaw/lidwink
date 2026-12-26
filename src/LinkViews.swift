// The Nearby tab, what drops down when something arrives, and its settings.

import AppKit
import SwiftUI

extension Ink { static let link = Color(red: 0.45, green: 0.7, blue: 1.0) }

struct LinkCardView: View {
    @MainActor static var height: CGFloat { LinkModel.shared.on ? 196 : 132 }
    var body: some View {
        let m = LinkModel.shared
        Group {
            if !m.on { off(m) } else if m.peers.isEmpty && m.arrivals.isEmpty { searching(m) } else { list(m) }
        }
        .onAppear { m.look() }
    }

    private func off(_ m: LinkModel) -> some View {
        HStack(spacing: Space.l) {
            Image(systemName: "laptopcomputer.and.iphone").font(.system(size: 30, weight: .medium)).foregroundStyle(Ink.link).frame(width: 64)
            VStack(alignment: .leading, spacing: 6) {
                Text("Share with your phone and computers").font(.system(size: 14, weight: .semibold))
                Text(m.problem ?? "Copy here, paste there. Send text, links and files both ways over your own Wi-Fi.")
                    .font(.system(size: 12)).foregroundStyle(m.problem == nil ? Ink.secondary : Ink.alarm).fixedSize(horizontal: false, vertical: true)
                Button("Turn On") { withAnimation(Motion.pick(Motion.morph)) { m.set(true) } }.buttonStyle(ChipButtonStyle(prominent: true, tint: Ink.link)).padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity)
    }

    private func searching(_ m: LinkModel) -> some View {
        VStack(spacing: 7) {
            Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 24)).foregroundStyle(Ink.link)
                .symbolEffect(.variableColor.iterative, options: .repeating)
            Text("Looking for devices").font(.system(size: 14, weight: .semibold))
            Text(m.outdated.map { "\($0) needs a newer version of KDE Connect." } ?? "Open the KDE Connect app on your phone or computer,\non the same Wi-Fi. Another Mac needs this tab open.")
                .font(.system(size: 12)).foregroundStyle(m.outdated == nil ? Ink.secondary : Ink.alarm).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func list(_ m: LinkModel) -> some View {
        // Someone waiting for an answer first, then your own devices, then whoever else is around.
        let rank: (LinkModel.Peer) -> Int = { p in switch p.pairing { case .asked: 0; case .asking: 1; case .paired: p.online ? 2 : 3; case .none: 4 } }
        let peers = m.peers.sorted { (rank($0), $0.name) < (rank($1), $1.name) }
        return ScrollView(showsIndicators: false) {
            VStack(spacing: 4) {
                ForEach(peers) { PeerRow(peer: $0) }
                if !m.arrivals.isEmpty {
                    Text("Received").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.tertiary)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4).padding(.leading, 8)
                    ForEach(m.arrivals) { ArrivalRow(arrival: $0) }
                }
            }
        }
    }
}

private struct PeerRow: View {
    let peer: LinkModel.Peer
    @State private var hover = false

    var body: some View {
        let m = LinkModel.shared, moving = m.transfers.filter { $0.peer == peer.id }
        HStack(spacing: Space.m) {
            Image(systemName: peer.symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(peer.online ? Color.white : Ink.tertiary)
                .frame(width: 32, height: 32).background(Circle().fill(asked ? Ink.link.opacity(0.25) : Ink.fill))
            VStack(alignment: .leading, spacing: 2) {
                Text(peer.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                if let t = moving.first {
                    HStack(spacing: 6) {
                        ProgressView(value: t.fraction).progressViewStyle(.linear).tint(Ink.link).frame(width: 90)
                        Text("\(t.incoming ? "Receiving" : "Sending") \(t.title)").font(.system(size: 11)).foregroundStyle(Ink.secondary).lineLimit(1).truncationMode(.middle)
                    }
                } else { Text(detail).font(.system(size: 11)).foregroundStyle(Ink.secondary).lineLimit(1) }
            }
            Spacer(minLength: 8)
            actions(m, moving.first)
        }
        .padding(.horizontal, 8).frame(height: 46)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(asked ? Ink.link.opacity(0.12) : hover ? Ink.fill : .clear))
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.14), value: hover)
    }

    private var asked: Bool { if case .asked = peer.pairing { return true }; return false }
    private var detail: String {
        switch peer.pairing {
        case .asked: return "Same code there?"
        case .asking: return "Check the code there, then accept"
        case .paired: return peer.online ? "Connected" : "Not around right now"
        case .none: return "Not paired"
        }
    }

    private func codeView(_ code: String) -> some View {
        Text(code).font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundStyle(Ink.link).fixedSize()
            .accessibilityLabel("Code " + code.map(String.init).joined(separator: " "))
    }

    @ViewBuilder private func actions(_ m: LinkModel, _ moving: LinkModel.Transfer?) -> some View {
        switch peer.pairing {
        case .asked(let code):
            codeView(code)
            Button("Decline") { m.decline(peer.id) }.buttonStyle(ChipButtonStyle())
            Button("Accept") { m.accept(peer.id) }.buttonStyle(ChipButtonStyle(prominent: true, tint: Ink.link))
        case .asking(let code):
            codeView(code)
            Button("Cancel") { m.decline(peer.id) }.buttonStyle(ChipButtonStyle())
        case .none:
            Button("Pair") { m.pair(peer.id) }.buttonStyle(ChipButtonStyle(tinted: Ink.link))
        case .paired:
            if let moving {
                icon("xmark", "Stop") { m.cancel(moving) }
            } else if peer.online {
                if let b = peer.battery { LevelPill(level: b, charging: peer.charging) }
                icon("doc.on.clipboard", "Send what's on the clipboard") { m.sendClipboard(to: peer.id) }
                icon("doc.badge.plus", "Send files…") { pick(m) }
            }
        }
    }

    private func icon(_ name: String, _ help: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Image(systemName: name).font(.system(size: 12, weight: .medium)) }
            .buttonStyle(IconButtonStyle(size: 28)).help(help).accessibilityLabel(help)
    }

    private func pick(_ m: LinkModel) {
        let o = NSOpenPanel()
        o.allowsMultipleSelection = true; o.canChooseDirectories = true; o.prompt = "Send"; o.message = "Choose what to send to \(peer.name)"
        IslandController.shared?.collapse()
        NSApp.activate(ignoringOtherApps: true)
        let id = peer.id
        o.begin { r in MainActor.assumeIsolated { if r == .OK { m.send(o.urls, to: id) } } }
    }
}

private struct ArrivalRow: View {
    let arrival: LinkModel.Arrival
    @State private var hover = false

    var body: some View {
        HStack(spacing: Space.m) {
            Image(systemName: look.symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.link).frame(width: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(look.title).font(.system(size: 12.5, weight: .medium)).lineLimit(1).truncationMode(.middle)
                Text("From \(arrival.from)").font(.system(size: 11)).foregroundStyle(Ink.tertiary)
            }
            Spacer(minLength: 8)
            switch arrival.what {
            case .text(let s): Button("Copy") { copy(s) }.buttonStyle(ChipButtonStyle())
            case .link(let u):
                Button("Copy") { copy(u.absoluteString) }.buttonStyle(ChipButtonStyle())
                Button("Open") { NSWorkspace.shared.open(u); IslandController.shared?.collapse() }.buttonStyle(ChipButtonStyle(tinted: Ink.link))
            case .files(let f): Button("Show") { NSWorkspace.shared.activateFileViewerSelecting(f); IslandController.shared?.collapse() }.buttonStyle(ChipButtonStyle(tinted: Ink.link))
            }
            if hover {
                Button { LinkModel.shared.dismiss(arrival) } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Ink.secondary) }
                    .buttonStyle(IconButtonStyle(size: 22)).help("Remove from this list")
            }
        }
        .padding(.horizontal, 8).frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(hover ? Ink.fill : .clear))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onDrag { drag }
    }

    private var look: (symbol: String, title: String) {
        switch arrival.what {
        case .text(let s): return ("text.quote", LinkModel.oneLine(s))
        case .link(let u): return ("link", u.absoluteString)
        case .files(let f): return ("doc.fill", f.count == 1 ? f[0].lastPathComponent : "\(f.count) files")
        }
    }
    private var drag: NSItemProvider {
        switch arrival.what {
        case .text(let s): return NSItemProvider(object: s as NSString)
        case .link(let u): return NSItemProvider(object: u as NSURL)
        case .files(let f): return f.first.map { NSItemProvider(object: $0 as NSURL) } ?? NSItemProvider()
        }
    }
    private func copy(_ s: String) {
        let pb = NSPasteboard.general
        pb.clearContents(); pb.setString(s, forType: .string)
        haptic()
    }
}

struct LinkPeekRow: View {
    var body: some View {
        let p = LinkModel.shared.peek, tint = p?.bad == true ? Ink.alarm : Ink.link
        HStack(spacing: Space.m) {
            Image(systemName: p?.symbol ?? "link").font(.system(size: 15, weight: .semibold)).foregroundStyle(tint)
                .frame(width: 36, height: 36).background(Circle().fill(tint.opacity(0.18)))
            VStack(alignment: .leading, spacing: 1) {
                Text(p?.title ?? "Nearby").font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                Text(p?.detail ?? "").font(.system(size: 12)).foregroundStyle(Ink.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }
}

struct LinkPane: View {
    @AppStorage("linkClipboard") private var clipboard = true
    @State private var show = P.linkShow
    @AppStorage("linkName") private var name = P.linkDefaultName

    var body: some View {
        let m = LinkModel.shared, mine = m.peers.filter { $0.pairing == .paired }
        Form {
            Section { PaneHeader(pane: .link, detail: "Share the clipboard, text, links and files with an Android phone, a Linux or Windows computer, or another Mac. The other side needs the free KDE Connect app, or \(appName) on a Mac.") }
            Section {
                Toggle("Nearby devices", isOn: Binding(get: { m.on }, set: { m.set($0) }))
                TextField("This Mac's name", text: $name).onSubmit { name = P.linkName; m.rename() }.disabled(!m.on)
                Toggle("Keep the clipboard in sync", isOn: $clipboard).disabled(!m.on)
                Picker("When something arrives", selection: $show) { ForEach(LinkShow.allCases) { Text($0.title).tag($0) } }.disabled(!m.on)
                    .onChange(of: show) { _, new in P.set(new.rawValue, "linkShow"); if new == .glow { LinkGlow.shared.flash() } }
                if let p = m.problem { Text(p).font(.caption).foregroundStyle(.red) }
            } footer: {
                Text("Everything goes straight between your devices, encrypted, and only paired ones are let in. What password managers copy is never sent, and nothing is sent in Privacy. Android doesn't let apps watch the clipboard, so from a phone use Share, or Send Clipboard in KDE Connect. Files land in Downloads.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if m.on {
                Section("Paired devices") {
                    if mine.isEmpty { Text("None yet. Open the Nearby tab in the island to find one.").foregroundStyle(.secondary) }
                    ForEach(mine) { p in
                        LabeledContent {
                            Button("Unpair") { m.unpair(p.id) }
                        } label: { Label { VStack(alignment: .leading) { Text(p.name); Text(p.online ? "Connected" : "Not connected").font(.caption).foregroundStyle(.secondary) } } icon: { Image(systemName: p.symbol) } }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}
