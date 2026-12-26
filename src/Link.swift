// Nearby devices: an Android phone, a Linux or Windows computer, or another Mac, sharing the
// clipboard, text, links and files both ways. Speaks KDE Connect, so the other side can be
// the KDE Connect app or another copy of this one.
//
// Off until switched on. New devices can only find this Mac while someone is looking for them, nothing
// but a pairing request is accepted from a device that isn't paired, and what a password manager
// copies never leaves this Mac.

import AppKit
import Network
import SwiftUI

extension P {
    static var link: Bool { bool("linkEnabled", false) }
    static var linkClipboard: Bool { bool("linkClipboard", true) }
    static var linkName: String { defaults.string(forKey: "linkName").map(LinkWire.cleanName).flatMap { $0.isEmpty ? nil : $0 } ?? linkDefaultName }
    static let linkDefaultName: String = { let n = LinkWire.cleanName(Host.current().localizedName ?? ""); return n.isEmpty ? "Mac" : n }()
}

@MainActor @Observable
final class LinkModel {
    static let shared = LinkModel()

    enum Pairing: Equatable { case none, asking(code: String), asked(code: String), paired }
    struct Peer: Identifiable, Equatable {
        var id: String, name: String, type: String
        var pairing = Pairing.none
        var online = false
        var battery: Int?
        var charging = false
        var accepts = Set<String>()
        var symbol: String { ["phone": "smartphone", "tablet": "ipad.landscape", "laptop": "laptopcomputer", "tv": "tv"][type] ?? "desktopcomputer" }
    }
    struct Paired: Codable, Equatable { var id: String, name: String, type: String, cert: Data, ip: String? }
    struct Arrival: Identifiable, Equatable {
        enum What: Equatable { case text(String), link(URL), files([URL]) }
        let id = UUID()
        var from: String, what: What, date = Date()
    }
    struct Transfer: Identifiable, Equatable {
        let id = UUID()
        var peer: String, incoming: Bool, title: String, done: Int64 = 0, total: Int64
        var fraction: Double { total > 0 ? min(1, Double(done) / Double(total)) : 0 }
    }
    struct Peek: Equatable { var symbol: String, title: String, detail: String, bad = false }

    private(set) var on = false
    private(set) var problem: String?
    private(set) var peers: [Peer] = []
    private(set) var arrivals: [Arrival] = []
    private(set) var transfers: [Transfer] = []
    private(set) var peek: Peek?
    /// A device too old to talk to.
    private(set) var outdated: String?

    @ObservationIgnored private var engine: LinkEngine?
    @ObservationIgnored private var paired: [Paired] = []
    @ObservationIgnored private var lines: [String: [LinkChannel]] = [:]      // the newest last
    @ObservationIgnored private var pairClock: [String: (stamp: Int64, timer: Timer)] = [:]
    @ObservationIgnored private var jobs: [UUID: LinkEngine.Job] = [:]
    @ObservationIgnored private var refused: [String: Date] = [:]
    @ObservationIgnored private var lastAskPeek = Date.distantPast
    @ObservationIgnored private var changedAt: Int64 = 0
    /// The clipboard text that may be shared, or nil.
    @ObservationIgnored private(set) var current: String?
    @ObservationIgnored private var welcomeEnd: Timer?
    @ObservationIgnored private var seeker: Timer?
    @ObservationIgnored private var monitor: NWPathMonitor?
    @ObservationIgnored private var wake: NSObjectProtocol?
    @ObservationIgnored private var lastCall = Date.distantPast
    @ObservationIgnored private var lookers = 0

    // Replaced in tests, so they touch neither the clipboard, the keychain nor the Downloads folder.
    @ObservationIgnored var setClipboard: (String, String) -> Void = { ClipboardModel.shared.receive($0, from: $1) }
    @ObservationIgnored var identity: () -> LinkIdentity? = { LinkIdentity.fromKeychain() }
    @ObservationIgnored var configure: (inout LinkEngine.Config) -> Void = { _ in }
    @ObservationIgnored var store = P.support("Nearby")

    init() {}

    /// Paired devices that can be reached right now.
    var ready: [Peer] { peers.filter { $0.online && $0.pairing == .paired } }
    var wantsAttention: Bool { peers.contains { if case .asked = $0.pairing { return true }; return false } }
    var tcpPort: UInt16? { engine?.tcpPort }

