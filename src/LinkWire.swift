// The KDE Connect protocol, version 8: packets, this Mac's identity, and the encrypted channel.
//
// Written from the public protocol description and from watching how other clients behave.
// Two things are unusual about it. The connection starts in the clear, with each side saying who it
// is, and turns into TLS halfway. And the roles are swapped: whoever opened the connection acts as
// the TLS server. Network.framework can't do either, so this uses Secure Transport on a plain socket.
//
// Certificates are self-signed. Nobody vouches for them; trust comes from two people comparing a
// short code once, after which only that exact certificate is let in.

import CryptoKit
import Darwin
import Foundation
import Security

enum LinkWire {
    static let version = 8
    static let udpPort: UInt16 = 1716
    static let identityLimit = 64 * 1024          // before anyone is trusted
    static let packetLimit = 8 * 1024 * 1024      // from a paired device
    static let clipboardLimit = 1024 * 1024

    static let identity = "kdeconnect.identity", pair = "kdeconnect.pair", ping = "kdeconnect.ping"
    static let share = "kdeconnect.share.request", shareUpdate = "kdeconnect.share.request.update"
    static let clipboard = "kdeconnect.clipboard", clipboardConnect = "kdeconnect.clipboard.connect"
    static let battery = "kdeconnect.battery"
    static let incoming = [clipboard, clipboardConnect, share, shareUpdate, ping, battery]
    static let outgoing = [clipboard, clipboardConnect, share, shareUpdate, ping]

    static func validID(_ s: String) -> Bool {
        (32...38).contains(s.utf8.count) && s.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95 }
    }

    /// A name another device gave itself, made safe to show and to send.
    static func cleanName(_ s: String) -> String {
        let banned = Set("\"',;:.!?()[]<>".unicodeScalars)
        var out = String.UnicodeScalarView()
        for u in s.unicodeScalars where !banned.contains(u) && !invisible(u) { out.append(u) }
        return String(String(out).trimmingCharacters(in: .whitespacesAndNewlines).prefix(32))
    }

    /// Control characters, and the ones that make text run backwards ("gpj.exe" shown as "exe.jpg").
    static func invisible(_ u: Unicode.Scalar) -> Bool {
        switch u.value {
        case 0...0x1F, 0x7F...0x9F, 0x200B...0x200F, 0x2028...0x202E, 0x2060...0x2069, 0xFEFF: return true
        default: return false
        }
    }

    static func cleanFile(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        for u in s.unicodeScalars where !invisible(u) { out.append(u) }
        return SafeName.file(String(out))
    }

    /// The eight characters both people compare. Same on both sides, whoever asked.
    static func code(_ certA: Data, _ certB: Data, timestamp: Int64) -> String? {
        guard let a = publicKeyInfo(certA), let b = publicKeyInfo(certB) else { return nil }
        let (first, second) = a.lexicographicallyPrecedes(b) ? (b, a) : (a, b)
        let hash = SHA256.hash(data: Data(first + second) + Data(String(timestamp).utf8))
        return hash.prefix(4).map { String(format: "%02X", $0) }.joined()
    }

    /// The SubjectPublicKeyInfo inside a certificate, header included.
    static func publicKeyInfo(_ cert: Data) -> [UInt8]? {
        let d = [UInt8](cert)
        // One DER element: where it starts, where its contents start, and where it ends.
        func element(_ at: Int, _ end: Int) -> (body: Int, end: Int)? {
            guard at >= 0, at + 2 <= end else { return nil }
            var n = Int(d[at + 1]), body = at + 2
            if n >= 0x80 {
                let count = n & 0x7F
                guard (1...3).contains(count), body + count <= end else { return nil }
                n = d[body..<body + count].reduce(0) { $0 << 8 | Int($1) }; body += count
            }
            return n <= end - body ? (body, body + n) : nil
        }
        guard let whole = element(0, d.count), let tbs = element(whole.body, whole.end) else { return nil }
        var at = tbs.body
        if at < tbs.end, d[at] == 0xA0 { guard let v = element(at, tbs.end) else { return nil }; at = v.end }
        for _ in 0..<5 { guard let e = element(at, tbs.end) else { return nil }; at = e.end }   // serial, algorithm, issuer, dates, subject
        guard let key = element(at, tbs.end), d[at] == 0x30 else { return nil }
        return Array(d[at..<key.end])
    }

    /// Only addresses on a local network. Anything else has no business here.
    static func isLocal(_ ip: String) -> Bool {
        let p = ip.split(separator: ".", omittingEmptySubsequences: false).compactMap { UInt8($0) }
        guard p.count == 4 else { return false }
        switch (p[0], p[1]) {
        case (10, _), (127, _), (192, 168), (169, 254): return true
        case (172, 16...31), (100, 64...127): return true
        default: return false
        }
    }
}

