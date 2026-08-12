import Foundation
import CoreGraphics
import AppKit

/// Translates incoming TouchPacket streams from iPhone into native macOS input events.
final class GestureEngine {
    // Sensitivity — three-stage curve mimicking macOS pointer acceleration.
    // Slow movement gets near-1:1 precision; medium and fast bursts accelerate.
    private let cursorSlowMult: Double = 1.4      // precision factor for mag < slowKnee
    private let cursorSlowKnee: Double = 4.0      // below this, low accel for precision
    private let cursorMidKnee: Double = 14.0
    private let cursorMaxMult: Double = 7.5

    // Scroll
    private let scrollGain: Double = 2.8

    // Tap/click thresholds — generous to avoid mistaking cursor moves for clicks
    private let tapDuration: TimeInterval = 0.30
    private let tapMovement: Float = 0.04          // ≈15pt on iPhone surface
    private let tapAndDragWindow: TimeInterval = 0.28

    // State
    private var tracked: [UInt32: TrackedTouch] = [:]
    private var lastPacketTs: Double?

    // Two-finger state
    private var prevPairDistance: CGFloat?
    private var prevPairAngle: CGFloat?
    private var pinchActive = false
    private var rotateActive = false

    // Scroll state
    private var scrollPhaseActive = false
    private var scrollPrevCentroid: CGPoint?
    private var scrollVelocityHistory: [(time: TimeInterval, dx: Double, dy: Double)] = []
    private var momentumTimer: DispatchSourceTimer?

    // Three-finger swipe state
    private var threeFingerStart: CGPoint?
    private var threeFingerHandled = false

    // Tap session state (one session = 0-fingers → fingers down → 0-fingers)
    private var sessionMaxFingers: Int = 0
    private var sessionStillEligible: Bool = true   // becomes false if any finger moved too far
    private var sessionBriefEligible: Bool = true   // becomes false if any finger held too long

    // Tap-and-drag
    private var dragPrimedUntil: TimeInterval = 0
    private var dragInProgress: Bool = false

    private struct TrackedTouch {
        let id: UInt32
        var startedAt: TimeInterval
        var startX: Float
        var startY: Float
        var lastX: Float
        var lastY: Float
        var maxDelta: Float
        var lastSeen: TimeInterval
    }

    func process(packet: TouchPacket) {
        let now = packet.ts
        defer { lastPacketTs = now }

        // Touch data arrives over UDP, so an .ended packet can be dropped — and it is
        // never sent at all if the app is backgrounded mid-touch. Without expiry a phantom
        // finger persists forever and a 1-finger tap is counted as 2 (right click).
        let staleCutoff = packet.ts - 1.0
        tracked = tracked.filter { $0.value.lastSeen > staleCutoff }

        let active = Set(packet.touches.filter { $0.phase != .ended && $0.phase != .cancelled }.map { $0.id })
        let prevIDs = Set(tracked.keys)

        // === Phase 1: register newly-began touches ===
        var sawBegan = false
        for sample in packet.touches where sample.phase == .began {
            tracked[sample.id] = TrackedTouch(
                id: sample.id, startedAt: now,
                startX: sample.x, startY: sample.y,
                lastX: sample.x, lastY: sample.y,
                maxDelta: 0, lastSeen: now
            )
            sawBegan = true
        }
        if sawBegan {
            // Starting a session from zero fingers: re-read where the cursor actually is.
            // If the built-in trackpad was used since, virtualCursor has drifted.
            if prevIDs.isEmpty && !dragInProgress {
                EventInjector.resyncCursor()
            }
            cancelMomentumScroll()
            // Tap-and-drag: if a 1-finger touch begins within the prime window after a recent tap,
            // press the left button so subsequent motion becomes a drag.
            if active.count == 1 && now < dragPrimedUntil && !dragInProgress {
                EventInjector.mouseDown(button: .left)
                dragInProgress = true
                dragPrimedUntil = 0
            }
        }

        // === Maintain session state ===
        sessionMaxFingers = max(sessionMaxFingers, active.count)
        for (_, t) in tracked {
            if t.maxDelta >= tapMovement { sessionStillEligible = false }
            if now - t.startedAt >= tapDuration { sessionBriefEligible = false }
        }

        let ended = prevIDs.subtracting(active)
        let fingers = active.count

        // Drop the pinch baseline when leaving 4 fingers, otherwise the next gesture
        // measures against the previous one's spread and reads inverted.
        if fingers < 4 { prevSpread = nil }

        // === Phase 2: gesture dispatch (handlers compare sample.x against tracked.lastX which holds the PREVIOUS frame's position) ===
        switch fingers {
        case 1:
            handleSingleFinger(packet: packet)
            resetMulti()
        case 2:
            handleTwoFinger(packet: packet)
            resetThree()
        case 3:
            handleThreeFinger(packet: packet)
            resetTwo()
        default:
            handleManyFinger(packet: packet, count: fingers)   // pinch -> Launchpad / Show Desktop
            handleThreeFinger(packet: packet)                  // swipe -> Mission Control / Spaces / App Expose
            resetTwo()
            // No resetThree() here: it wiped the swipe tracking state every frame.
        }

        // === Phase 3: now persist new positions for next frame ===
        for sample in packet.touches where sample.phase == .moved || sample.phase == .stationary {
            if var t = tracked[sample.id] {
                let dx = sample.x - t.startX
                let dy = sample.y - t.startY
                t.maxDelta = max(t.maxDelta, hypotf(dx, dy))
                t.lastX = sample.x
                t.lastY = sample.y
                t.lastSeen = now
                tracked[sample.id] = t
            }
        }

        // === Phase 4: lift handling ===
        for id in ended {
            tracked.removeValue(forKey: id)
        }

        if fingers == 0 {
            evaluateSessionEnd(at: now)
            finalizeScrollIfNeeded()
            finalizePinchIfNeeded()
            finalizeRotateIfNeeded()
            threeFingerStart = nil
            threeFingerHandled = false
            sessionMaxFingers = 0
            sessionStillEligible = true
            sessionBriefEligible = true
        }
    }

