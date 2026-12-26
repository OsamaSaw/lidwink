// Finding devices, letting them in, and moving files. Knows nothing about the interface:
// it reports what happens, and LinkModel decides what it means.

import Darwin
import Foundation
import Network

final class LinkEngine: NSObject, @unchecked Sendable {
    struct Config: Sendable {
        var hello: LinkHello
        var udpPort = LinkWire.udpPort
        var tcpPorts: ClosedRange<UInt16> = 1716...1764
        var filePorts: ClosedRange<UInt16> = 1739...1764
        /// Tests name each other here instead of calling out to the whole network.
        var onlyTo: [(ip: String, port: UInt16)]?
        var folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
    }
    enum Event: Sendable {
        case up(LinkHello, LinkChannel), down(String, LinkChannel), packet(LinkPacket, String, LinkChannel)
        case outdated(String), failed(String)
    }

    let config: Config
    let me: LinkIdentity
    private let report: @Sendable (Event) -> Void
    private let queue = DispatchQueue(label: "link.net", qos: .utility)
    private let files = DispatchQueue(label: "link.files", qos: .userInitiated, attributes: .concurrent)

    private let lock = NSLock()
    private var trusted: [String: Data] = [:]
    private var hellos: LinkHello
    private var openUntil = Date.distantPast
    private var running = false
    private var shaking = 0
    private var guests = 0
    private var lastByIP: [String: Date] = [:]
    private var lastTried: [String: Date] = [:]
    private var lastUp: [String: Date] = [:]
    private var live: [ObjectIdentifier: LinkChannel] = [:]

    private var tcp: (fd: Int32, port: UInt16)?
    private var udp: Int32 = -1
    private var sources: [DispatchSourceRead] = []
    private var bonjour: LinkBonjour?

    init(config: Config, me: LinkIdentity, report: @escaping @Sendable (Event) -> Void) {
        self.config = config; self.me = me; self.report = report; hellos = config.hello
        super.init()
    }

    var tcpPort: UInt16? { queue.sync { tcp?.port } }
    var hello: LinkHello { lock.withLock { hellos } }
    func rename(_ name: String) { lock.withLock { hellos.name = name } }
    func trust(_ certs: [String: Data]) { lock.withLock { trusted = certs } }
    private func pinned(_ id: String) -> Data? { lock.withLock { trusted[id] } }

    /// New devices are only let in for a while after someone went looking for them. The rest of the
    /// time a stranger on the same Wi-Fi gets no further than their first line.
    func welcome(until: Date) { lock.withLock { openUntil = until } }
    private var welcoming: Bool { lock.withLock { openUntil > Date() } }

    // MARK: on and off

    func start() throws {
        try queue.sync {
            guard !lock.withLock({ running }) else { return }
            let t = try LinkSocket.listen(config.tcpPorts)
            tcp = t
            let accept = DispatchSource.makeReadSource(fileDescriptor: t.fd, queue: queue)
            accept.setEventHandler { [weak self] in while let c = LinkSocket.accept(t.fd) { guard let self else { close(c.fd); return }; self.arrived(c.fd, c.ip) } }
            accept.setCancelHandler { close(t.fd) }
            accept.resume(); sources.append(accept)

            // Shared, so the official KDE Connect app can run at the same time.
            let u = socket(AF_INET, SOCK_DGRAM, 0)
            var on: Int32 = 1
            for option in [SO_REUSEADDR, SO_REUSEPORT, SO_BROADCAST] { setsockopt(u, SOL_SOCKET, option, &on, socklen_t(MemoryLayout<Int32>.size)) }
            _ = fcntl(u, F_SETFL, O_NONBLOCK); _ = fcntl(u, F_SETFD, FD_CLOEXEC)
            _ = LinkSocket.with(LinkSocket.address("0.0.0.0", config.udpPort)) { Darwin.bind(u, $0, $1) }   // without it, others still find us by what we send
            udp = u
            let hear = DispatchSource.makeReadSource(fileDescriptor: u, queue: queue)
            hear.setEventHandler { [weak self] in self?.heard(u) }
            hear.setCancelHandler { close(u) }
            hear.resume(); sources.append(hear)
            lock.withLock { running = true }
            if config.onlyTo == nil {
                let h = hello
                let b = LinkBonjour(id: me.id, name: h.name, type: h.type, port: config.udpPort) { [weak self] ip in self?.announce(to: [ip]) }
                bonjour = b
                DispatchQueue.main.async { b.start() }
            }
        }
    }