enum LinkError: LocalizedError, Equatable {
    case closed, timedOut, tooLong, stranger, noPort, notNearby, cancelled, incomplete, noRoom, tls(Int32), message(String)
    var errorDescription: String? {
        switch self {
        case .closed: return "The connection closed."
        case .timedOut: return "It didn't answer in time."
        case .tooLong: return "It sent more than expected."
        case .stranger: return "It isn't the device you paired with."
        case .noPort: return "No free network port."
        case .notNearby: return "It isn't connected right now."
        case .cancelled: return "Cancelled."
        case .incomplete: return "The file didn't arrive completely."
        case .noRoom: return "There isn't enough space on this Mac."
        case .tls(let s): return "The secure connection failed (\(s))."
        case .message(let m): return m
        }
    }
}

// MARK: - Packets

/// One line of JSON. Read leniently: some clients send numbers as text.
struct LinkPacket: @unchecked Sendable {
    var type: String
    var body: [String: Any]
    var payloadSize: Int64?
    var payloadPort: UInt16?

    init(_ type: String, _ body: [String: Any] = [:]) { self.type = type; self.body = body }

    init?(line: Data) {
        guard let o = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any], let type = o["type"] as? String else { return nil }
        self.type = type
        body = o["body"] as? [String: Any] ?? [:]
        payloadSize = Self.integer(o["payloadSize"])
        payloadPort = Self.integer((o["payloadTransferInfo"] as? [String: Any])?["port"]).flatMap { UInt16(exactly: $0) }
    }

    var line: Data {
        var o: [String: Any] = ["id": Int64(Date().timeIntervalSince1970 * 1000), "type": type, "body": body]
        if let payloadSize, let payloadPort { o["payloadSize"] = payloadSize; o["payloadTransferInfo"] = ["port": Int(payloadPort)] }
        return ((try? JSONSerialization.data(withJSONObject: o, options: .withoutEscapingSlashes)) ?? Data("{}".utf8)) + [0x0A]
    }

    private static func integer(_ v: Any?) -> Int64? {
        if let s = v as? String { return Int64(s) }
        guard let n = v as? NSNumber else { return nil }
        return Int64(exactly: n) ?? Int64(exactly: n.doubleValue.rounded(.towardZero))
    }
    func string(_ key: String) -> String? { body[key] as? String }
    func int(_ key: String) -> Int64? { Self.integer(body[key]) }
    func bool(_ key: String) -> Bool { (body[key] as? NSNumber)?.boolValue ?? (body[key] as? String == "true") }
    func list(_ key: String) -> [String] { (body[key] as? [Any])?.compactMap { $0 as? String } ?? [] }
}

/// What a device says about itself.
struct LinkHello: Equatable, Sendable {
    var id: String, name: String, type: String, version: Int
    var accepts: Set<String>
    var tcpPort: UInt16?

    init(id: String, name: String, type: String) {
        self.id = id; self.name = name; self.type = type; version = LinkWire.version; accepts = Set(LinkWire.incoming)
    }

