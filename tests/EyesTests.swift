// Opening on purpose, and what the eyes react to.
import AppKit

var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "  ok   \(what)" : "  FAIL \(what)"); if !ok { failures += 1 } }

print("Resting")
var r = RestDetector(); r.enter()
check(!(0..<30).contains { r.rested(at: CGPoint(x: Double($0) * 8, y: 0), now: Double($0) / 30, for: 0.2) }, "a pointer passing through never opens it")
r.enter()
check(!r.rested(at: .zero, now: 0, for: 0.5) && !r.rested(at: CGPoint(x: 1, y: 1), now: 0.4, for: 0.5), "not before the delay")
check(r.rested(at: CGPoint(x: 2, y: 0), now: 0.51, for: 0.5), "opens after holding still, small jitter allowed")
check(!r.rested(at: CGPoint(x: 2, y: 0), now: 5, for: 0.5), "only once per visit")
r.enter()
_ = r.rested(at: .zero, now: 10, for: 0.5)
check(r.rested(at: .zero, now: 10.6, for: 0.5), "ready again after leaving and coming back")
r.enter(); r.spend()
check(!r.rested(at: .zero, now: 20, for: 0) && !r.rested(at: .zero, now: 30, for: 0.5), "closing it under a still pointer keeps it closed")

print("Shaking")
func shake(period: Int, step: Double) -> Bool {
    var s = ShakeDetector(), x = 0.0, any = false
    for i in 0..<45 { x += (i / period) % 2 == 0 ? step : -step; if s.shaken(x: x, now: Double(i) / 30) { any = true } }
    return any
}
check(shake(period: 4, step: 12), "a quick shake counts")
check(!shake(period: 4, step: 2), "a trembling hand doesn't")
check(!shake(period: 15, step: 12), "slow back and forth doesn't")

print("Looking")
let eyes = CGPoint(x: 100, y: 100)
let right = EyesModel.gaze(from: eyes, to: CGPoint(x: 160, y: 100)), up = EyesModel.gaze(from: eyes, to: CGPoint(x: 100, y: 130))
check(right.x > 0.5 && right.y == 0 && up.y < 0 && up.x == 0, "toward the pointer")
check(hypot(EyesModel.gaze(from: eyes, to: CGPoint(x: 9000, y: -9000)).x, EyesModel.gaze(from: eyes, to: CGPoint(x: 9000, y: -9000)).y) < 1, "never past the edge of the eye")

let asked = stride(from: 0.0, to: 6.3, by: 0.1).flatMap { a in [0.0, 0.5, 1, 1.4, 50].map { CGPoint(x: cos(a) * $0, y: sin(a) * $0) } }
let straight = (Eye.size.height - Eye.size.width) / 2
check(asked.map { Eye.place($0) }.allSatisfy { hypot($0.x, $0.y - min(max($0.y, -straight), straight)) + Eye.pupil < Eye.size.width / 2 }, "the whole pupil stays on the white, even when its spring overshoots")
check(Eye.place(CGPoint(x: CGFloat.nan, y: 1)) == .zero && Eye.place(.zero) == .zero, "and it's never lost")

MainActor.assumeIsolated {
    print("Making room")
    let m = IslandModel.shared
    m.geometry = IslandGeometry(hasNotch: true, notchWidth: 180, barHeight: 32)
    m.style = .notch
    let before = m.targetSize
    EyesModel.shared.pose(look: .zero)
    check(m.targetSize.height == before.height + EyesModel.chin && m.targetSize.width == before.width && m.restingHeight == 32, "grows down only, the bar row stays put")
    m.mode = .expanded; let open = m.targetSize
    EyesModel.shared.hide()
    check(m.targetSize == open, "never changes the open island")
    m.mode = .compact
    check(m.targetSize == before, "tucks away completely")
    print("Defaults")
    check(OpenMode(rawValue: "") == nil && Updater.enabled == false, "the updater stays off without a repo and key")

    print("The real island, with a pretend pointer")
    NSApplication.shared.setActivationPolicy(.accessory)
    P.defaults.setVolatileDomain(["openMode": "click", "eyes": true, "restDelay": 0.4, "tips": false, "haptics": false, "help.seen": Help.news?.id ?? ""], forName: UserDefaults.argumentDomain)
    let island = IslandController()
    @MainActor func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
    let screen = island.lightScreen
    @MainActor func at(_ dx: CGFloat, _ down: CGFloat) -> CGPoint { CGPoint(x: island.lightPill.midX + dx, y: screen.frame.maxY - down) }
    @MainActor func go(_ p: CGPoint) { island.pointer = { p }; island.pointerMoved() }
    let away = CGPoint(x: screen.frame.midX, y: screen.frame.midY)
    go(away)
    if Motion.reduceMotion { print("  skip (Reduce Motion is on)") }
    else {
        go(at(0, 10)); wait(1.2)
        check(m.mode == .compact && EyesModel.shared.out, "click mode: the eyes come out and it stays closed")
        go(at(60, 10)); wait(0.1)
        check(EyesModel.shared.look.x > 0.4, "they follow the pointer")
        go(away); wait(0.5)
        check(!EyesModel.shared.out, "they tuck in when it leaves")
    }
    P.defaults.setVolatileDomain(["openMode": "rest", "eyes": true, "restDelay": 0.4, "tips": false, "haptics": false, "help.seen": Help.news?.id ?? ""], forName: UserDefaults.argumentDomain)
    for x in stride(from: -80.0, through: 80, by: 10) { go(at(x, 10)); wait(0.03) }
    check(m.mode == .compact, "rest mode: sweeping across doesn't open it")
    wait(0.7)
    check(m.mode == .expanded && !EyesModel.shared.out, "resting does")
    island.collapse(); wait(1.2)
    check(m.mode == .compact, "Esc closes it for good while the pointer stays")
    go(away); wait(0.2); go(at(0, 10)); wait(0.7)
    check(m.mode == .expanded, "coming back and resting opens it again")
    go(away); wait(0.6)
    check(m.mode == .compact, "leaving closes it")
    print("Something arrived")
    LinkGlow.shared.flash()
    check(LinkGlow.shared.lit && m.displayMode == .compact, "the border lights up, the island stays its size")
    island.expand(pinned: true)
    check(m.tab == .link, "a click opens Nearby")
    island.collapse(); wait(LinkGlow.hold + 0.3)
    check(!LinkGlow.shared.lit && !LinkGlow.shared.fresh, "then it goes out, and a click opens the usual tab again")
}
print(failures == 0 ? "All eyes tests passed" : "\(failures) failed"); exit(failures == 0 ? 0 : 1)