    private func evaluateSessionEnd(at now: TimeInterval) {
        // If we were dragging (left button held from tap-and-drag), release the drag.
        if dragInProgress {
            EventInjector.mouseUp(button: .left)
            dragInProgress = false
            return
        }

        guard sessionStillEligible && sessionBriefEligible else { return }

        switch sessionMaxFingers {
        case 1:
            EventInjector.click(button: .left)
            dragPrimedUntil = now + tapAndDragWindow
        case 2:
            EventInjector.click(button: .right)
        case 3:
            // Three-finger tap → Look Up (Cmd+Ctrl+D)
            keyChord(virtual: 0x02, flags: [.maskCommand, .maskControl])
        default:
            break
        }
    }

    // MARK: - Single finger

    private func handleSingleFinger(packet: TouchPacket) {
        guard let sample = packet.touches.first(where: { $0.phase == .moved || $0.phase == .began || $0.phase == .stationary }) else { return }
        guard let t = tracked[sample.id] else { return }

        let dx = Double(sample.x - t.lastX) * Double(packet.surfaceWidth)
        let dy = Double(sample.y - t.lastY) * Double(packet.surfaceHeight)
        guard dx != 0 || dy != 0 else { return }

        // Three-stage acceleration curve, dt-independent.
        let mag = sqrt(dx * dx + dy * dy)
        let mult: Double
        if mag < cursorSlowKnee {
            mult = cursorSlowMult
        } else if mag < cursorMidKnee {
            // Smooth ramp from slow → mid
            let t = (mag - cursorSlowKnee) / (cursorMidKnee - cursorSlowKnee)
            mult = cursorSlowMult + t * (3.5 - cursorSlowMult)
        } else {
            // Mid → max with diminishing returns
            let over = mag - cursorMidKnee
            mult = min(cursorMaxMult, 3.5 + over * 0.18)
        }
        EventInjector.moveCursor(by: CGVector(dx: dx * mult, dy: dy * mult))
    }

    // MARK: - Two fingers

