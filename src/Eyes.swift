// What the island does when the pointer is on it but hasn't asked it to open:
// a pair of eyes peeks out under the notch and watches the pointer.
//
//  • They blink now and then, bob along when music plays, and get dizzy when
//    you shake the pointer at them.
//  • Nothing runs unless they are out: no timers, no drawing.
//  • Off with Reduce Motion, and in privacy mode.

import AppKit
import SwiftUI

/// How the pointer opens the island.
enum OpenMode: String, CaseIterable, Identifiable {
    case click, rest
    var id: String { rawValue }
    var title: String { self == .click ? "When I click it" : "When the pointer rests on it" }
}

extension P {
    static var openMode: OpenMode { OpenMode(rawValue: defaults.string(forKey: "openMode") ?? "") ?? .click }
    /// How long the pointer has to hold still before the island opens.
    static var restDelay: Double { min(max(double("restDelay", 0.5), 0.2), 1.5) }
    static var eyes: Bool { bool("eyes", true) }
}

// MARK: - Reading the pointer

/// Tells a pointer that stopped on the island from one passing through. Says yes once
/// per visit, so closing the island under a still pointer doesn't open it again.
struct RestDetector {
    static let slop: CGFloat = 3
    private var anchor: CGPoint?
    private var since = 0.0
    private var spent = false

    mutating func enter() { anchor = nil; spent = false }
    mutating func spend() { spent = true }

    mutating func rested(at p: CGPoint, now: Double, for delay: Double) -> Bool {
        guard !spent else { return false }
        guard let a = anchor, hypot(p.x - a.x, p.y - a.y) <= Self.slop else { anchor = p; since = now; return false }
        guard now - since >= delay else { return false }
        spent = true
        return true
    }
}

/// Four quick changes of direction within a second.
struct ShakeDetector {
    private var lastX: CGFloat?
    private var direction: CGFloat = 0
    private var travel: CGFloat = 0
    private var turns: [Double] = []

    mutating func reset() { self = ShakeDetector() }

    mutating func shaken(x: CGFloat, now: Double) -> Bool {
        defer { lastX = x }
        guard let last = lastX, abs(x - last) > 0.5 else { return false }
        let d: CGFloat = x > last ? 1 : -1
        if d == direction { travel += abs(x - last) }
        else {
            if travel > 14 { turns.append(now) }
            direction = d; travel = abs(x - last)
        }
        turns.removeAll { now - $0 > 1 }
        guard turns.count >= 4 else { return false }
        turns = []
        return true
    }
}

// MARK: - Model

@MainActor @Observable
final class EyesModel {
    static let shared = EyesModel()
    /// How far the island grows down to make room for them.
    static let chin: CGFloat = 24

    private(set) var out = false
    /// Where they look, inside the unit circle. Positive y is down.
    private(set) var look = CGPoint.zero
    private(set) var blinking = false
    private(set) var dizzy = false

    @ObservationIgnored private var enteredAt: Double?
    @ObservationIgnored private var shake = ShakeDetector()
    @ObservationIgnored private var blinks: Task<Void, Never>?
    @ObservationIgnored private var leaving: DispatchWorkItem?
    @ObservationIgnored private var dizzyWork: DispatchWorkItem?

    /// Eases off with distance, so they never snap to the edge.
    nonisolated static func gaze(from eyes: CGPoint, to pointer: CGPoint) -> CGPoint {
        let dx = pointer.x - eyes.x, dy = eyes.y - pointer.y   // screen y goes up, ours goes down
        let reach = hypot(dx, dy) + 36
        return CGPoint(x: dx / reach, y: dy / reach)
    }

    /// Called about 30 times a second while the pointer is on the island.
    func follow(_ pointer: CGPoint, from eyes: CGPoint, now: Double) {
        let island = IslandModel.shared
        // In a theme this is its small state, which says something, so it comes out either way.
        guard island.theme != .classic || (P.eyes && !Motion.reduceMotion), island.displayMode == .compact, !Activities.shared.privacy, NSEvent.pressedMouseButtons == 0 else { return hide() }
        leaving?.cancel(); leaving = nil
        let start = enteredAt ?? now
        enteredAt = start
        // A pointer on its way to the menu bar shouldn't wake them.
        if !out { if now - start >= 0.09 { show() } else { return } }
        let g = Self.gaze(from: eyes, to: pointer)
        if hypot(g.x - look.x, g.y - look.y) > 0.015 { look = g }
        if !Motion.reduceMotion, shake.shaken(x: pointer.x, now: now) { spin() }
    }