    init?(_ p: LinkPacket) {
        guard p.type == LinkWire.identity, let id = p.string("deviceId"), LinkWire.validID(id) else { return nil }
        let name = LinkWire.cleanName(p.string("deviceName") ?? "")
        guard !name.isEmpty, let v = p.int("protocolVersion"), (1...1000).contains(v) else { return nil }
        self.id = id; self.name = name; version = Int(v)
        let t = p.string("deviceType") ?? "desktop"
        type = ["phone", "tablet", "laptop", "tv"].contains(t) ? t : "desktop"
        accepts = Set(p.list("incomingCapabilities").prefix(200))
        tcpPort = p.int("tcpPort").flatMap { UInt16(exactly: $0) }
    }

    func packet(tcpPort: UInt16? = nil, to target: LinkHello? = nil) -> LinkPacket {
        var b: [String: Any] = ["deviceId": id, "deviceName": name, "deviceType": type, "protocolVersion": version,
                                "incomingCapabilities": LinkWire.incoming, "outgoingCapabilities": LinkWire.outgoing]
        if let tcpPort { b["tcpPort"] = Int(tcpPort) }
        if let target { b["targetDeviceId"] = target.id; b["targetProtocolVersion"] = target.version }
        return LinkPacket(LinkWire.identity, b)
    }
}

// MARK: - Who this Mac is

struct LinkIdentity: @unchecked Sendable {
    struct Saved: Codable, Equatable { var id: String, key: Data, cert: Data }
    let saved: Saved
    let sec: SecIdentity
    var id: String { saved.id }
    var cert: Data { saved.cert }

    init?(_ s: Saved) {
        let attributes = [kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom, kSecAttrKeyClass: kSecAttrKeyClassPrivate, kSecAttrKeySizeInBits: 256] as CFDictionary
        guard LinkWire.validID(s.id), let cert = SecCertificateCreateWithData(nil, s.cert as CFData),
              let key = SecKeyCreateWithData(s.key as CFData, attributes, nil),
              let sec = SecIdentityCreate(nil, cert, key) else { return nil }
        saved = s; self.sec = sec
    }

    static func create() -> Saved {
        let id = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased(), key = P256.Signing.PrivateKey()
        let cert = CDPIdentity.makeCertificate(key: key, commonName: id, organization: "KDE", unit: "KDE Connect",
                                               from: Date().addingTimeInterval(-365 * 86_400), days: 11 * 365)
        return Saved(id: id, key: key.x963Representation, cert: Data(cert))
    }

    // Kept in the login keychain: with it, someone could pass for this Mac.
    nonisolated(unsafe) static var service = P.bundleID + ".link"
    private static var query: [CFString: Any] { [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "identity"] }

    /// Nil when the keychain can't be read, rather than quietly becoming a new device and losing every pairing.
    static func fromKeychain() -> LinkIdentity? {
        var q = query; q[kSecReturnData] = true
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecSuccess, let d = out as? Data, let s = try? JSONDecoder().decode(Saved.self, from: d), let me = LinkIdentity(s) { return me }
        guard status == errSecItemNotFound || status == errSecSuccess else { return nil }
        let fresh = create()
        guard let me = LinkIdentity(fresh), let data = try? JSONEncoder().encode(fresh) else { return nil }
        SecItemDelete(query as CFDictionary)
        var add = query; add[kSecValueData] = data; add[kSecAttrLabel] = "Lidwink nearby devices"
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess ? me : nil
    }
}

// MARK: - Sockets