    private func handleTwoFinger(packet: TouchPacket) {
        let twoTouches = packet.touches.filter { $0.phase != .ended && $0.phase != .cancelled }.prefix(2)
        guard twoTouches.count == 2 else { return }
        let a = twoTouches.first!
        let b = twoTouches.last!

        let pa = CGPoint(x: CGFloat(a.x) * CGFloat(packet.surfaceWidth),
                         y: CGFloat(a.y) * CGFloat(packet.surfaceHeight))
        let pb = CGPoint(x: CGFloat(b.x) * CGFloat(packet.surfaceWidth),
                         y: CGFloat(b.y) * CGFloat(packet.surfaceHeight))
        let centroid = CGPoint(x: (pa.x + pb.x) / 2, y: (pa.y + pb.y) / 2)
        let distance = hypot(pa.x - pb.x, pa.y - pb.y)
        let angle = atan2(pb.y - pa.y, pb.x - pa.x)

        // Pinch vs scroll discrimination: if distance change > rotation+translation, pinch
        if let prevDist = prevPairDistance {
            let distDelta = distance - prevDist
            let centDelta: CGFloat
            if let prev = scrollPrevCentroid {
                centDelta = hypot(centroid.x - prev.x, centroid.y - prev.y)
            } else {
                centDelta = 0
            }

            if abs(distDelta) > 1.5 && abs(distDelta) > centDelta * 0.6 {
                if !pinchActive {
                    EventInjector.magnify(amount: 0, phase: .began)
                    pinchActive = true
                }
                let magAmount = Double(distDelta) / 200.0
                EventInjector.magnify(amount: magAmount, phase: .changed)
            } else if let prevAngle = prevPairAngle,
                      abs(angle - prevAngle) > 0.01 && distance > 80 {
                if !rotateActive {
                    EventInjector.rotate(degrees: 0, phase: .began)
                    rotateActive = true
                }
                let degrees = Double((angle - prevAngle) * 180 / .pi)
                EventInjector.rotate(degrees: degrees, phase: .changed)
            } else if let prev = scrollPrevCentroid {
                // Natural scrolling with sub-pixel precision + velocity tracking for momentum.
                let dxRaw = (centroid.x - prev.x) * scrollGain
                let dyRaw = (centroid.y - prev.y) * scrollGain
                if dxRaw != 0 || dyRaw != 0 {
                    if !scrollPhaseActive {
                        EventInjector.scrollPrecise(dx: 0, dy: 0, phase: .began)
                        scrollPhaseActive = true
                        scrollVelocityHistory.removeAll()
                    }
                    EventInjector.scrollPrecise(dx: -Double(dxRaw), dy: Double(dyRaw),
                                                phase: .changed, momentum: .none)
                    scrollVelocityHistory.append((time: packet.ts, dx: -Double(dxRaw), dy: Double(dyRaw)))
                    // Keep only recent 120 ms of samples for velocity estimation
                    let cutoff = packet.ts - 0.12
                    while let first = scrollVelocityHistory.first, first.time < cutoff {
                        scrollVelocityHistory.removeFirst()
                    }
                }
            }
        }

        prevPairDistance = distance
        prevPairAngle = angle
        scrollPrevCentroid = centroid
    }

    // MARK: - Three fingers

    private func handleThreeFinger(packet: TouchPacket) {
        let touches = packet.touches.filter { $0.phase != .ended && $0.phase != .cancelled }
        guard touches.count >= 3 else { return }
        let cx = touches.prefix(3).reduce(CGFloat(0)) { $0 + CGFloat($1.x) } / 3.0 * CGFloat(packet.surfaceWidth)
        let cy = touches.prefix(3).reduce(CGFloat(0)) { $0 + CGFloat($1.y) } / 3.0 * CGFloat(packet.surfaceHeight)
        let centroid = CGPoint(x: cx, y: cy)

        if threeFingerStart == nil {
            threeFingerStart = centroid
            threeFingerHandled = false
        }

        guard !threeFingerHandled, let start = threeFingerStart else { return }
        let dx = centroid.x - start.x
        let dy = centroid.y - start.y
        let threshold: CGFloat = 60

        if abs(dx) > threshold && abs(dx) > abs(dy) {
            // Horizontal — switch desktops (Ctrl+Left/Right)
            if dx > 0 {
                keyChord(virtual: 0x7C, flags: .maskControl) // → Right arrow
            } else {
                keyChord(virtual: 0x7B, flags: .maskControl) // ← Left arrow
            }
            threeFingerHandled = true
        } else if abs(dy) > threshold {
            if dy < 0 {
                EventInjector.missionControl()
            } else {
                EventInjector.appExpose()
            }
            threeFingerHandled = true
        }
    }

    // MARK: - Four+ fingers