    // MARK: on and off

    func startIfWanted() { if P.link { start() } }

    func set(_ wanted: Bool) {
        P.set(wanted, "linkEnabled")
        if wanted { start(); look() } else { stop() }
    }

    func start() {
        guard engine == nil else { return }
        guard let me = identity() else { problem = "The keychain didn't let \(appName) keep its identity. Try again."; return }
        load()
        var c = LinkEngine.Config(hello: LinkHello(id: me.id, name: P.linkName, type: SystemModel.shared.hasBattery ? "laptop" : "desktop"))
        configure(&c)
        let e = LinkEngine(config: c, me: me) { event in DispatchQueue.main.async { MainActor.assumeIsolated { [weak self] in self?.handle(event) } } }
        e.trust(trust)
        do { try e.start() } catch { problem = error.localizedDescription; return }
        engine = e; on = true; problem = nil
        peers = paired.map { Peer(id: $0.id, name: $0.name, type: $0.type, pairing: .paired) }
        guard c.onlyTo == nil else { return }

        let m = NWPathMonitor()
        m.pathUpdateHandler = { path in guard path.status == .satisfied else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { MainActor.assumeIsolated { [weak self] in self?.call() } } }
        m.start(queue: .global(qos: .utility)); monitor = m
        wake = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { MainActor.assumeIsolated { self?.call() } }
        }
        // A paired device that's away gets a reminder now and then; with everyone here, nothing is sent.
        let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { guard let self, self.peers.contains(where: { $0.pairing == .paired && !$0.online }) else { return }; self.call() } }
        t.tolerance = 20; RunLoop.main.add(t, forMode: .common); seeker = t
    }

    func stop() {
        jobs.values.forEach { $0.cancel() }
        engine?.stop(); engine = nil; on = false
        monitor?.cancel(); monitor = nil
        if let wake { NSWorkspace.shared.notificationCenter.removeObserver(wake) }; wake = nil
        seeker?.invalidate(); seeker = nil; welcomeEnd?.invalidate(); welcomeEnd = nil
        pairClock.values.forEach { $0.timer.invalidate() }; pairClock = [:]
        lines = [:]; peers = []; transfers = []; jobs = [:]; outdated = nil; lookers = 0
        LinkGlow.shared.stop()
    }

    /// Says hello, to the last addresses of paired devices and to the whole network.
    private func call(again: Bool = true) {
        lastCall = Date(); engine?.announce(to: paired.compactMap(\.ip), everyone: true)
        // A lost packet isn't noticed by anyone, so it's said once more if someone is still missing.
        guard again else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { MainActor.assumeIsolated { [weak self] in
            guard let self, self.on, self.peers.isEmpty || self.peers.contains(where: { $0.pairing == .paired && !$0.online }) else { return }
            self.call(again: false)
        } }
    }

    /// The tab is open: let new devices in, and keep the door open a little after it closes,
    /// since people look away at their phone.
    func look() {
        guard on else { return }
        welcome(for: 180)
        if Date().timeIntervalSince(lastCall) > 5 { call() }
    }
    private func welcome(for seconds: TimeInterval) {
        engine?.welcome(until: Date().addingTimeInterval(seconds))
        welcomeEnd?.invalidate()
        let t = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.closeDoor() } }
        RunLoop.main.add(t, forMode: .common); welcomeEnd = t
    }
    /// Strangers who never asked for anything are let go.
    func closeDoor() {
        engine?.welcome(until: .distantPast); outdated = nil
        for p in peers where p.pairing == .none { lines[p.id]?.forEach { $0.close() } }
    }

    func rename() { engine?.rename(P.linkName); if on { call() } }

    // MARK: what the network reports

    private func handle(_ e: LinkEngine.Event) {
        guard on else { return }
        switch e {
        case .up(let hello, let c): came(hello, c)
        case .down(let id, let c): went(id, c)
        case .packet(let p, let id, let c): got(p, id, c)
        case .outdated(let name): outdated = name
        case .failed(let why): problem = why
        }
    }

    private func came(_ h: LinkHello, _ c: LinkChannel) {
        let mate = paired.first { $0.id == h.id }
        // The engine already checked this. Being paired depends on it, so it's checked where it counts too.
        if let mate, mate.cert != c.peerCert { return c.close() }
        // Someone else using the name of a device that's already here.
        if mate == nil, let other = lines[h.id]?.last, other.peerCert != c.peerCert { return c.close() }
        // Both sides may connect at once. Each keeps both lines for a moment, so they can't each hang up on the other's.
        var l = lines[h.id] ?? []
        l.append(c)
        while l.count > 3 { l.removeFirst().close() }
        lines[h.id] = l
        let i = peers.firstIndex { $0.id == h.id } ?? { peers.append(Peer(id: h.id, name: h.name, type: h.type)); return peers.count - 1 }()
        let first = !peers[i].online
        withAnimation(Motion.pick(Motion.morph)) {
            peers[i].name = h.name; peers[i].type = h.type; peers[i].accepts = h.accepts; peers[i].online = true
            if mate != nil { peers[i].pairing = .paired }
        }
        guard mate != nil, let j = paired.firstIndex(where: { $0.id == h.id }) else { return }
        let now = Paired(id: h.id, name: h.name, type: h.type, cert: c.peerCert, ip: c.ip)
        if paired[j] != now { paired[j] = now; save() }
        if first { greet(h.id) }
    }

    private func went(_ id: String, _ c: LinkChannel) {
        lines[id]?.removeAll { $0 === c }
        guard lines[id]?.isEmpty ?? true, let i = peers.firstIndex(where: { $0.id == id }) else { return }
        lines[id] = nil
        withAnimation(Motion.pick(Motion.morph)) {
            if peers[i].pairing == .paired { peers[i].online = false; peers[i].battery = nil } else { endPairing(id); peers.remove(at: i) }
        }
    }

    private func got(_ p: LinkPacket, _ id: String, _ c: LinkChannel) {
        guard let i = peers.firstIndex(where: { $0.id == id }), lines[id]?.contains(where: { $0 === c }) == true else { return }
        if p.type == LinkWire.pair { return pairPacket(p, id, c) }
        // Everything else is for paired devices only.
        guard peers[i].pairing == .paired, paired.first(where: { $0.id == id })?.cert == c.peerCert else { return }
        let name = peers[i].name
        switch p.type {
        case LinkWire.clipboard, LinkWire.clipboardConnect:
            guard P.linkClipboard, let text = p.string("content"), !text.isEmpty, text != current else { return }
            if p.type == LinkWire.clipboardConnect { guard let t = p.int("timestamp"), t > 0, t > changedAt else { return } }
            take(text, from: name)
        case LinkWire.share: shared(p, i, c)
        case LinkWire.battery:
            guard let level = p.int("currentCharge"), (0...100).contains(level) else { peers[i].battery = nil; return }
            peers[i].battery = Int(level); peers[i].charging = p.bool("isCharging")
        case LinkWire.ping:
            show(Peek(symbol: "bell.fill", title: name, detail: String((p.string("message") ?? "Ping").prefix(200))))
        default: break
        }
    }

    // MARK: pairing

    private func setPairing(_ id: String, _ s: Pairing) {
        guard let i = peers.firstIndex(where: { $0.id == id }) else { return }
        withAnimation(Motion.pick(Motion.morph)) { peers[i].pairing = s }
    }
    private func endPairing(_ id: String) { pairClock.removeValue(forKey: id)?.timer.invalidate() }
    private func clock(_ id: String, _ stamp: Int64, _ seconds: TimeInterval) {
        endPairing(id)
        let t = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in MainActor.assumeIsolated {
            self?.endPairing(id); self?.setPairing(id, .none)
        } }
        RunLoop.main.add(t, forMode: .common)
        pairClock[id] = (stamp, t)
    }
    private func code(_ c: LinkChannel, _ stamp: Int64) -> String? { engine.flatMap { LinkWire.code($0.me.cert, c.peerCert, timestamp: stamp) } }

    func pair(_ id: String) {
        guard let p = peers.first(where: { $0.id == id }), p.pairing == .none, let c = lines[id]?.last else { return }
        let stamp = Int64(Date().timeIntervalSince1970)
        guard let code = code(c, stamp) else { return }
        clock(id, stamp, 30)
        setPairing(id, .asking(code: code))
        c.send(LinkPacket(LinkWire.pair, ["pair": true, "timestamp": stamp]))
    }

    func accept(_ id: String) {
        guard let p = peers.first(where: { $0.id == id }), case .asked = p.pairing, let c = lines[id]?.last else { return }
        c.send(LinkPacket(LinkWire.pair, ["pair": true]))
        becomePaired(id, c)
    }

    /// No, or never mind.
    func decline(_ id: String) {
        guard let p = peers.first(where: { $0.id == id }), p.pairing != .paired, p.pairing != .none else { return }
        if case .asked = p.pairing { refused[id] = Date() }
        endPairing(id); setPairing(id, .none)
        lines[id]?.last?.send(LinkPacket(LinkWire.pair, ["pair": false]))
    }

    func unpair(_ id: String) {
        let l = lines[id]
        forget(id)
        l?.last?.send(LinkPacket(LinkWire.pair, ["pair": false])) { _ in l?.forEach { $0.close() } }
        if l?.isEmpty ?? true { peers.removeAll { $0.id == id } }
    }

    private func forget(_ id: String) {
        paired.removeAll { $0.id == id }; save()
        engine?.trust(trust)
        endPairing(id); setPairing(id, .none)
        for t in transfers where t.peer == id { jobs[t.id]?.cancel() }
    }

    private func becomePaired(_ id: String, _ c: LinkChannel) {
        guard let i = peers.firstIndex(where: { $0.id == id }) else { return }
        endPairing(id)
        paired.removeAll { $0.id == id }
        paired.append(Paired(id: id, name: peers[i].name, type: peers[i].type, cert: c.peerCert, ip: c.ip)); save()
        engine?.trust(trust)
        setPairing(id, .paired)
        haptic(.levelChange)
        show(Peek(symbol: "checkmark", title: "Paired with \(peers[i].name)", detail: "What you copy now goes both ways"))
        greet(id)
    }

    private func pairPacket(_ p: LinkPacket, _ id: String, _ c: LinkChannel) {
        guard let i = peers.firstIndex(where: { $0.id == id }) else { return }
        guard p.bool("pair") else {                      // no, or not any more
            if peers[i].pairing == .paired { forget(id) } else { endPairing(id); setPairing(id, .none) }
            return
        }
        switch peers[i].pairing {
        case .asking: becomePaired(id, c)               // our question, answered with yes
        case .asked: break
        case .paired, .none:
            if peers[i].pairing == .paired { forget(id) }   // it forgot us, and asks again
            guard let stamp = p.int("timestamp"), abs(stamp - Int64(Date().timeIntervalSince1970)) < 1800, let code = code(c, stamp),
                  refused[id].map({ Date().timeIntervalSince($0) > 30 }) ?? true else {
                c.send(LinkPacket(LinkWire.pair, ["pair": false])); return
            }
            clock(id, stamp, 25)
            setPairing(id, .asked(code: code))
            if Date().timeIntervalSince(lastAskPeek) > 5 {
                lastAskPeek = Date()
                show(Peek(symbol: "link", title: "\(peers[i].name) wants to pair", detail: "Open to compare the code"), always: true, seconds: 8)
            }
        }
    }

    // MARK: the clipboard

    /// Something was copied here, whatever it was. An older copy on a phone shouldn't replace it later.
    func clipboardMoved() { changedAt = Int64(Date().timeIntervalSince1970 * 1000); current = nil }

    /// Text that's fine to share: not from a password manager, and not in Privacy.
    func copied(_ text: String) {
        current = text
        guard on, P.linkClipboard, !text.isEmpty, text.utf8.count <= LinkWire.clipboardLimit else { return }
        for p in ready where p.accepts.contains(LinkWire.clipboard) { lines[p.id]?.last?.send(LinkPacket(LinkWire.clipboard, ["content": text])) }
    }

    /// On connecting: what's on the clipboard, and since when. The newer one wins.
    private func greet(_ id: String) {
        guard P.linkClipboard, let current, changedAt > 0, current.utf8.count <= LinkWire.clipboardLimit, let p = peers.first(where: { $0.id == id }), p.accepts.contains(LinkWire.clipboardConnect) else { return }
        lines[id]?.last?.send(LinkPacket(LinkWire.clipboardConnect, ["content": current, "timestamp": changedAt]))
    }

    private func take(_ text: String, from name: String) {
        clipboardMoved(); current = text
        setClipboard(text, name)
        came(Peek(symbol: "doc.on.clipboard.fill", title: "Copied on \(name)", detail: Self.oneLine(text)))
    }

    static func oneLine(_ s: String) -> String { String(s.prefix(300)).split(whereSeparator: \.isNewline).joined(separator: " ") }

    // MARK: what they share

    private func arrived(_ a: Arrival) { withAnimation(Motion.pick(Motion.morph)) { arrivals.insert(a, at: 0); if arrivals.count > 12 { arrivals.removeLast() } } }
    func dismiss(_ a: Arrival) { withAnimation(Motion.pick(Motion.morph)) { arrivals.removeAll { $0.id == a.id } } }

    private func shared(_ p: LinkPacket, _ i: Int, _ c: LinkChannel) {
        let name = peers[i].name, id = peers[i].id
        if p.string("filename") != nil {
            guard let engine, jobs.count < 8 else { return }
            let file = LinkWire.cleanFile(p.string("filename") ?? ""), size = p.payloadSize ?? 0
            let t = Transfer(peer: id, incoming: true, title: file, total: max(0, size)), job = LinkEngine.Job()
            jobs[t.id] = job; withAnimation(Motion.pick(Motion.morph)) { transfers.append(t) }
            LinkGlow.shared.begin()
            engine.receive(p, over: c, job: job, progress: progress(t.id)) { [weak self] result in
                DispatchQueue.main.async { MainActor.assumeIsolated {
                    guard let self else { return }
                    self.end(t.id)
                    LinkGlow.shared.end()
                    switch result {
                    case .success(let url): self.landed(url, from: name)
                    case .failure(LinkError.cancelled): break
                    case .failure(let e): self.show(Peek(symbol: "exclamationmark.triangle.fill", title: "\(file) didn't arrive", detail: e.localizedDescription, bad: true), always: true)
                    }
                } }
            }
        } else if let s = p.string("url"), let url = URL(string: s), ["http", "https"].contains(url.scheme?.lowercased()), url.host != nil {
            // Never opened by itself: the button is one click away.
            clipboardMoved(); current = s; setClipboard(s, name)
            arrived(Arrival(from: name, what: .link(url)))
            came(Peek(symbol: "link", title: "Link from \(name)", detail: s))
        } else if let text = p.string("text") ?? p.string("url"), !text.isEmpty {
            clipboardMoved(); current = text; setClipboard(text, name)
            arrived(Arrival(from: name, what: .text(text)))
            came(Peek(symbol: "text.quote", title: "Text from \(name), copied", detail: Self.oneLine(text)))
        }
    }

    /// Files that arrive one after another belong together.
    private func landed(_ url: URL, from name: String) {
        if let a = arrivals.first, a.from == name, case .files(let had) = a.what, Date().timeIntervalSince(a.date) < 20 {
            arrivals[0].what = .files(had + [url]); arrivals[0].date = Date()
        } else { arrived(Arrival(from: name, what: .files([url]))) }
        guard case .files(let all) = arrivals.first?.what else { return }
        came(Peek(symbol: "arrow.down.circle.fill", title: all.count == 1 ? url.lastPathComponent : "\(all.count) files", detail: "From \(name), in Downloads"))
    }

    // MARK: sending

    /// Text or a link straight to one device, whatever the clipboard setting says.
    func send(text: String, to id: String) {
        guard let p = ready.first(where: { $0.id == id }), !text.isEmpty else { return }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let isLink = !t.contains(where: \.isWhitespace) && URL(string: t).map { ["http", "https"].contains($0.scheme?.lowercased()) && $0.host != nil } == true
        haptic()
        lines[id]?.last?.send(LinkPacket(LinkWire.share, [isLink ? "url" : "text": isLink ? t : text])) { ok in
            DispatchQueue.main.async { MainActor.assumeIsolated { [weak self] in self?.sent(ok ? nil : LinkError.notNearby, Self.oneLine(text), to: p.name) } }
        }
    }

    func send(_ item: ClipItem, to id: String) {
        switch item.kind {
        case .file: send(item.filePaths.map { URL(fileURLWithPath: $0) }, to: id)
        case .image:
            guard let f = item.imageFile else { return }
            let d = DateFormatter(); d.locale = Locale(identifier: "en_US_POSIX"); d.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
            send([.init(url: ClipboardModel.folder.appendingPathComponent(f), name: "Image \(d.string(from: item.date)).png")], to: id)
        default: send(text: item.text, to: id)
        }
    }

    /// Whatever is on the clipboard now, because someone pressed the button.
    func sendClipboard(to id: String) {
        let pb = NSPasteboard.general
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty { return send(urls, to: id) }
        if let s = pb.string(forType: .string), !s.isEmpty, s.utf8.count <= LinkWire.clipboardLimit { return send(text: s, to: id) }
        show(Peek(symbol: "doc.on.clipboard", title: "Nothing to send", detail: "Copy some text or a file first", bad: true), always: true)
    }

    func send(_ urls: [URL], to id: String) { send(urls.map { LinkEngine.Outgoing(url: $0, name: $0.lastPathComponent) }, to: id) }

    private func send(_ files: [LinkEngine.Outgoing], to id: String) {
        guard !files.isEmpty, let engine, let p = ready.first(where: { $0.id == id }), let c = lines[id]?.last else { return }
        let title = files.count == 1 ? files[0].name : "\(files.count) files"
        let t = Transfer(peer: id, incoming: false, title: title, total: 0), job = LinkEngine.Job()
        jobs[t.id] = job; withAnimation(Motion.pick(Motion.morph)) { transfers.append(t) }
        let step = steps(t.id)
        engine.send(files, over: c, job: job, progress: { done, total in step(done, total) }) { [weak self] error in
            DispatchQueue.main.async { MainActor.assumeIsolated {
                self?.end(t.id)
                files.forEach { DroppedFiles.letGo($0.url) }
                if (error as? LinkError) != .cancelled { self?.sent(error, title, to: p.name) }
            } }
        }
    }

    private func sent(_ error: Error?, _ what: String, to name: String) {
        if let error { show(Peek(symbol: "exclamationmark.triangle.fill", title: "Couldn't send to \(name)", detail: error.localizedDescription, bad: true), always: true) }
        else { show(Peek(symbol: "paperplane.fill", title: "Sent to \(name)", detail: what)) }
    }

    private func progress(_ id: UUID) -> @Sendable (Int64) -> Void {
        { [weak self] done in DispatchQueue.main.async { MainActor.assumeIsolated { self?.step(id, done, nil) } } }
    }
    private func steps(_ id: UUID) -> @Sendable (Int64, Int64) -> Void {
        { [weak self] done, total in DispatchQueue.main.async { MainActor.assumeIsolated { self?.step(id, done, total) } } }
    }
    private func step(_ id: UUID, _ done: Int64, _ total: Int64?) {
        guard let i = transfers.firstIndex(where: { $0.id == id }) else { return }
        transfers[i].done = done; if let total { transfers[i].total = total }
    }
    private func end(_ id: UUID) { jobs[id] = nil; withAnimation(Motion.pick(Motion.morph)) { transfers.removeAll { $0.id == id } } }
    func cancel(_ t: Transfer) { jobs[t.id]?.cancel() }

    // MARK: showing and keeping

    /// Something from another device is here.
    private func came(_ p: Peek) {
        guard P.linkShow == .glow else { return show(p) }
        peek = p; LinkGlow.shared.flash()
    }

    private func show(_ p: Peek, always: Bool = false, seconds: Double = 3.2) {
        peek = p
        if always || P.linkShow != .off { IslandModel.shared.showPeek(.link, seconds: seconds) }
    }

    private var trust: [String: Data] { Dictionary(paired.map { ($0.id, $0.cert) }, uniquingKeysWith: { $1 }) }
    private var file: URL { store.appendingPathComponent("paired.json") }
    private func load() { paired = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([Paired].self, from: $0) } ?? [] }
    private func save() {
        try? FileManager.default.createDirectory(at: store, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard let d = try? JSONEncoder().encode(paired) else { return }
        try? d.write(to: file, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    #if DEBUG
    /// Made-up devices for pictures of the interface.
    func demo(_ list: [Peer], arrivals a: [Arrival] = [], transfers t: [Transfer] = [], peek p: Peek? = nil) { on = true; peers = list; arrivals = a; transfers = t; peek = p }
    #endif
}
