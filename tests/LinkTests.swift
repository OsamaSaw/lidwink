// Nearby devices, checked against a separate KDE Connect device written in Python (link_peer.py),
// against impostors, and between two copies of this app. Everything stays on 127.0.0.1, and nothing
// touches the real clipboard, keychain or Downloads folder.
import AppKit
import CryptoKit
import SwiftUI

setvbuf(stdout, nil, _IOLBF, 0)
var passed = 0, failures = 0
/// `run rsa`, `run ec`, `run macs` or `run clipboard` does just that part.
let only = CommandLine.arguments.dropFirst().first
func part(_ s: String) -> Bool { only == nil || only == s }
func check(_ ok: Bool, _ what: String) { if ok { passed += 1 } else { failures += 1; print("FAIL \(what)") } }

final class PyPeer: @unchecked Sendable {
    let p = Process(), to = Pipe(), from = Pipe()
    private let lock = NSLock()
    private var buf = Data(), list: [[String: Any]] = []
    init(_ args: [String]) throws {
        p.executableURL = URL(fileURLWithPath: "/usr/bin/env"); p.arguments = ["python3", "tests/link_peer.py"] + args
        p.standardInput = to; p.standardOutput = from
        from.fileHandleForReading.readabilityHandler = { [weak self] h in
            guard let self else { return }
            let d = h.availableData
            self.lock.withLock {
                self.buf.append(d)
                while let i = self.buf.firstIndex(of: 10) {
                    if let o = (try? JSONSerialization.jsonObject(with: self.buf[self.buf.startIndex..<i])) as? [String: Any] { self.list.append(o) }
                    self.buf = Data(self.buf[(i + 1)...])
                }
            }
        }
        try p.run()
    }
    func tell(_ o: [String: Any]) { to.fileHandleForWriting.write(try! JSONSerialization.data(withJSONObject: o) + [10]) }
    var events: [[String: Any]] { lock.withLock { list } }
    func forget() { lock.withLock { list = [] } }
    func first(_ ev: String, _ also: ([String: Any]) -> Bool = { _ in true }) -> [String: Any]? { events.first { $0["ev"] as? String == ev && also($0) } }
    func packet(_ type: String, _ also: ([String: Any]) -> Bool = { _ in true }) -> [String: Any]? {
        events.first { $0["ev"] as? String == "packet" && $0["type"] as? String == type && also($0["body"] as? [String: Any] ?? [:]) }?["body"] as? [String: Any]
    }
}