enum LinkSocket {
    static func prepare(_ fd: Int32) {
        var on: Int32 = 1, idle: Int32 = 15, every: Int32 = 5, count: Int32 = 4
        let n = socklen_t(MemoryLayout<Int32>.size)
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, n)
        setsockopt(fd, SOL_SOCKET, SO_KEEPALIVE, &on, n)
        setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &on, n)
        setsockopt(fd, IPPROTO_TCP, TCP_KEEPALIVE, &idle, n)
        setsockopt(fd, IPPROTO_TCP, TCP_KEEPINTVL, &every, n)
        setsockopt(fd, IPPROTO_TCP, TCP_KEEPCNT, &count, n)
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
    }

    static func address(_ ip: String, _ port: UInt16) -> sockaddr_in {
        var a = sockaddr_in()
        a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size); a.sin_family = sa_family_t(AF_INET); a.sin_port = port.bigEndian
        a.sin_addr.s_addr = inet_addr(ip)
        return a
    }
    static func text(_ a: sockaddr_in) -> String {
        var addr = a.sin_addr, buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        return inet_ntop(AF_INET, &addr, &buf, socklen_t(buf.count)).map { String(cString: $0) } ?? ""
    }
    static func with<T>(_ a: sockaddr_in, _ body: (UnsafePointer<sockaddr>, socklen_t) -> T) -> T {
        var a = a
        return withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
    }

    static func listen(_ ports: ClosedRange<UInt16>) throws -> (fd: Int32, port: UInt16) {
        for port in ports {
            let fd = socket(AF_INET, SOCK_STREAM, 0)
            guard fd >= 0 else { throw LinkError.noPort }
            if with(address("0.0.0.0", port), { Darwin.bind(fd, $0, $1) }) == 0, Darwin.listen(fd, 16) == 0 { prepare(fd); return (fd, port) }
            close(fd)
        }
        throw LinkError.noPort
    }

    static func accept(_ fd: Int32) -> (fd: Int32, ip: String)? {
        var a = sockaddr_in(), n = socklen_t(MemoryLayout<sockaddr_in>.size)
        let c = withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.accept(fd, $0, &n) } }
        guard c >= 0 else { return nil }
        prepare(c)
        return (c, text(a))
    }

    static func connect(_ ip: String, _ port: UInt16, timeout: TimeInterval) throws -> Int32 {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw LinkError.closed }
        prepare(fd)
        do {
            if with(address(ip, port), { Darwin.connect(fd, $0, $1) }) != 0 {
                guard errno == EINPROGRESS else { throw LinkError.closed }
                try wait(fd, Int16(POLLOUT), until: Date().addingTimeInterval(timeout))
                var err: Int32 = 0, n = socklen_t(MemoryLayout<Int32>.size)
                getsockopt(fd, SOL_SOCKET, SO_ERROR, &err, &n)
                guard err == 0 else { throw LinkError.closed }
            }
            return fd
        } catch { close(fd); throw error }
    }

    static func wait(_ fd: Int32, _ events: Int16, until: Date) throws {
        while true {
            let left = until.timeIntervalSinceNow
            guard left > 0 else { throw LinkError.timedOut }
            var p = pollfd(fd: fd, events: events, revents: 0)
            let r = poll(&p, 1, Int32(min(left * 1000 + 1, 60_000)))
            if r > 0 { return }
            if r < 0, errno != EINTR { throw LinkError.closed }
        }
    }
}

// MARK: - The channel

/// What Secure Transport reads and writes through.
private final class LinkPipe { let fd: Int32; var wantsWrite = false; init(_ fd: Int32) { self.fd = fd } }

private let linkRead: SSLReadFunc = { ref, data, length in
    let pipe = Unmanaged<LinkPipe>.fromOpaque(ref).takeUnretainedValue(), want = length.pointee
    var got = 0
    while got < want {
        let n = recv(pipe.fd, data + got, want - got, 0)
        if n > 0 { got += n; continue }
        length.pointee = got
        if n == 0 { return errSSLClosedGraceful }
        if errno == EINTR { continue }
        pipe.wantsWrite = false
        return errno == EAGAIN ? errSSLWouldBlock : errSSLClosedAbort
    }
    length.pointee = got
    return noErr
}

private let linkWrite: SSLWriteFunc = { ref, data, length in
    let pipe = Unmanaged<LinkPipe>.fromOpaque(ref).takeUnretainedValue(), want = length.pointee
    var sent = 0
    while sent < want {
        let n = Darwin.send(pipe.fd, data + sent, want - sent, 0)
        if n > 0 { sent += n; continue }
        if n < 0, errno == EINTR { continue }
        length.pointee = sent
        pipe.wantsWrite = true
        return n < 0 && errno == EAGAIN ? errSSLWouldBlock : errSSLClosedAbort
    }
    length.pointee = sent
    return noErr
}

