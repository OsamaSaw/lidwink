// The README's Android clips: the app's own island beside a drawn phone.
// The phone is an illustration of KDE Connect's screens, with its real button names.
import AppKit
import SwiftUI

@MainActor @Observable final class Phone {
    enum Screen { case search, found, ask, paired, chat, photo, sheet, pick, shade }
    static let shared = Phone()
    var screen = Screen.search
    var code = "7C1FA93E"
    var message = ""
    var paste = false
    var note: String?
    var toast: String?
    var tap: CGPoint?
    // On the Mac's desktop
    var selected = false
    var keys = false
    var doc = false
    var note1 = false
    var dragging = false
}

private let kde = Color(hex: 0x2A8FD0), paper = Color(hex: 0xF7F8FB), inkDark = Color(hex: 0x1B1D22), grey = Color(hex: 0x6C727D)

struct PhoneView: View {
    static let size = CGSize(width: 198, height: 408)
    var body: some View {
        let p = Phone.shared
        ZStack(alignment: .top) {
            Group {
                switch p.screen {
                case .search, .found: list(p)
                case .ask: ask(p)
                case .paired: paired
                case .chat: chat(p)
                case .photo: photo
                case .sheet: photo.overlay(Color.black.opacity(0.35)).overlay(alignment: .bottom) { sheet.transition(.move(edge: .bottom)) }
                case .pick: pick
                case .shade: photo.overlay(Color.black.opacity(0.45)).overlay(alignment: .top) { shade.transition(.move(edge: .top)) }
                }
            }
            .frame(width: Self.size.width, height: Self.size.height)
            HStack { Text("9:41").bold(); Spacer(); Image(systemName: "wifi"); Image(systemName: "battery.75percent") }
                .font(.system(size: 10)).foregroundStyle(dark(p.screen) ? .white : inkDark).padding(.horizontal, 18).frame(height: 28)
            Circle().fill(.black).frame(width: 11, height: 11).padding(.top, 8)
            if let n = p.note {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.down.doc.fill").font(.system(size: 12)).foregroundStyle(.white).frame(width: 26, height: 26).background(Circle().fill(kde))
                    VStack(alignment: .leading, spacing: 1) { Text(n).font(.system(size: 11, weight: .semibold)).foregroundStyle(inkDark); Text("From MacBook Pro").font(.system(size: 10)).foregroundStyle(grey) }
                    Spacer(minLength: 0)
                }
                .padding(9).background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white).shadow(color: .black.opacity(0.25), radius: 10, y: 4))
                .padding(.horizontal, 9).padding(.top, 30).transition(.move(edge: .top).combined(with: .opacity))
            }
            if let t = p.toast {
                Text(t).font(.system(size: 11, weight: .medium)).foregroundStyle(.white).padding(.horizontal, 12).padding(.vertical, 7).background(Capsule().fill(inkDark.opacity(0.92)))
                    .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 34).transition(.opacity)
            }
            if let t = p.tap { Circle().fill(.black.opacity(0.22)).overlay(Circle().strokeBorder(.white.opacity(0.85), lineWidth: 1.5)).frame(width: 30, height: 30).position(t).transition(.scale(scale: 1.6).combined(with: .opacity)) }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipShape(RoundedRectangle(cornerRadius: 27, style: .continuous))
        .padding(5).background(RoundedRectangle(cornerRadius: 32, style: .continuous).fill(Color(hex: 0x08090B)))
        .overlay(RoundedRectangle(cornerRadius: 32, style: .continuous).strokeBorder(.white.opacity(0.22), lineWidth: 1))
        .shadow(color: .black.opacity(0.4), radius: 18, y: 8)
        .environment(\.colorScheme, .light)
    }
    private func dark(_ s: Phone.Screen) -> Bool { [.photo, .sheet, .shade].contains(s) }

    private func page<V: View>(_ title: String, @ViewBuilder _ body: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(inkDark).padding(.horizontal, 16).padding(.top, 42).padding(.bottom, 12)
            body()
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(paper)
    }
    private func section(_ s: String) -> some View { Text(s).font(.system(size: 11, weight: .semibold)).foregroundStyle(kde).padding(.horizontal, 16).padding(.vertical, 6) }
    private var mac: some View {
        HStack(spacing: 11) {
            Image(systemName: "laptopcomputer").font(.system(size: 15)).foregroundStyle(kde).frame(width: 34, height: 34).background(Circle().fill(kde.opacity(0.14)))
            Text("MacBook Pro").font(.system(size: 13, weight: .medium)).foregroundStyle(inkDark)
        }
        .padding(.horizontal, 14).frame(height: 50)
    }
    private func list(_ p: Phone) -> some View {
        page("KDE Connect") {
            section("Available devices")
            if p.screen == .found { mac.transition(.opacity.combined(with: .move(edge: .top))) } else {
                Text("Other devices running KDE Connect in your same network should appear here.").font(.system(size: 11)).foregroundStyle(grey).padding(.horizontal, 16).padding(.top, 4)
                ProgressView().controlSize(.small).tint(kde).frame(maxWidth: .infinity).padding(.top, 30)
            }
        }
    }
    private func ask(_ p: Phone) -> some View {
        page("MacBook Pro") {
            VStack(spacing: 14) {
                Image(systemName: "laptopcomputer").font(.system(size: 26)).foregroundStyle(kde).frame(width: 62, height: 62).background(Circle().fill(kde.opacity(0.14)))
                Text("Pairing request from ‘MacBook Pro’").font(.system(size: 12, weight: .medium)).multilineTextAlignment(.center)
                Text("🔑 " + p.code).font(.system(size: 17, weight: .bold, design: .monospaced))
                HStack(spacing: 8) { button("Accept", true); button("Reject", false) }.padding(.top, 4)
            }
            .foregroundStyle(inkDark).padding(.horizontal, 14).padding(.top, 34).frame(maxWidth: .infinity)
        }
    }
    private func button(_ s: String, _ main: Bool) -> some View {
        Text(s).font(.system(size: 12, weight: .semibold)).foregroundStyle(main ? .white : kde).frame(width: 78, height: 34).background(Capsule().fill(main ? kde : kde.opacity(0.13)))
    }
    private var paired: some View {
        page("MacBook Pro") {
            VStack(spacing: 8) { tile("square.and.arrow.up", "Send files"); tile("doc.on.clipboard", "Send clipboard") }.padding(.horizontal, 12).padding(.top, 4)
        }
    }
    private func tile(_ icon: String, _ s: String) -> some View {
        HStack(spacing: 10) { Image(systemName: icon).font(.system(size: 14)).foregroundStyle(kde).frame(width: 22); Text(s).font(.system(size: 12.5, weight: .medium)).foregroundStyle(inkDark); Spacer() }
            .padding(.horizontal, 12).frame(height: 50).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(kde.opacity(0.1)))
    }
    private func chat(_ p: Phone) -> some View {
        page("Mina") {
            VStack(alignment: .leading, spacing: 7) {
                Text("Where are we eating?").font(.system(size: 12)).foregroundStyle(inkDark).padding(.horizontal, 11).padding(.vertical, 8).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(hex: 0xE4E7EE)))
                Spacer()
                if p.paste { Text("Paste").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 13).padding(.vertical, 7).background(Capsule().fill(inkDark)).padding(.leading, 12).transition(.scale(scale: 0.8).combined(with: .opacity)) }
                HStack(alignment: .bottom) {
                    Text(p.message.isEmpty ? "Message" : p.message).font(.system(size: 12)).foregroundStyle(p.message.isEmpty ? grey : inkDark).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4); Image(systemName: "paperplane.fill").font(.system(size: 13)).foregroundStyle(p.message.isEmpty ? grey : kde)
                }
                .padding(.horizontal, 13).padding(.vertical, 10).background(RoundedRectangle(cornerRadius: 19, style: .continuous).fill(Color(hex: 0xE9EBF1)))
            }
            .padding(.horizontal, 11).padding(.bottom, 20)
        }
    }
    private var photo: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(colors: [Color(hex: 0x23305F), Color(hex: 0xB65A86), Color(hex: 0xFFB079)], startPoint: .top, endPoint: .center)
            Circle().fill(Color(hex: 0xFFE9C4)).frame(width: 58, height: 58).offset(y: -190)
            Rectangle().fill(LinearGradient(colors: [Color(hex: 0x6B3F78), Color(hex: 0x241B45)], startPoint: .top, endPoint: .bottom)).frame(height: 205)
            VStack(spacing: 9) { ForEach([90.0, 64, 38], id: \.self) { Capsule().fill(Color(hex: 0xFFC58F).opacity(0.7)).frame(width: $0, height: 4) } }.offset(y: -150)
            HStack { ForEach(["square.and.arrow.up", "slider.horizontal.3", "trash"], id: \.self) { Image(systemName: $0).font(.system(size: 16)).frame(maxWidth: .infinity) } }
                .foregroundStyle(.white).padding(.bottom, 24)
        }
    }
    private var sheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Capsule().fill(grey.opacity(0.4)).frame(width: 30, height: 4).frame(maxWidth: .infinity)
            Text("Share 1 image").font(.system(size: 13, weight: .semibold)).foregroundStyle(inkDark)
            HStack(alignment: .top, spacing: 0) {
                app("message.fill", "Messages", Color(hex: 0x4C7DF0)); app("laptopcomputer.and.iphone", "Send to Device", kde); app("envelope.fill", "Mail", Color(hex: 0xD9695F))
            }
        }
        .padding(.horizontal, 14).padding(.top, 9).padding(.bottom, 26).background(UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22, style: .continuous).fill(paper))
    }
    private func app(_ icon: String, _ s: String, _ c: Color) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 16)).foregroundStyle(.white).frame(width: 42, height: 42).background(Circle().fill(c))
            Text(s).font(.system(size: 9.5)).foregroundStyle(inkDark).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
    private var pick: some View { page("Share to…") { section("Connected devices"); mac } }
    private var shade: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) { quick("wifi", "Wi-Fi", true); quick("flashlight.off.fill", "Torch", false) }
            HStack(spacing: 8) { quick("doc.on.clipboard", "Send clipboard", false); quick("moon.fill", "Quiet", false) }
        }
        .padding(.horizontal, 11).padding(.top, 40).padding(.bottom, 18).background(UnevenRoundedRectangle(bottomLeadingRadius: 24, bottomTrailingRadius: 24, style: .continuous).fill(Color(hex: 0x1D2027)))
    }
    private func quick(_ icon: String, _ s: String, _ on: Bool) -> some View {
        HStack(spacing: 5) { Image(systemName: icon).font(.system(size: 12)).frame(width: 15); Text(s).font(.system(size: 9.5, weight: .medium)).fixedSize(horizontal: false, vertical: true); Spacer(minLength: 0) }
            .foregroundStyle(.white).padding(.leading, 9).padding(.trailing, 3).frame(height: 46).background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(on ? kde : .white.opacity(0.13)))
    }
}

