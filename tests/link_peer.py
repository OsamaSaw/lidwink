"""A second opinion for LinkTests: a KDE Connect device written separately, on Python's own TLS.

Reads commands and writes events as lines of JSON. It plays the phone, and the impostor.
usage: link_peer.py <folder> <udp port> <tcp port> <rsa|ec> <the Mac's certificate, DER>
"""
import base64, hashlib, json, os, socket, ssl, subprocess, sys, threading, time, uuid

folder, udp_port, tcp_port, kind, mac_der = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4], open(sys.argv[5], "rb").read()
os.makedirs(folder, exist_ok=True)
lock = threading.Lock()


def say(**e):
    with lock:
        print(json.dumps(e), flush=True)


def make(name, ident, how):
    """A key and a self-signed certificate, like the Android app's."""
    key, crt = f"{folder}/{name}.key", f"{folder}/{name}.crt"
    new = ["-newkey", "rsa:2048"] if how == "rsa" else ["-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:prime256v1"]
    subprocess.run(["openssl", "req", "-x509", *new, "-nodes", "-sha512", "-days", "3650", "-keyout", key, "-out", crt,
                    "-subj", f"/O=KDE/OU=KDE Connect/CN={ident}"], check=True, capture_output=True)
    return crt, key


me = uuid.uuid4().hex
mine = make("me", me, kind)
other = make("other", me, kind)          # same name, different key
my_der = ssl.PEM_cert_to_DER_cert(open(mine[0]).read())


def forged():
    """My certificate with someone else's private key: what a thief who copied only the certificate has."""
    def scalar(path):
        d = subprocess.run(["openssl", "ec", "-in", path, "-outform", "DER"], check=True, capture_output=True).stdout
        i = d.index(b"\x04\x20"); return d[i + 2:i + 34]
    i = my_der.index(b"\x03\x42\x00\x04"); point = my_der[i + 3:i + 68]
    body = b"\x02\x01\x01\x04\x20" + scalar(other[1]) + b"\xa0\x0a\x06\x08\x2a\x86\x48\xce\x3d\x03\x01\x07" + b"\xa1\x44\x03\x42\x00" + point
    path = f"{folder}/forged.key"
    open(path, "w").write("-----BEGIN EC PRIVATE KEY-----\n" + base64.encodebytes(b"\x30" + bytes([len(body)]) + body).decode() + "-----END EC PRIVATE KEY-----\n")
    return mine[0], path


def tls(sock, server, who):
    pair = {"me": mine, "other": other}.get(who) or forged()
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER if server else ssl.PROTOCOL_TLS_CLIENT)
    ctx.check_hostname = False
    ctx.maximum_version = ssl.TLSVersion.TLSv1_2
    ctx.load_cert_chain(*pair)
    ctx.load_verify_locations(cadata=ssl.DER_cert_to_PEM_cert(mac_der))
    ctx.verify_flags |= ssl.VERIFY_X509_PARTIAL_CHAIN
    ctx.verify_mode = ssl.CERT_REQUIRED
    s = ctx.wrap_socket(sock, server_side=server)
    assert s.getpeercert(binary_form=True) == mac_der
    return s


def packet(type, body, **more):
    return (json.dumps({"id": 0, "type": type, "body": body, **more}) + "\n").encode()


def identity(ident=me, version=8, **more):
    caps = ["kdeconnect.clipboard", "kdeconnect.clipboard.connect", "kdeconnect.share.request", "kdeconnect.share.request.update"]
    return packet("kdeconnect.identity", {"deviceId": ident, "deviceName": "Test: Phone", "deviceType": "phone", "protocolVersion": version,
                                          "incomingCapabilities": caps, "outgoingCapabilities": caps + ["kdeconnect.battery"], **more})


def plain_line(s):
    out = b""
    while not out.endswith(b"\n"):
        b = s.recv(1)
        if not b:
            raise EOFError
        out += b
    return json.loads(out)


line = None          # the current encrypted connection
stage = {"who": "me", "inner": me}


def session(raw, server, hello):
    global line
    who, inner = stage["who"], stage["inner"]
    step = "tls"
    try:
        raw.settimeout(10)
        s = tls(raw, server, who)
        step = "identity"
        s.sendall(identity(inner))
        f = s.makefile("rb")
        second = json.loads(f.readline())
        assert second["body"]["deviceId"] == hello["body"]["deviceId"] and "tcpPort" not in second["body"]
        s.settimeout(None)
        line = s
        say(ev="up", server=server, name=second["body"]["deviceName"], id=second["body"]["deviceId"], cipher=s.cipher()[0])
        for l in f:
            p = json.loads(l)
            say(ev="packet", type=p["type"], body=p["body"], size=p.get("payloadSize"))
            if p.get("payloadTransferInfo"):
                threading.Thread(target=fetch, args=(p,), daemon=True).start()
        say(ev="down")
    except Exception as e:
        say(ev="refused", step=step, why=repr(e))
    finally:
        raw.close()