/// One connection. Reading happens on its own thread; writing on a queue. The lock is only held
/// for calls that return at once, never while waiting for the network.
final class LinkChannel: @unchecked Sendable {
    let ip: String
    private(set) var peerCert = Data()
    let opened = Date()
    private let pipe: LinkPipe
    private var tls: SSLContext?
    private let lock = NSLock()
    private var shut = false
    private var pending = Data()
    private let out = DispatchQueue(label: "link.out", qos: .userInitiated)

    /// Takes over the socket.
    init(_ fd: Int32, ip: String) { pipe = LinkPipe(fd); self.ip = ip }
    deinit { Darwin.close(pipe.fd) }

    var isClosed: Bool { lock.withLock { shut } }

    /// Wakes whoever is waiting. The socket itself goes away with the last reference, so its number can't be reused under a waiting thread.
    func close(politely: Bool = false) {
        lock.withLock {
            guard !shut else { return }
            shut = true
            if politely, let tls { SSLClose(tls) }
        }
        shutdown(pipe.fd, politely ? SHUT_WR : SHUT_RDWR)
    }

    // MARK: in the clear, only for the first line

    func plainLine(limit: Int, until: Date) throws -> Data {
        var line = Data(), byte: UInt8 = 0
        while true {                       // one at a time: what follows belongs to TLS
            let n = recv(pipe.fd, &byte, 1, 0)
            if n == 1 {
                if byte == 0x0A { return line }
                guard line.count < limit else { throw LinkError.tooLong }
                line.append(byte)
            } else if n < 0, errno == EAGAIN { try LinkSocket.wait(pipe.fd, Int16(POLLIN), until: until) }
            else if n < 0, errno == EINTR { continue }
            else { throw LinkError.closed }
        }
    }

    func plainWrite(_ d: Data, until: Date) throws {
        var at = 0
        while at < d.count {
            let n = d.withUnsafeBytes { Darwin.send(pipe.fd, $0.baseAddress! + at, d.count - at, 0) }
            if n > 0 { at += n }
            else if n < 0, errno == EAGAIN { try LinkSocket.wait(pipe.fd, Int16(POLLOUT), until: until) }
            else if n < 0, errno == EINTR { continue }
            else { throw LinkError.closed }
        }
    }

    // MARK: TLS

    /// `expect` is the certificate from pairing. With nil, any certificate is taken, but there must be one.
    func secure(asServer: Bool, me: LinkIdentity, expect: Data?, until: Date) throws {
        guard let ctx = SSLCreateContext(nil, asServer ? .serverSide : .clientSide, .streamType) else { throw LinkError.closed }
        func ok(_ s: OSStatus) throws { if s != noErr { throw LinkError.tls(s) } }
        try ok(SSLSetIOFuncs(ctx, linkRead, linkWrite))
        try ok(SSLSetConnection(ctx, Unmanaged.passUnretained(pipe).toOpaque()))
        try ok(SSLSetProtocolVersionMin(ctx, .tlsProtocol12))
        try ok(SSLSetProtocolVersionMax(ctx, .tlsProtocol12))
        let suites: [SSLCipherSuite] = [TLS_ECDHE_ECDSA_WITH_AES_256_GCM_SHA384, TLS_ECDHE_ECDSA_WITH_AES_128_GCM_SHA256,
                                        TLS_ECDHE_RSA_WITH_AES_256_GCM_SHA384, TLS_ECDHE_RSA_WITH_AES_128_GCM_SHA256].map { SSLCipherSuite($0) }
        try ok(SSLSetEnabledCiphers(ctx, suites, suites.count))
        try ok(SSLSetCertificate(ctx, [me.sec] as CFArray))
        if asServer { try ok(SSLSetClientSideAuthenticate(ctx, .alwaysAuthenticate)) }
        // Stop at the other side's certificate, so it's checked here and not by the system's list of authorities.
        try ok(SSLSetSessionOption(ctx, asServer ? .breakOnClientAuth : .breakOnServerAuth, true))
        lock.withLock { tls = ctx }

        while true {
            let status = lock.withLock { shut ? errSSLClosedAbort : SSLHandshake(ctx) }
            switch status {
            case noErr:
                guard !peerCert.isEmpty else { throw LinkError.stranger }
                return
            case errSSLWouldBlock:
                try LinkSocket.wait(pipe.fd, Int16(pipe.wantsWrite ? POLLOUT : POLLIN), until: until)
            case errSSLPeerAuthCompleted:
                var trust: SecTrust?
                SSLCopyPeerTrust(ctx, &trust)
                guard let trust, let leaf = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first else { throw LinkError.stranger }
                let der = SecCertificateCopyData(leaf) as Data
                guard expect == nil || expect == der else { throw LinkError.stranger }
                peerCert = der
            default: throw LinkError.tls(status)
            }
        }
    }