MainActor.assumeIsolated {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("link-tests-\(UUID().uuidString)")
    try! fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    P.supportRoot = root.appendingPathComponent("support")
    for k in ["linkClipboard", "linkNotify", "linkShow", "linkName", "linkEnabled"] { P.defaults.removeObject(forKey: k) }

    @MainActor @discardableResult func wait(_ seconds: Double = 6, _ until: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while !until() { if Date() > end { return false }; RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        return true
    }
    @MainActor func pause(_ s: Double) { wait(s) { false } }
    func sha(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }

    // MARK: small parts
    check(LinkWire.validID(String(repeating: "a", count: 32)) && !LinkWire.validID("short") && !LinkWire.validID(String(repeating: "a", count: 31) + "/"), "device ids")
    check(LinkWire.cleanName(" Sam's <Pixel>\u{202E} 9! ") == "Sams Pixel 9", "names are cleaned")
    check(LinkWire.cleanFile("../../etc/pass\u{202E}wd") == "passwd" && LinkWire.cleanFile(".zshrc") == "zshrc" && LinkWire.cleanFile("..") == "file", "file names can't leave the folder, hide or reverse")
    check(["192.168.1.4", "10.0.0.1", "172.16.0.1", "127.0.0.1"].allSatisfy(LinkWire.isLocal) && !["8.8.8.8", "172.32.0.1", "1.2.3", "a.b.c.d", ""].contains(where: LinkWire.isLocal), "only local addresses")
    check(LinkPacket(line: Data("[1]".utf8)) == nil && LinkPacket(line: Data("{\"type\":\"x\",\"payloadSize\":1e300}".utf8)) != nil, "odd JSON doesn't crash")
    check(LinkPacket(line: Data("{\"type\":\"x\",\"body\":{\"v\":\"8\",\"w\":8}}".utf8)).map { $0.int("v") == 8 && $0.int("w") == 8 } == true, "numbers written as text")
    for n in [0, 1, 5, 40, 200] { let saved = LinkIdentity.create(); check(LinkWire.publicKeyInfo(saved.cert.prefix(n)) == nil, "a cut-off certificate is refused") }

    var used: UInt16 = (["ec": 25000, "macs": 27000][only ?? ""] ?? 23000) + (UInt16(CommandLine.arguments.dropFirst(2).first ?? "") ?? 0)      // so parts can run side by side
    @MainActor func node(_ name: String, _ onlyTo: [UInt16]) -> (model: LinkModel, id: LinkIdentity, udp: UInt16, folder: URL, clips: () -> [String]) {
        let m = LinkModel(), saved = LinkIdentity.create(), me = LinkIdentity(saved)!, dir = root.appendingPathComponent(name)
        try! fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let base = used; used += 200
        let box = Box()
        m.identity = { LinkIdentity(saved) }
        m.store = root.appendingPathComponent(name + "-store")
        m.setClipboard = { t, _ in box.list.append(t) }
        m.configure = { c in c.hello.name = name; c.udpPort = base; c.tcpPorts = (base + 1)...(base + 50); c.filePorts = (base + 60)...(base + 120); c.folder = dir; c.onlyTo = onlyTo.map { ("127.0.0.1", $0) } }
        return (m, me, base, dir, { box.list })
    }
    func names(_ dir: URL) -> [String] { ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).sorted() }

    // MARK: with a phone that isn't ours
    for kind in ["rsa", "ec"] where part(kind) {
        print("-- \(kind) phone")
        let a = node("Mac \(kind)", [used + 190]), udp = a.udp + 190
        let der = root.appendingPathComponent("mac-\(kind).der"); try! a.id.cert.write(to: der)
        let phone = try! PyPeer([root.appendingPathComponent("py-\(kind)").path, "\(udp)", "\(udp + 1)", kind, der.path])
        defer { phone.p.terminate() }
        guard wait(20, { phone.first("ready") != nil }) else { check(false, "the test phone started (needs python3 and openssl)"); continue }
        let pid = phone.first("ready")!["id"] as! String, pcert = Data(base64Encoded: phone.first("ready")!["cert"] as! String)!
        let m = a.model
        m.start()
        check(m.on && m.tcpPort != nil, "starts")
        let tcp = Int(m.tcpPort!)
        @MainActor func peer() -> LinkModel.Peer? { m.peers.first { $0.id == pid } }
        @MainActor func dropLine() { phone.tell(["do": "hangup"]); wait { peer()?.online != true }; pause(0.1); phone.forget() }
        func connect() { phone.tell(["do": "connect", "port": tcp, "mac": a.id.id]) }

        // Nobody is looking: a stranger isn't let in.
        connect(); wait { phone.first("refused") != nil }
        check(phone.first("up") == nil && m.peers.isEmpty, "a stranger is turned away while nobody is looking")
        phone.forget()

        m.look()
        check(wait { phone.first("heard") != nil } && (phone.first("heard")?["body"] as? [String: Any])?["tcpPort"] as? Int == tcp, "says hello with its port")
        phone.forget()
        phone.tell(["do": "connect", "port": tcp, "mac": a.id.id, "target": String(repeating: "b", count: 32)])
        wait { phone.first("refused") != nil }
        check(phone.first("up") == nil, "a connection meant for another device is refused")
        phone.forget()

        // The phone connects: it's the TLS server.
        connect()
        check(wait { phone.first("up") != nil && peer()?.online == true }, "connects when the phone calls: \(phone.events)")
        check(phone.first("up")?["server"] as? Bool == true && (phone.first("up")?["cipher"] as? String)?.contains("GCM") == true, "encrypted with a modern cipher")
        check(peer()?.name == "Test Phone" && peer()?.type == "phone" && peer()?.pairing == LinkModel.Pairing.none, "shows its cleaned name, unpaired")
        // Unpaired: nothing but pairing counts.
        phone.tell(["do": "send", "type": "kdeconnect.clipboard", "body": ["content": "evil"]])
        phone.tell(["do": "send", "type": "kdeconnect.share.request", "body": ["url": "https://evil.example"]])
        phone.tell(["do": "offer", "name": "evil.txt", "text": "evil"])
        pause(0.5)
        check(a.clips().isEmpty && m.arrivals.isEmpty && m.transfers.isEmpty && names(a.folder).isEmpty, "an unpaired device can't send anything")
        m.copied("private"); m.send(text: "private", to: pid); pause(0.3)
        check(phone.packet("kdeconnect.clipboard") == nil && phone.packet("kdeconnect.share.request") == nil, "and is sent nothing")
        dropLine()
        check(peer() == nil, "an unpaired device disappears when it leaves")

        // The phone announces: we connect, and we're the TLS server.
        phone.tell(["do": "announce", "port": Int(a.udp)]); pause(0.1)
        if !wait(2, { phone.first("up") != nil }) { pause(4); phone.tell(["do": "announce", "port": Int(a.udp)]) }     // we only just spoke
        check(wait { phone.first("up") != nil && peer()?.online == true }, "connects when the phone announces itself: \(phone.events)")
        check(phone.first("up")?["server"] as? Bool == false && phone.first("wrong target") == nil, "with the roles the other way round")

        // Pairing, refused by the clock, declined, then accepted.
        let now = Int(Date().timeIntervalSince1970)
        phone.tell(["do": "send", "type": "kdeconnect.pair", "body": ["pair": true, "timestamp": now - 4000]])
        check(wait { phone.packet("kdeconnect.pair")?["pair"] as? Bool == false } && peer()?.pairing == LinkModel.Pairing.none, "a stale request is refused")
        phone.forget()
        phone.tell(["do": "send", "type": "kdeconnect.pair", "body": ["pair": true, "timestamp": now]])
        let expected = LinkWire.code(a.id.cert, pcert, timestamp: Int64(now))!
        check(wait { peer()?.pairing == .asked(code: expected) } && expected.count == 8 && m.wantsAttention, "a request shows the code")
        // The same code, worked out with openssl.
        let sh = Process(), out = Pipe(); sh.executableURL = URL(fileURLWithPath: "/bin/sh"); sh.standardOutput = out
        let mine = root.appendingPathComponent("py-\(kind)/me.crt").path
        sh.arguments = ["-c", "cd '\(root.path)'; openssl x509 -inform DER -in '\(der.path)' -pubkey -noout | openssl pkey -pubin -outform DER > k1; openssl x509 -in '\(mine)' -pubkey -noout | openssl pkey -pubin -outform DER > k2; if [ \"$(xxd -p k1 | tr -d '\\n')\" \\> \"$(xxd -p k2 | tr -d '\\n')\" ]; then cat k1 k2; else cat k2 k1; fi > k; printf \(now) >> k; openssl dgst -sha256 -r k | cut -c1-8 | tr a-f A-F"]
        try! sh.run(); sh.waitUntilExit()
        check(String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) == expected, "openssl gets the same code")
        m.accept(pid)
        check(wait { phone.packet("kdeconnect.pair") { $0["pair"] as? Bool == true } != nil } && peer()?.pairing == .paired && m.ready.count == 1, "accepting pairs")

        // The clipboard, both ways.
        m.clipboardMoved(); m.copied("from the Mac é🙂\nline two")
        check(wait { phone.packet("kdeconnect.clipboard") { $0["content"] as? String == "from the Mac é🙂\nline two" } != nil }, "a copy reaches the phone")
        IslandModel.shared.clearPeek()
        phone.tell(["do": "send", "type": "kdeconnect.clipboard", "body": ["content": "from the phone"]])
        check(wait { a.clips().last == "from the phone" }, "and one from the phone gets here")
        check(wait(1) { LinkGlow.shared.lit } && IslandModel.shared.peek == nil, "the border glows, and nothing pops out")
        P.set("peek", "linkShow"); phone.tell(["do": "send", "type": "kdeconnect.ping"])
        phone.tell(["do": "send", "type": "kdeconnect.clipboard", "body": ["content": "popped"]])
        check(wait { a.clips().last == "popped" && IslandModel.shared.peek == .link }, "or it pops out, if that's what you chose")
        P.defaults.removeObject(forKey: "linkShow"); IslandModel.shared.clearPeek()
        let count = a.clips().count
        phone.tell(["do": "send", "type": "kdeconnect.clipboard.connect", "body": ["content": "old", "timestamp": 1000]]); phone.tell(["do": "send", "type": "kdeconnect.clipboard.connect", "body": ["content": "zero", "timestamp": 0]]); pause(0.3)
        check(a.clips().count == count, "an older copy doesn't replace a newer one")
        let big = String(repeating: "0123456789abcdef", count: 40_000)
        phone.tell(["do": "send", "type": "kdeconnect.clipboard", "body": ["content": big]])
        let began = Date()
        check(wait { a.clips().last == big }, "a long text arrives whole")
        if Date().timeIntervalSince(began) > 1 { print("   640 KB of text took \(String(format: "%.1f", Date().timeIntervalSince(began))) s; last events: \(phone.events.suffix(2).map { "\($0)".prefix(200) })") }
        P.set(false, "linkClipboard"); m.copied("not synced"); phone.tell(["do": "send", "type": "kdeconnect.clipboard", "body": ["content": "nor this"]]); pause(0.3)
        check(phone.packet("kdeconnect.clipboard") { $0["content"] as? String == "not synced" } == nil && a.clips().last == big, "sync can be switched off")
        P.defaults.removeObject(forKey: "linkClipboard")
        phone.tell(["do": "send", "type": "kdeconnect.battery", "body": ["currentCharge": 57, "isCharging": true]])
        check(wait { peer()?.battery == 57 && peer()?.charging == true }, "shows its battery")

        // Shared things.
        phone.tell(["do": "send", "type": "kdeconnect.share.request", "body": ["url": "https://kde.org/x?y=1"]])
        check(wait { m.arrivals.first?.what == .link(URL(string: "https://kde.org/x?y=1")!) }, "a link waits to be opened")
        phone.tell(["do": "send", "type": "kdeconnect.share.request", "body": ["url": "file:///etc/passwd"]])
        check(wait { m.arrivals.first?.what == .text("file:///etc/passwd") }, "anything but a web link is only text")
        m.send(text: "https://example.com/a", to: pid); m.send(text: "hello there", to: pid)
        check(wait { phone.packet("kdeconnect.share.request") { $0["url"] as? String == "https://example.com/a" } != nil && phone.packet("kdeconnect.share.request") { $0["text"] as? String == "hello there" } != nil }, "sends links and text")

        // Files from the phone.
        phone.tell(["do": "offer", "name": "../../up.txt", "text": "one", "body": ["lastModified": 1_600_000_000_000]])
        check(wait { names(a.folder).contains("up.txt") }, "a file arrives, inside the folder: \(phone.events.last ?? [:])")
        phone.tell(["do": "offer", "name": "up.txt", "text": "two"])
        check(wait { names(a.folder) == ["up 2.txt", "up.txt"] } && (try? String(contentsOf: a.folder.appendingPathComponent("up.txt"), encoding: .utf8)) == "one", "a second one doesn't replace it")
        let v = try? a.folder.appendingPathComponent("up.txt").resourceValues(forKeys: [.quarantinePropertiesKey, .contentModificationDateKey])
        check(v?.quarantineProperties != nil && v?.contentModificationDate == Date(timeIntervalSince1970: 1_600_000_000), "marked as downloaded, with its own date")
        phone.tell(["do": "send", "type": "kdeconnect.share.request", "body": ["filename": "empty.txt"]])
        check(wait { names(a.folder).contains("empty.txt") }, "an empty file")
        phone.forget()
        phone.tell(["do": "offer", "name": "short.bin", "size": 1000, "claim": 5000]); wait { phone.first("offered") != nil }; wait { m.transfers.isEmpty }
        check(!names(a.folder).contains { $0.contains("short") || $0.hasSuffix(".part") }, "a cut-off file is thrown away")
        phone.forget()
        phone.tell(["do": "offer", "name": "long.bin", "size": 5000, "claim": 1000]); wait { phone.first("offered") != nil }; wait { m.transfers.isEmpty }
        check(!names(a.folder).contains { $0.hasSuffix(".part") } && ((try? Data(contentsOf: a.folder.appendingPathComponent("long.bin")).count) ?? 0) <= 1000, "nothing beyond the promised size is kept")
        phone.forget()
        phone.tell(["do": "offer", "name": "swap.bin", "size": 1000, "who": "other"]); wait { phone.first("offered") != nil }; wait { m.transfers.isEmpty }
        check(!names(a.folder).contains("swap.bin"), "a file from someone with another certificate is refused")
        phone.tell(["do": "offer", "name": "unknown.bin", "size": 300_000, "claim": -1])
        check(wait { (try? Data(contentsOf: a.folder.appendingPathComponent("unknown.bin")).count) == 300_000 }, "a file of unknown size")

        check(wait(LinkGlow.hold + 2) { !LinkGlow.shared.lit }, "the glow goes out, whatever became of the files")

        // Files to the phone, with a stranger trying the port first.
        var rnd = Data(count: 3_000_000); for i in stride(from: 0, to: rnd.count, by: 7) { rnd[i] = UInt8.random(in: 0...255) }
        let f1 = root.appendingPathComponent("photo \(kind).jpg"); try! rnd.write(to: f1)
        phone.forget(); phone.tell(["do": "stage", "set": ["snoop": true]]); m.send([f1], to: pid)
        check(wait(15) { phone.first("file") != nil } && phone.first("file")?["sha"] as? String == sha(rnd) && phone.first("file")?["right"] as? Bool == true, "a file reaches the phone intact: \(phone.events)")
        check(phone.first("snooped")?["got"] as? Int == 0, "the stranger who tried first got nothing")
        check(wait { m.transfers.isEmpty } && m.peek?.bad == false, "and says so")
        // Stopped halfway.
        phone.tell(["do": "stage", "set": ["slow": true]]); phone.forget()
        let f2 = root.appendingPathComponent("huge.bin"); try! Data(count: 60_000_000).write(to: f2); m.send([f2], to: pid)
        wait { (m.transfers.first?.done ?? 0) > 0 }; if let t = m.transfers.first { m.cancel(t) }
        check(wait { m.transfers.isEmpty } && peer()?.online == true, "a send can be stopped, and the connection stays")
        phone.tell(["do": "stage", "set": [:]])

        // Impostors. The real phone goes away and someone else says they're it.
        dropLine()
        check(peer()?.online == false && peer()?.pairing == .paired, "a paired device stays in the list when it leaves")
        m.closeDoor()
        let attacks: [(String, [String: Any])] = [("another certificate", ["who": "other"]), ("another id once encrypted", ["inner": String(repeating: "c", count: 32)])]
            + (kind == "ec" ? [("the phone's own certificate but not its key", ["who": "forged"])] : [])
        for (what, set) in attacks {
            for calls in [true, false] {
                phone.forget(); phone.tell(["do": "stage", "set": set])
                if calls { connect() } else { pause(4.1); phone.tell(["do": "announce", "port": Int(a.udp)]) }
                wait(8) { phone.first("refused") != nil || phone.first("down") != nil }
                pause(0.2)
                check(peer()?.online == false, "refused, \(calls ? "calling" : "announcing"): \(what)")
                check(phone.packet("kdeconnect.clipboard.connect") == nil, "and given nothing: \(what)")
            }
        }
        phone.tell(["do": "stage", "set": [:]]); phone.forget()

        // Rubbish at the door.
        for (junk, times) in [("GET / HTTP/1.1\r\n\r\n", 1), ("{\"type\":\"kdeconnect.identity\"}\n", 1), ("x", 100_000)] {
            phone.forget(); phone.tell(["do": "raw", "port": tcp, "data": Data(junk.utf8).base64EncodedString(), "times": times])
            check(wait { phone.first("raw") != nil } && phone.first("raw")?["closed"] as? Bool == true, "rubbish gets hung up on")
        }

        // The real one is let back in, though nobody is looking for new devices, and hears what was copied meanwhile.
        m.clipboardMoved(); m.copied("while you were away")
        phone.forget(); connect()
        check(wait { peer()?.online == true && phone.packet("kdeconnect.clipboard.connect")?["content"] as? String == "while you were away" }, "the paired phone comes back by itself and catches up")
        // A restart remembers it.
        m.stop(); wait { phone.first("down") != nil }; m.start(); pause(0.1); phone.forget()
        phone.tell(["do": "connect", "port": Int(m.tcpPort ?? 0), "mac": a.id.id])
        check(wait { peer()?.online == true && peer()?.pairing == .paired }, "a restart remembers the pairing")
        check((try? fm.attributesOfItem(atPath: m.store.appendingPathComponent("paired.json").path))?[.posixPermissions] as? Int == 0o600, "in a file only this account can read")
        phone.tell(["do": "send", "type": "kdeconnect.pair", "body": ["pair": false]])
        check(wait { m.ready.isEmpty }, "the phone can unpair")
        let had = a.clips().count
        phone.tell(["do": "send", "type": "kdeconnect.clipboard", "body": ["content": "after"]]); pause(0.3)
        check(a.clips().count == had, "and then isn't listened to")
        m.stop()
        check(!m.on && m.peers.isEmpty, "stops")
    }

    // MARK: two Macs
    if part("macs") {
    print("-- two Macs")
    let a = node("Desk", [used + 200]), b = node("Laptop", [a.udp])
    a.model.start(); b.model.start(); a.model.look(); b.model.look()
    check(wait(12) { a.model.peers.first?.online == true && b.model.peers.first?.online == true }, "find each other, both calling at once")
    pause(0.5)
    check(a.model.peers.first?.online == true && b.model.peers.first?.online == true && a.model.peers.count == 1, "and stay connected, once")
    a.model.pair(b.id.id)
    check(wait { if case .asked = b.model.peers.first?.pairing { return true }; return false }, "one asks")
    if case .asking(let x) = a.model.peers.first?.pairing, case .asked(let y) = b.model.peers.first?.pairing { check(x == y && x.count == 8, "both show the same code") } else { check(false, "both show a code") }
    b.model.decline(a.id.id)
    check(wait { a.model.peers.first?.pairing == LinkModel.Pairing.none }, "a no is heard")
    b.model.pair(a.id.id); wait { if case .asked = a.model.peers.first?.pairing { return true }; return false }; a.model.accept(b.id.id)
    check(wait { a.model.ready.count == 1 && b.model.ready.count == 1 }, "a yes pairs both")
    a.model.clipboardMoved(); a.model.copied("over here")
    check(wait { b.clips().last == "over here" }, "copy on one, paste on the other")
    b.model.clipboardMoved(); b.model.copied("and back")
    check(wait { a.clips().last == "and back" }, "and back")
    pause(0.5)
    check(a.clips() == ["and back"] && b.clips() == ["over here"], "without echoing")

    let folder = root.appendingPathComponent("Trip"); try! fm.createDirectory(at: folder, withIntermediateDirectories: true)
    try! Data("x".utf8).write(to: folder.appendingPathComponent("a.txt"))
    let big = root.appendingPathComponent("big.bin"), none = root.appendingPathComponent("none.txt"); var data = Data(count: 80_000_000); data.withUnsafeMutableBytes { arc4random_buf($0.baseAddress!, $0.count) }
    try! data.write(to: big); try! Data().write(to: none)
    let t0 = Date()
    a.model.send([big, folder, none], to: b.id.id)
    check(wait(40) { names(b.folder) == ["Trip.zip", "big.bin", "none.txt"] && a.model.transfers.isEmpty }, "several files, a folder and an empty one: \(names(b.folder))")
    print("   80 MB in \(String(format: "%.1f", Date().timeIntervalSince(t0))) s")
    check((try? Data(contentsOf: b.folder.appendingPathComponent("big.bin"))) == data, "the big one is intact")
    check(wait { if case .files(let f) = b.model.arrivals.first?.what { return f.count == 3 }; return false }, "listed as one arrival")
    a.model.send([root.appendingPathComponent("gone.txt")], to: b.id.id)
    check(wait { a.model.peek?.bad == true }, "a missing file says so")
    a.model.unpair(b.id.id)
    check(wait { b.model.ready.isEmpty && a.model.ready.isEmpty }, "unpairing one unpairs both")
    a.model.stop(); b.model.stop()

    }

    // MARK: what leaves the clipboard
    if part("clipboard") {
    print("-- clipboard")
    let pb = NSPasteboard(name: NSPasteboard.Name("link-test-\(UUID().uuidString)")), clip = ClipboardModel.shared, shared = LinkModel.shared
    ClipboardModel.testFolder = root.appendingPathComponent("clips"); try? fm.createDirectory(at: ClipboardModel.testFolder!, withIntermediateDirectories: true)
    P.set(false, "clipboardHistory"); defer { P.defaults.removeObject(forKey: "clipboardHistory") }
    @MainActor func put(_ s: String, _ types: [String] = []) { pb.clearContents(); pb.setString(s, forType: .string); for t in types { pb.setString("", forType: .init(t)) }; clip.poll(pb) }
    put("ordinary"); check(shared.current == "ordinary", "an ordinary copy may be shared")
    for t in ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "com.agilebits.onepassword"] { put("ordinary"); put("secret", [t]); check(shared.current == nil, "\(t) stays here") }
    Activities.shared.privacy = true; put("while private"); check(shared.current == nil, "nothing is shared in Privacy"); Activities.shared.privacy = false
    pb.clearContents(); pb.writeObjects([root as NSURL]); clip.poll(pb); check(shared.current == nil, "a copied file isn't sent as its name")
    pb.releaseGlobally()
    }

    print("\(passed) ok, \(failures) failed")
    exit(failures == 0 ? 0 : 1)
}

final class Box { var list: [String] = [] }