/// The Mac's screen on the left, the phone on the right.
struct Duo: View {
    static let size = CGSize(width: 960, height: 440), mac = CGRect(x: 22, y: 22, width: 694, height: 396)
    var body: some View {
        let s = Stage.shared, p = Phone.shared
        ZStack(alignment: .topLeading) {
            Color(hex: 0x14151B)
            ZStack(alignment: .top) {
                Backdrop()
                desk(p)
                MenuBar()
                IslandRoot()
                Caption()
            }
            .environment(\.colorScheme, .dark)
            .frame(width: Self.mac.width, height: Self.mac.height).clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            .padding(6).background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color(hex: 0x08090B)))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 1))
            .offset(x: Self.mac.minX - 6, y: Self.mac.minY - 6)
            PhoneView().offset(x: 736, y: 11)
            if p.dragging { file.offset(x: s.cursor.x - 22, y: s.cursor.y - 26).opacity(0.85) }
            if s.seen { Pointer() }
        }
    }
    private var file: some View {
        VStack(spacing: 4) {
            Image(systemName: "doc.richtext.fill").font(.system(size: 38)).foregroundStyle(.white, Color(hex: 0xE4574F))
            Text("Invoice.pdf").font(.system(size: 11, weight: .medium)).foregroundStyle(.white).fixedSize()
        }
        .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
    }
    @ViewBuilder private func desk(_ p: Phone) -> some View {
        if p.note1 {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) { ForEach([0xFF5F57, 0xFEBC2E, 0x28C840] as [UInt32], id: \.self) { Circle().fill(Color(hex: $0)).frame(width: 9, height: 9) } }
                Text("Saturday").font(.system(size: 14, weight: .bold)).foregroundStyle(inkDark)
                Text(dinner).font(.system(size: 13)).foregroundStyle(inkDark).padding(.horizontal, 2).background(p.selected ? Color(hex: 0x9CC8FF) : .clear)
            }
            .padding(13).frame(width: 290, alignment: .leading).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white).shadow(color: .black.opacity(0.3), radius: 14, y: 6))
            .overlay(alignment: .topTrailing) { if p.keys { Text("⌘C").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 11).padding(.vertical, 7).background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.black.opacity(0.75))).offset(x: 18, y: -16).transition(.scale(scale: 0.8).combined(with: .opacity)) } }
            .position(x: 210, y: 268)
        }
        if p.doc && !p.dragging { file.position(x: 590, y: 272) }
    }
}
let dinner = "Dinner at 8, the place by the harbour"