    /// Nil at a proper end. An abrupt one throws.
    func read(_ max: Int, until: Date) throws -> Data? {
        var buf = [UInt8](repeating: 0, count: max)
        while true {
            var n = 0
            let status: OSStatus = lock.withLock { guard !shut, let tls else { return errSSLClosedAbort }; return SSLRead(tls, &buf, max, &n) }
            if n > 0 { return Data(buf[0..<n]) }
            switch status {
            case noErr: continue
            case errSSLWouldBlock: try LinkSocket.wait(pipe.fd, Int16(POLLIN), until: until)
            case errSSLClosedGraceful: return nil
            default: throw LinkError.closed
            }
        }
    }

    /// The next line. One that's too long is skipped if `skip`, else it ends the connection.
    func line(limit: Int, skip: Bool, until: Date) throws -> Data {
        var searched = 0, skipping = false
        while true {
            if let i = pending[(pending.startIndex + searched)...].firstIndex(of: 0x0A) {
                let line = Data(pending[pending.startIndex..<i])
                pending = Data(pending[(i + 1)...])
                if skipping { skipping = false; searched = 0; continue }
                guard line.count <= limit else { if skip { searched = 0; continue }; throw LinkError.tooLong }
                return line
            }
            if pending.count > limit { guard skip else { throw LinkError.tooLong }; skipping = true }
            if skipping { pending = Data() }
            searched = pending.count
            guard let more = try read(64 * 1024, until: until) else { throw LinkError.closed }
            pending.append(more)
        }
    }

    func write(_ d: Data, until: Date) throws {
        var at = 0
        try d.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            while true {
                var n = 0
                let status: OSStatus = lock.withLock {
                    guard !shut, let tls else { return errSSLClosedAbort }
                    return SSLWrite(tls, raw.baseAddress.map { $0 + at }, d.count - at, &n)
                }
                at += n
                if status == noErr { if at >= d.count { return } }
                else if status == errSSLWouldBlock { try LinkSocket.wait(pipe.fd, Int16(POLLOUT), until: until) }
                else { throw LinkError.closed }
            }
        }
    }

    /// Sends in order, off the calling thread. A device that stops listening gets disconnected.
    func send(_ p: LinkPacket, done: (@Sendable (Bool) -> Void)? = nil) {
        out.async { [self] in
            do { try write(p.line, until: Date().addingTimeInterval(20)); done?(true) } catch { close(); done?(false) }
        }
    }

    /// After the last byte of a file: waits for the other side to finish reading, so nothing is cut off.
    func finish() {
        close(politely: true)
        let end = Date().addingTimeInterval(10)
        var buf = [UInt8](repeating: 0, count: 1024)
        while (try? LinkSocket.wait(pipe.fd, Int16(POLLIN), until: end)) != nil {
            let n = recv(pipe.fd, &buf, buf.count, 0)
            if n == 0 || (n < 0 && errno != EAGAIN && errno != EINTR) { return }
        }
    }
}