    /// The pointer went away: they watch it go for a moment, then tuck in.
    func left() {
        enteredAt = nil
        guard out, leaving == nil else { return }
        let work = DispatchWorkItem { EyesModel.shared.hide() }
        leaving = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    func hide() {
        leaving?.cancel(); leaving = nil
        enteredAt = nil
        guard out else { return }
        out = false; dizzy = false; blinking = false
        blinks?.cancel(); blinks = nil
        dizzyWork?.cancel(); dizzyWork = nil
        shake.reset()
    }

    /// Developer snapshots hold them out without a pointer.
    func pose(look: CGPoint, dizzy: Bool = false) { show(); self.look = look; self.dizzy = dizzy }

    private func show() {
        guard !out else { return }
        look = .zero; out = true
        blinks = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Double.random(in: 1.8...4.6)))
                guard !Task.isCancelled, let self else { return }
                self.blinking = true
                try? await Task.sleep(for: .seconds(0.11))
                self.blinking = false
            }
        }
    }

    private func spin() {
        dizzy = true
        haptic(.generic)
        dizzyWork?.cancel()
        let work = DispatchWorkItem { EyesModel.shared.dizzy = false }
        dizzyWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }
}

// MARK: - View

struct EyesView: View {
    var body: some View {
        let eyes = EyesModel.shared, media = MediaModel.shared
        let playing = media.active && media.playing
        // Only dancing and dizziness need a clock. Looking around is springs.
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !(playing || eyes.dizzy))) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(spacing: 9) {
                eye(t, left: true, tint: playing ? media.accent : nil)
                eye(t, left: false, tint: playing ? media.accent : nil)
            }
            .offset(y: playing && !eyes.dizzy ? sin(t * 7) * 1.1 : 0)
            .rotationEffect(.degrees(playing && !eyes.dizzy ? sin(t * 3.5) * 4 : 0))
        }
        .frame(height: EyesModel.chin)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func eye(_ t: Double, left: Bool, tint: Color?) -> some View {
        let eyes = EyesModel.shared
        let spin = t.truncatingRemainder(dividingBy: 2 * .pi / 13) * 13 + (left ? 0 : .pi)
        return Eye(look: eyes.dizzy ? CGPoint(x: cos(spin) * 0.85, y: sin(spin) * 0.85) : eyes.look, tint: tint)
            .animation(eyes.dizzy ? nil : .spring(response: 0.2, dampingFraction: 0.72), value: eyes.look)
            .scaleEffect(y: eyes.blinking ? 0.08 : 1)
            .animation(.easeInOut(duration: 0.07), value: eyes.blinking)
    }
}

/// One eye, drawn in one go. As separate views, the pupil had its own animation and SwiftUI
/// sometimes left it out, which showed as a blank white eye.
struct Eye: View, Animatable {
    static let size = CGSize(width: 12.5, height: 14.5)
    static let pupil: CGFloat = 3.5

    var look: CGPoint
    var tint: Color?
    var size = Eye.size
    var pupil = Eye.pupil
    nonisolated var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(look.x, look.y) }
        set { look = CGPoint(x: newValue.first, y: newValue.second) }
    }

    /// The pupil's middle, measured from the eye's. A spring can swing past its target,
    /// so whatever it asks for, the whole pupil stays on the white.
    nonisolated static func place(_ look: CGPoint, size: CGSize = CGSize(width: 12.5, height: 14.5), pupil: CGFloat = 3.5) -> CGPoint {
        guard look.x.isFinite, look.y.isFinite else { return .zero }
        let room = size.width / 2 - pupil - 0.4 * size.width / 12.5, straight = (size.height - size.width) / 2
        let x = look.x * size.width * 0.232, y = look.y * size.height * 0.248
        let middle = min(max(y, -straight), straight)
        let far = hypot(x, y - middle), k = far > room ? room / far : 1
        return CGPoint(x: x * k, y: middle + (y - middle) * k)
    }

    var body: some View {
        Canvas { ctx, size in
            let white = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: size.width / 2, style: .circular)
            ctx.fill(white, with: .color(.white))
            if let tint { ctx.fill(white, with: .color(tint.opacity(0.35))) }
            let at = Self.place(look, size: self.size, pupil: pupil), r = pupil
            let c = CGPoint(x: size.width / 2 + at.x, y: size.height / 2 + at.y)
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(.black))
            ctx.fill(Path(ellipseIn: CGRect(x: c.x + r * 0.086, y: c.y - r * 0.714, width: r * 0.63, height: r * 0.63)), with: .color(.white))
        }
        .frame(width: size.width, height: size.height)
    }
}