def fetch(p):
    port, size = p["payloadTransferInfo"]["port"], p["payloadSize"]
    if stage.get("snoop"):       # a stranger gets to the port first
        try:
            t = tls(socket.create_connection(("127.0.0.1", port), 5), False, "other")
            got = t.recv(100)
            say(ev="snooped", got=len(got))
        except Exception as e:
            say(ev="snooped", got=0, why=repr(e))
    t = tls(socket.create_connection(("127.0.0.1", port), 5), False, "me")
    h, n = hashlib.sha256(), 0
    while True:
        d = t.recv(65536)
        if not d:
            break
        h.update(d); n += len(d)
        if stage.get("slow"):
            time.sleep(0.05)
    say(ev="file", name=p["body"]["filename"], bytes=n, right=n == size, sha=h.hexdigest())


def offer(name, data, claim=None, who="me", **body):
    srv = socket.create_server(("127.0.0.1", 0))
    line.sendall(packet("kdeconnect.share.request", {"filename": name, "numberOfFiles": 1, "totalPayloadSize": len(data), **body},
                        payloadSize=claim if claim is not None else len(data), payloadTransferInfo={"port": srv.getsockname()[1]}))
    srv.settimeout(10)
    try:
        c, _ = srv.accept()
        t = tls(c, True, who)
        t.sendall(data)
        t.unwrap().close()
        say(ev="offered", ok=True)
    except Exception as e:
        say(ev="offered", ok=False, why=repr(e))
    srv.close()


def listen():
    srv = socket.create_server(("127.0.0.1", tcp_port))
    while True:
        c, _ = srv.accept()
        def go(c=c):
            try:
                hello = plain_line(c)
                b = hello["body"]
                if b.get("targetDeviceId") != me or b.get("targetProtocolVersion") != 8:
                    say(ev="wrong target", body=b)
                session(c, False, hello)           # it connected, so it is the TLS server
            except Exception as e:
                say(ev="refused", step="plain", why=repr(e))
        threading.Thread(target=go, daemon=True).start()


threading.Thread(target=listen, daemon=True).start()
udp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
udp.bind(("127.0.0.1", udp_port))


def hear():
    while True:
        d, _ = udp.recvfrom(65535)
        say(ev="heard", body=json.loads(d)["body"])


threading.Thread(target=hear, daemon=True).start()
say(ev="ready", id=me, cert=base64.b64encode(my_der).decode())

for l in sys.stdin:
    c = json.loads(l)
    do = c["do"]
    try:
        if do == "stage":
            stage.clear(); stage.update({"who": "me", "inner": me}, **c["set"])
        elif do == "announce":                      # the Mac hears this and connects
            udp.sendto(identity(version=c.get("version", 8), tcpPort=tcp_port), ("127.0.0.1", c["port"]))
        elif do == "connect":                       # as if the Mac had announced itself; the version goes out as text, like Android does
            s = socket.create_connection(("127.0.0.1", c["port"]), 5)
            s.sendall(identity(targetDeviceId=c.get("target", c["mac"]), targetProtocolVersion="8"))
            threading.Thread(target=session, args=(s, True, {"body": {"deviceId": c["mac"]}}), daemon=True).start()
        elif do == "raw":
            s = socket.create_connection(("127.0.0.1", c["port"]), 5)
            try:
                s.sendall(base64.b64decode(c["data"]) * c.get("times", 1)); s.settimeout(5); r = s.recv(10)
                say(ev="raw", closed=r == b"")
            except (ConnectionError, BrokenPipeError):
                say(ev="raw", closed=True)
            except TimeoutError:
                say(ev="raw", closed=False)
            s.close()
        elif do == "send":
            line.sendall(packet(c["type"], c["body"]))
        elif do == "offer":
            threading.Thread(target=offer, args=(c["name"], os.urandom(c["size"]) if "size" in c else c["text"].encode(), c.get("claim"), c.get("who", "me")),
                             kwargs=c.get("body", {}), daemon=True).start()
        elif do == "hangup":
            line.shutdown(socket.SHUT_RDWR)
    except Exception as e:
        say(ev="error", do=do, why=repr(e))