@MainActor func phoneClip(_ what: String, out: String, open: @escaping @MainActor () -> Void, close: @escaping @MainActor () -> Void) {
    let m = IslandModel.shared, link = LinkModel.shared, p = Phone.shared, s = Stage.shared
    let c = Camera(Duo.size, axis: Duo.mac.midX, top: Duo.mac.minY, view: AnyView(Duo()))
    @MainActor func pixel(_ pairing: LinkModel.Pairing) -> LinkModel.Peer { .init(id: "p", name: "Pixel 9", type: "phone", pairing: pairing, online: true, battery: pairing == .paired ? 64 : nil, charging: false, accepts: []) }
    @MainActor func say(_ t: Double, _ text: String) { c.at(t) { s.caption = text } }
    @MainActor func ease(_ t: Double, _ run: @escaping @MainActor () -> Void) { c.at(t) { withAnimation(.smooth(duration: 0.32)) { run() } } }
    /// A finger on the phone, then what it does.
    @MainActor func touch(_ t: Double, _ x: Double, _ y: Double, _ run: @escaping @MainActor () -> Void) {
        c.at(t - 0.4) { withAnimation(.easeOut(duration: 0.18)) { p.tap = CGPoint(x: x, y: y) } }
        c.at(t) { withAnimation(.easeOut(duration: 0.2)) { p.tap = nil }; withAnimation(.smooth(duration: 0.32)) { run() } }
    }
    var length = 9.6
    switch what {
    case "android-pair":
        s.hue = 0; link.stop(); m.tab = .link
        say(0, "Open KDE Connect on the phone, and Nearby on the Mac")
        c.move(0, 292, 262); c.move(0.3, 292, 262); c.move(1.0, 0, 26); c.click(1.2) { m.tab = .link; open() }
        c.move(1.6, 0, 40); c.move(2.3, -145, 173); say(2.0, "Turn Nearby on")
        c.click(2.6) { withAnimation(Motion.morph) { link.demo([]) } }
        c.at(3.7) { withAnimation(Motion.morph) { link.demo([pixel(.none)]) } }; ease(3.7) { p.screen = .found }; say(3.7, "They find each other. Press Pair")
        c.move(3.8, -145, 173); c.move(4.5, 226, 98)
        c.click(4.8) { withAnimation(Motion.morph) { link.demo([pixel(.asking(code: p.code))]) } }; ease(5.0) { p.screen = .ask }; say(5.0, "Same code on both? Accept")
        touch(6.9, 56, 275) { p.screen = .paired }
        c.at(7.0) { withAnimation(Motion.morph) { link.demo([pixel(.paired)]) } }; say(7.0, "Paired. From now on they connect by themselves")
        c.move(6.9, 226, 98); c.move(7.8, 292, 262)
    case "android-from-mac":
        s.hue = 1; length = 11.4; p.screen = .chat; p.note1 = true; p.doc = true
        say(0, "Copy something on the Mac")
        c.move(0, -10, 330); c.move(0.3, -10, 330); c.move(0.8, -265, 290); c.at(0.85) { s.pressed = true }; c.move(1.4, -35, 290); c.at(1.1) { p.selected = true }; c.at(1.45) { s.pressed = false }
        ease(1.7) { p.keys = true }; ease(2.5) { p.keys = false }
        say(2.6, "Paste it on the phone")
        touch(3.2, 60, 366) { p.paste = true }; touch(4.1, 44, 332) { p.paste = false; p.message = dinner }
        say(5.2, "Drag a file onto the notch"); c.at(5.2) { p.selected = false }
        c.move(4.6, -35, 290); c.move(5.4, 243, 262); c.at(5.6) { p.dragging = true; s.pressed = true }; c.move(5.7, 243, 262); c.move(6.4, 20, 40)
        c.at(6.3) { m.dragZone = .shelf; m.dropTargeted = true; open() }
        c.move(7.2, 205, 128); c.at(6.85) { m.dragZone = .link("p") }
        say(6.9, "Drop it on your phone's name")
        c.at(7.8) {
            p.dragging = false; p.doc = false; s.pressed = false; m.dropTargeted = false; m.tab = .link
            link.demo([pixel(.paired)], transfers: [.init(peer: "p", incoming: false, title: "Invoice.pdf", done: 0, total: 100)])
        }
        c.move(7.8, 205, 128); c.move(8.5, 292, 262)
        for i in 1...10 { c.at(7.8 + Double(i) * 0.1) { link.demo([pixel(.paired)], transfers: [.init(peer: "p", incoming: false, title: "Invoice.pdf", done: Int64(i * 10), total: 100)]) } }
        c.at(9.0) { withAnimation(Motion.morph) { link.demo([pixel(.paired)]) } }; ease(9.0) { p.note = "Invoice.pdf" }; say(9.0, "It lands in the phone's Downloads")
        c.at(10.6) { close() }
    default:
        s.hue = 5; length = 12.4; p.screen = .photo
        let shot = URL(fileURLWithPath: NSTemporaryDirectory() + "IMG_2041.jpg")
        say(0, "On the phone, press Share")
        c.move(0, 292, 262); c.move(4.3, 292, 262)
        touch(1.1, 33, 372) { p.screen = .sheet }; say(1.3, "Pick KDE Connect’s Send to Device")
        touch(2.4, 99, 330) { p.screen = .pick }; say(2.5, "Then your Mac")
        touch(3.4, 90, 125) { p.screen = .photo }
        c.at(3.7) { LinkGlow.shared.flash(); link.demo([pixel(.paired)], arrivals: [.init(from: "Pixel 9", what: .files([shot]))]) }; say(3.7, "The notch lights up. The photo is in Downloads")
        c.move(5.0, 0, 26); c.click(5.3) { m.tab = .link; open() }; c.move(5.5, 0, 30); c.move(6.2, 220, 185)
        c.at(7.3) { close() }; c.move(7.2, 220, 185); c.move(7.8, 292, 262)
        say(7.5, "Copied text on the phone? Pull down, tap Send clipboard")
        ease(8.0) { p.screen = .shade }
        touch(9.2, 54, 117) { p.screen = .photo; p.toast = "Clipboard Sent" }; ease(10.8) { p.toast = nil }
        c.at(9.5) { LinkGlow.shared.flash(); var i = ClipItem(kind: .text, text: "Gate code 4417, ring twice"); i.date = Date(); ClipboardModel.shared.items.insert(i, at: 0) }
        say(9.5, "Ready to paste on the Mac")
        c.move(9.6, 292, 262); c.move(10.0, 0, 26); c.click(10.2) { m.tab = .clips; open() }; c.move(10.6, 60, 300)
        c.at(12.0) { close() }
    }
    c.roll(length); c.save(out + "/" + what, length: length)
}