    private func handleManyFinger(packet: TouchPacket, count: Int) {
        // Detect 4-finger pinch-in for Launchpad, pinch-out for Show Desktop
        guard count >= 4 else { return }
        let active = packet.touches.filter { $0.phase != .ended && $0.phase != .cancelled }
        guard active.count >= 4 else { return }
        // Compute spread (average distance from centroid)
        let cx = active.reduce(Float(0)) { $0 + $1.x } / Float(active.count)
        let cy = active.reduce(Float(0)) { $0 + $1.y } / Float(active.count)
        let spread = active.reduce(Float(0)) { $0 + hypotf($1.x - cx, $1.y - cy) } / Float(active.count)
        if let prev = prevSpread {
            let delta = spread - prev
            if delta < -0.02 {
                EventInjector.launchpad()
                prevSpread = nil
                return
            } else if delta > 0.02 {
                // Show Desktop (F11)
                keyChord(virtual: 0x67, flags: [])
                prevSpread = nil
                return
            }
        }
        prevSpread = spread
    }
    private var prevSpread: Float?

    // MARK: - Finalize gesture phases

    private func finalizeScrollIfNeeded() {
        if scrollPhaseActive {
            EventInjector.scrollPrecise(dx: 0, dy: 0, phase: .ended)
            scrollPhaseActive = false
            startMomentumIfFlick()
        }
        scrollPrevCentroid = nil
        prevPairDistance = nil
        prevPairAngle = nil
    }

    private func startMomentumIfFlick() {
        guard scrollVelocityHistory.count >= 3 else {
            scrollVelocityHistory.removeAll()
            return
        }
        // Average of last few samples = release velocity (px per packet)
        let recent = scrollVelocityHistory.suffix(6)
        var avgDx = 0.0
        var avgDy = 0.0
        for s in recent { avgDx += s.dx; avgDy += s.dy }
        avgDx /= Double(recent.count)
        avgDy /= Double(recent.count)
        scrollVelocityHistory.removeAll()

        let speed = sqrt(avgDx * avgDx + avgDy * avgDy)
        guard speed > 1.5 else { return }   // too gentle, no momentum

        var vx = avgDx * 1.4   // momentum boost
        var vy = avgDy * 1.4
        let decay = 0.945      // ~0.5s coast at 60Hz
        let minSpeed = 0.25

        momentumTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .userInteractive))
        timer.schedule(deadline: .now(), repeating: .milliseconds(8))
        var began = false
        timer.setEventHandler { [weak self] in
            if !began {
                EventInjector.scrollPrecise(dx: 0, dy: 0, phase: .changed, momentum: .began)
                began = true
            }
            EventInjector.scrollPrecise(dx: vx, dy: vy, phase: .changed, momentum: .changed)
            vx *= decay
            vy *= decay
            if sqrt(vx * vx + vy * vy) < minSpeed {
                EventInjector.scrollPrecise(dx: 0, dy: 0, phase: .changed, momentum: .ended)
                self?.momentumTimer?.cancel()
                self?.momentumTimer = nil
            }
        }
        momentumTimer = timer
        timer.resume()
    }

    private func cancelMomentumScroll() {
        if momentumTimer != nil {
            EventInjector.scrollPrecise(dx: 0, dy: 0, phase: .changed, momentum: .ended)
            momentumTimer?.cancel()
            momentumTimer = nil
        }
    }

    private func finalizePinchIfNeeded() {
        if pinchActive {
            EventInjector.magnify(amount: 0, phase: .ended)
            pinchActive = false
        }
    }

    private func finalizeRotateIfNeeded() {
        if rotateActive {
            EventInjector.rotate(degrees: 0, phase: .ended)
            rotateActive = false
        }
    }

    private func resetTwo() {
        if scrollPhaseActive || pinchActive || rotateActive {
            finalizeScrollIfNeeded()
            finalizePinchIfNeeded()
            finalizeRotateIfNeeded()
        }
        prevPairDistance = nil
        prevPairAngle = nil
        scrollPrevCentroid = nil
    }

    private func resetThree() {
        threeFingerStart = nil
        threeFingerHandled = false
    }

    private func resetMulti() {
        resetTwo()
        resetThree()
    }

    // MARK: - Keyboard helper

    private func keyChord(virtual: CGKeyCode, flags: CGEventFlags) {
        let source = CGEventSource(stateID: .hidSystemState)
        let down = CGEvent(keyboardEventSource: source, virtualKey: virtual, keyDown: true)
        down?.flags = flags
        let up = CGEvent(keyboardEventSource: source, virtualKey: virtual, keyDown: false)
        up?.flags = flags
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }
}