    func stop() {
        queue.sync {
            lock.withLock { running = false }
            sources.forEach { $0.cancel() }; sources = []
            tcp = nil; udp = -1
            if let b = bonjour { DispatchQueue.main.async { b.stop() } }
            bonjour = nil
        }
        lock.withLock { Array(live.values) }.forEach { $0.close() }
    }

    // MARK: saying hello

    /// Tells the network this Mac is here; others then connect to it. `known` are the last addresses of paired devices.
    func announce(to known: [String] = [], everyone: Bool = false) {
        queue.async { [self] in
            guard udp >= 0, let port = tcp?.port else { return }
            var targets = known.filter(LinkWire.isLocal).map { ($0, LinkWire.udpPort) }
            if let only = config.onlyTo { targets = only.map { ($0.ip, $0.port) } }
            else if everyone { targets += (["255.255.255.255"] + Self.broadcastAddresses()).map { ($0, LinkWire.udpPort) } }
            let line = hello.packet(tcpPort: port).line
            for (ip, p) in targets {
                _ = line.withUnsafeBytes { raw in LinkSocket.with(LinkSocket.address(ip, p)) { sendto(udp, raw.baseAddress, raw.count, 0, $0, $1) } }
            }
        }
    }

    private static func broadcastAddresses() -> [String] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return [] }
        defer { freeifaddrs(head) }
        var out = Set<String>()
        for i in sequence(first: head, next: { $0?.pointee.ifa_next }) {
            guard let f = i?.pointee, f.ifa_flags & UInt32(IFF_BROADCAST) != 0, f.ifa_flags & UInt32(IFF_UP) != 0,
                  f.ifa_addr?.pointee.sa_family == sa_family_t(AF_INET), let to = f.ifa_dstaddr else { continue }
            out.insert(to.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { LinkSocket.text($0.pointee) })
        }
        return Array(out)
    }

    private func heard(_ fd: Int32) {
        var buf = [UInt8](repeating: 0, count: LinkWire.identityLimit)
        while true {
            var a = sockaddr_in(), n = socklen_t(MemoryLayout<sockaddr_in>.size)
            let got = withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(fd, &buf, buf.count, 0, $0, &n) } }
            guard got > 0 else { return }
            let ip = LinkSocket.text(a)
            guard LinkWire.isLocal(ip), let them = LinkPacket(line: Data(buf[0..<got])).flatMap(LinkHello.init), them.id != me.id,
                  let port = them.tcpPort, (1716...1764).contains(port) || config.onlyTo != nil, allowed(them, ip) else { continue }
            begin { [self] ticket in
                let c = LinkChannel(try LinkSocket.connect(ip, port, timeout: 5), ip: ip), until = Date().addingTimeInterval(10)
                try c.plainWrite(hello.packet(to: them).line, until: until)
                try meet(them, on: c, asServer: true, until: until, ticket)
            }
        }
    }

    private func arrived(_ fd: Int32, _ ip: String) {
        let c = LinkChannel(fd, ip: ip)
        guard LinkWire.isLocal(ip), config.onlyTo != nil || !tooSoon(\.lastByIP, ip, 0.2) else { return c.close() }
        begin { [self] ticket in
            let until = Date().addingTimeInterval(10)
            guard let p = LinkPacket(line: try c.plainLine(limit: LinkWire.identityLimit, until: until)), let them = LinkHello(p), them.id != me.id,
                  p.string("targetDeviceId").map({ $0 == me.id }) ?? true, p.int("targetProtocolVersion").map({ $0 == Int64(LinkWire.version) }) ?? true,
                  allowed(them, nil) else { return c.close() }
            try meet(them, on: c, asServer: false, until: until, ticket)
        }
    }

    /// Runs a handshake on its own thread, a few at a time.
    private func begin(_ work: @escaping @Sendable (Ticket) throws -> Void) {
        let go = lock.withLock { () -> Bool in guard running, shaking < 12 else { return false }; shaking += 1; return true }
        guard go else { return }
        let ticket = Ticket { [weak self] in guard let self else { return }; self.lock.withLock { self.shaking -= 1 } }
        let t = Thread { try? work(ticket); ticket.giveBack() }
        t.name = "link"; t.qualityOfService = .userInitiated; t.stackSize = 1 << 20
        t.start()
    }
    /// A place in the queue, given back once: when the handshake is over, however it went.
    private final class Ticket: @unchecked Sendable {
        private var end: (() -> Void)?
        init(_ end: @escaping () -> Void) { self.end = end }
        func giveBack() { end?(); end = nil }
    }

    private func tooSoon(_ times: ReferenceWritableKeyPath<LinkEngine, [String: Date]>, _ key: String, _ gap: TimeInterval) -> Bool {
        lock.withLock {
            let now = Date()
            if self[keyPath: times].count > 256 { self[keyPath: times] = self[keyPath: times].filter { now.timeIntervalSince($0.value) < 60 } }
            if let t = self[keyPath: times][key], now.timeIntervalSince(t) < gap { return true }
            self[keyPath: times][key] = now
            return false
        }
    }

    private func allowed(_ them: LinkHello, _ ip: String?) -> Bool {
        let known = pinned(them.id) != nil
        guard known || welcoming else { return false }
        guard them.version >= LinkWire.version else { if welcoming { report(.outdated(them.name)) }; return false }
        guard let ip else { return true }
        // They announced themselves. Skip the repeats, and anyone we only just connected to.
        if let up = lock.withLock({ lastUp[them.id] }), Date().timeIntervalSince(up) < 4 { return false }
        return !tooSoon(\.lastTried, them.id + ip, 1)
    }

    // MARK: a connection

    /// From the first plain line to the end of the connection, on one thread.
    private func meet(_ claimed: LinkHello, on c: LinkChannel, asServer: Bool, until: Date, _ ticket: Ticket) throws {
        do {
            let pin = pinned(claimed.id)
            try c.secure(asServer: asServer, me: me, expect: pin, until: until)
            try c.write(hello.packet().line, until: until)
            // What was said in the clear could have been changed on the way. Only this one counts.
            guard let them = LinkPacket(line: try c.line(limit: LinkWire.identityLimit, skip: false, until: until)).flatMap(LinkHello.init),
                  them.id == claimed.id, them.version == claimed.version else { throw LinkError.stranger }
            ticket.giveBack()
            try serve(them, on: c, guest: pin == nil)
        } catch { c.close(); throw error }
    }

    private func serve(_ them: LinkHello, on c: LinkChannel, guest: Bool) throws {
        let ok = lock.withLock { () -> Bool in
            guard running, !guest || guests < 16 else { return false }
            if guest { guests += 1 }
            live[ObjectIdentifier(c)] = c; lastUp[them.id] = Date()
            return true
        }
        guard ok else { throw LinkError.closed }
        report(.up(them, c))
        defer {
            lock.withLock { live[ObjectIdentifier(c)] = nil; if guest { guests -= 1 } }
            c.close(); report(.down(them.id, c))
        }
        var strange = 0
        while true {
            let known = pinned(them.id) == c.peerCert
            let line = try c.line(limit: known ? LinkWire.packetLimit : LinkWire.identityLimit, skip: known, until: .distantFuture)
            if !known { strange += 1; guard strange <= 40 else { throw LinkError.tooLong } }
            guard !line.isEmpty, let p = LinkPacket(line: line) else { continue }
            report(.packet(p, them.id, c))
        }
    }

    // MARK: files

    /// Something being sent or received, which can be stopped.
    final class Job: @unchecked Sendable {
        private let lock = NSLock()
        private var stopped = false, channel: LinkChannel?
        private var last = Date.distantPast
        var isCancelled: Bool { lock.withLock { stopped } }
        func cancel() { lock.withLock { stopped = true; return channel }?.close() }
        func use(_ c: LinkChannel) throws { try lock.withLock { guard !stopped else { throw LinkError.cancelled }; channel = c } }
        /// Ten times a second is enough for a progress bar.
        func due() -> Bool { lock.withLock { let now = Date(); guard now.timeIntervalSince(last) > 0.1 else { return false }; last = now; return true } }
    }

    struct Outgoing: Sendable { var url: URL, name: String }

    func send(_ list: [Outgoing], over c: LinkChannel, job: Job, progress: @escaping @Sendable (Int64, Int64) -> Void, done: @escaping @Sendable (Error?) -> Void) {
        files.async { [self] in
            let temp = FileManager.default.temporaryDirectory.appendingPathComponent("link-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: temp) }
            do {
                var items: [(url: URL, name: String, size: Int64, changed: Date?)] = []
                for f in list {
                    var url = f.url, name = f.name
                    if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true { url = try Self.zip(url, in: temp); name += ".zip" }
                    let v = try url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                    items.append((url, name, Int64(v.fileSize ?? 0), v.contentModificationDate))
                    if job.isCancelled { throw LinkError.cancelled }
                }
                let total = items.reduce(0) { $0 + $1.size }
                var before: Int64 = 0
                for i in items {
                    var p = LinkPacket(LinkWire.share, ["filename": i.name, "numberOfFiles": items.count, "totalPayloadSize": total])
                    if let d = i.changed { p.body["lastModified"] = Int64(d.timeIntervalSince1970 * 1000) }
                    let base = before
                    try sendOne(i.url, size: i.size, packet: &p, over: c, job: job) { progress(base + $0, total) }
                    before += i.size
                }
                progress(total, total); done(nil)
            } catch { done(job.isCancelled ? LinkError.cancelled : error) }
        }
    }

    private func sendOne(_ url: URL, size: Int64, packet: inout LinkPacket, over c: LinkChannel, job: Job, progress: (Int64) -> Void) throws {
        guard let pin = pinned(packetOwner(c)), pin == c.peerCert else { throw LinkError.stranger }
        guard size > 0 else { return try c.sendAndWait(packet) }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let door = try LinkSocket.listen(config.filePorts)
        defer { close(door.fd) }
        packet.payloadSize = size; packet.payloadPort = door.port
        try c.sendAndWait(packet)

        // Anyone may knock on the port. Only the paired device gets the file.
        let until = Date().addingTimeInterval(15)
        var line: LinkChannel?
        while line == nil {
            if job.isCancelled { throw LinkError.cancelled }
            do { try LinkSocket.wait(door.fd, Int16(POLLIN), until: min(until, Date().addingTimeInterval(0.5))) } catch LinkError.timedOut where Date() < until { continue }
            guard let k = LinkSocket.accept(door.fd) else { continue }
            let t = LinkChannel(k.fd, ip: k.ip)
            guard k.ip == c.ip, (try? t.secure(asServer: true, me: me, expect: pin, until: min(until.addingTimeInterval(5), Date().addingTimeInterval(8)))) != nil else { t.close(); continue }
            line = t
        }
        guard let line else { throw LinkError.timedOut }
        defer { line.close() }
        try job.use(line)
        var sent: Int64 = 0
        while sent < size {
            guard let chunk = try file.read(upToCount: Int(min(256 * 1024, size - sent))), !chunk.isEmpty else { throw LinkError.message("\(url.lastPathComponent) changed while it was being sent.") }
            try line.write(chunk, until: Date().addingTimeInterval(30))
            sent += Int64(chunk.count)
            if job.due() { progress(sent) }
        }
        line.finish()
    }

    private func packetOwner(_ c: LinkChannel) -> String { lock.withLock { trusted.first { $0.value == c.peerCert }?.key } ?? "" }

    private static func zip(_ folder: URL, in temp: URL) throws -> URL {
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let out = temp.appendingPathComponent(UUID().uuidString + ".zip"), p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", folder.path, out.path]
        try p.run(); p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw LinkError.message("Couldn't package the folder \(folder.lastPathComponent).") }
        return out
    }

    /// Fetches the file a packet offers into the downloads folder.
    func receive(_ p: LinkPacket, over c: LinkChannel, job: Job, progress: @escaping @Sendable (Int64) -> Void, done: @escaping @Sendable (Result<URL, Error>) -> Void) {
        files.async { [self] in
            let part = config.folder.appendingPathComponent(".\(UUID().uuidString).part")
            do {
                guard let pin = pinned(packetOwner(c)), pin == c.peerCert else { throw LinkError.stranger }
                let name = LinkWire.cleanFile(p.string("filename") ?? "file"), size = p.payloadSize ?? 0
                if let free = try? config.folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage,
                   free > 0, size > free - 500_000_000 { throw LinkError.noRoom }
                guard FileManager.default.createFile(atPath: part.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { throw LinkError.message("Couldn't write to \(config.folder.lastPathComponent).") }
                if size != 0 {
                    guard let port = p.payloadPort, port >= 1024 else { throw LinkError.incomplete }
                    let line = LinkChannel(try LinkSocket.connect(c.ip, port, timeout: 8), ip: c.ip)
                    defer { line.close() }
                    try job.use(line)
                    try line.secure(asServer: false, me: me, expect: pin, until: Date().addingTimeInterval(10))
                    let file = try FileHandle(forWritingTo: part)
                    defer { try? file.close() }
                    var got: Int64 = 0
                    while size < 0 || got < size {
                        guard let d = try line.read(256 * 1024, until: Date().addingTimeInterval(30)) else { break }
                        guard size < 0 || got + Int64(d.count) <= size else { throw LinkError.tooLong }
                        try file.write(contentsOf: d)
                        got += Int64(d.count)
                        // An unknown size can't be checked beforehand, so the disk is watched instead.
                        if size < 0, got % (64 << 20) < Int64(d.count), let free = try? FileManager.default.attributesOfFileSystem(forPath: config.folder.path)[.systemFreeSize] as? Int64, free < 500_000_000 { throw LinkError.noRoom }
                        if job.due() { progress(got) }
                    }
                    guard size < 0 || got == size else { throw LinkError.incomplete }
                }
                done(.success(try Self.settle(part, as: name, in: config.folder, changed: p.int("lastModified"))))
            } catch {
                try? FileManager.default.removeItem(at: part)
                done(.failure(job.isCancelled ? LinkError.cancelled : error))
            }
        }
    }

    /// Gives a finished file its name without ever replacing one, and marks it as downloaded so macOS checks it before opening.
    private static func settle(_ part: URL, as name: String, in folder: URL, changed: Int64?) throws -> URL {
        var part = part
        var v = URLResourceValues()
        v.quarantineProperties = [kLSQuarantineAgentNameKey as String: appName, kLSQuarantineTypeKey as String: kLSQuarantineTypeOtherDownload as String]
        try part.setResourceValues(v)
        var attributes: [FileAttributeKey: Any] = [.posixPermissions: 0o644]
        if let changed, changed > 0, changed < Int64(Date().timeIntervalSince1970 * 1000) { attributes[.modificationDate] = Date(timeIntervalSince1970: Double(changed) / 1000) }
        try? FileManager.default.setAttributes(attributes, ofItemAtPath: part.path)
        let stem = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        for n in 1...9999 {
            let u = folder.appendingPathComponent(n == 1 ? name : "\(stem) \(n)" + (ext.isEmpty ? "" : ".\(ext)"))
            if renamex_np(part.path, u.path, UInt32(RENAME_EXCL)) == 0 { return u }
            guard errno == EEXIST else { throw LinkError.message("Couldn't save \(name).") }
        }
        throw LinkError.message("Couldn't save \(name).")
    }
}

