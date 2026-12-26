// When a nearby device sends something, light runs round the edge of the island. It doesn't grow or cover anything.
//
//  • It holds while a file is coming in, and fades a moment after it lands.
//  • Clicking the island while it's lit, or just after, opens Nearby.
//  • Nothing is drawn and no clock runs unless it's lit. With Reduce Motion it lights up and stays still.

import SwiftUI

/// How the island says that something arrived.
enum LinkShow: String, CaseIterable, Identifiable {
    case glow, peek, off
    var id: String { rawValue }
    var title: String {
        switch self {
        case .glow: "Glowing border"
        case .peek: "Pop out and say what it is"
        case .off: "Nothing"
        }
    }
}

extension P {
    static var linkShow: LinkShow {
        LinkShow(rawValue: defaults.string(forKey: "linkShow") ?? "") ?? (bool("linkNotify", true) ? .glow : .off)   // linkNotify: the old on/off switch
    }
}

@MainActor @Observable
final class LinkGlow {
    static let shared = LinkGlow()
    static let hold = 2.4

    private(set) var lit = false
    @ObservationIgnored private var receiving = 0
    @ObservationIgnored private var freshUntil = Date.distantPast
    @ObservationIgnored private var fade: DispatchWorkItem?

    /// Someone who clicks now is asking what just came.
    var fresh: Bool { lit || Date() < freshUntil }

    /// A file started coming in.
    func begin() {
        receiving += 1
        if P.linkShow == .glow { light() }
    }
    /// It landed, failed or was cancelled.
    func end() {
        receiving = max(0, receiving - 1)
        if receiving == 0, lit { fadeOut(after: 0.4) }
    }
    /// Something is here.
    func flash() {
        guard !Activities.shared.privacy else { return }
        freshUntil = Date().addingTimeInterval(6)
        light()
        if receiving == 0 { fadeOut(after: Self.hold) }
    }
    /// Nearby was switched off.
    func stop() { receiving = 0; seen(); if lit { fadeOut(after: 0) } }
    func seen() { freshUntil = .distantPast }

    private func light() {
        guard !Activities.shared.privacy else { return }
        fade?.cancel(); fade = nil
        if !lit { withAnimation(.easeOut(duration: 0.3)) { lit = true } }
    }
    private func fadeOut(after s: Double) {
        fade?.cancel()
        let work = DispatchWorkItem { withAnimation(.easeInOut(duration: 0.7)) { LinkGlow.shared.lit = false } }
        fade = work
        DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: work)
    }
}

/// The island's outline without its top, which lies along the edge of the screen.
private struct IslandEdge: Shape {
    var island: IslandShape
    var animatableData: IslandShape.AnimatableData {
        get { island.animatableData }
        set { island.animatableData = newValue }
    }
    func path(in rect: CGRect) -> Path {
        let whole = island.path(in: rect)
        guard island.flare >= 0.5 else { return whole }   // the floating style has a top edge of its own
        var open = Path()
        whole.forEach { e in
            switch e {
            case .move(let p): open.move(to: p)
            case .line(let p): open.addLine(to: p)
            case .quadCurve(let p, let c): open.addQuadCurve(to: p, control: c)
            case .curve(let p, let a, let b): open.addCurve(to: p, control1: a, control2: b)
            case .closeSubpath: break
            }
        }
        return open
    }
}

struct LinkGlowEdge: View {
    var shape: IslandShape

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: Motion.reduceMotion)) { ctx in
            let t = Motion.reduceMotion ? 0 : ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
            let edge = IslandEdge(island: shape), light = Self.light(turn: t / 1.8), breath = 0.85 + 0.15 * sin(t * 4)
            ZStack {
                edge.stroke(light, style: StrokeStyle(lineWidth: 9, lineCap: .round)).blur(radius: 9).opacity(0.75 * breath)
                edge.stroke(light, style: StrokeStyle(lineWidth: 4.5, lineCap: .round)).blur(radius: 3).opacity(0.9)
                edge.stroke(light, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Lit all the way round, with a brighter part that travels.
    private static func light(turn: Double) -> AngularGradient {
        let blue = Ink.link, violet = Color(red: 0.68, green: 0.5, blue: 1), teal = Color(red: 0.35, green: 0.9, blue: 0.95)
        return AngularGradient(stops: [.init(color: blue.opacity(0.7), location: 0), .init(color: violet.opacity(0.75), location: 0.3), .init(color: teal, location: 0.55),
                                       .init(color: .white, location: 0.68), .init(color: teal, location: 0.78), .init(color: blue.opacity(0.7), location: 1)],
                               center: .center, angle: .degrees(turn.truncatingRemainder(dividingBy: 1) * 360))
    }
}