extension LinkChannel {
    func sendAndWait(_ p: LinkPacket) throws {
        let gate = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var fine = false
        send(p) { fine = $0; gate.signal() }
        gate.wait()
        if !fine { throw LinkError.closed }
    }
}

// MARK: - Bonjour

/// Some routers drop broadcasts but pass Bonjour. Main thread only.
private final class LinkBonjour: NSObject, NetServiceDelegate, NetServiceBrowserDelegate, @unchecked Sendable {
    private static let kind = "_kdeconnect._udp."
    private let mine: NetService, browser = NetServiceBrowser(), id: String
    private var found: [NetService] = []
    private let tell: @Sendable (String) -> Void

    init(id: String, name: String, type: String, port: UInt16, tell: @escaping @Sendable (String) -> Void) {
        self.id = id; self.tell = tell
        mine = NetService(domain: "", type: Self.kind, name: id, port: Int32(port))
        mine.setTXTRecord(NetService.data(fromTXTRecord: ["id": Data(id.utf8), "name": Data(name.utf8), "type": Data(type.utf8), "protocol": Data("\(LinkWire.version)".utf8)]))
        super.init()
        browser.delegate = self
    }
    func start() { mine.publish(); browser.searchForServices(ofType: Self.kind, inDomain: "") }
    func stop() { mine.stop(); browser.stop(); found.forEach { $0.stop() }; found = [] }

    func netServiceBrowser(_ b: NetServiceBrowser, didFind s: NetService, moreComing: Bool) {
        guard s.name != id, found.count < 64 else { return }
        found.append(s); s.delegate = self; s.resolve(withTimeout: 5)
    }
    func netServiceBrowser(_ b: NetServiceBrowser, didRemove s: NetService, moreComing: Bool) { found.removeAll { $0 == s } }
    func netServiceDidResolveAddress(_ s: NetService) {
        for d in s.addresses ?? [] where d.count >= MemoryLayout<sockaddr_in>.size {
            let a = d.withUnsafeBytes { $0.loadUnaligned(as: sockaddr_in.self) }
            if a.sin_family == sa_family_t(AF_INET) { tell(LinkSocket.text(a)); return }
        }
    }
}
