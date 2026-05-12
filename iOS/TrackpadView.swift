import SwiftUI
import UIKit

struct TrackpadRepresentable: UIViewRepresentable {
    let onTouches: (CGSize, [TouchSample]) -> Void

    func makeUIView(context: Context) -> TrackpadView {
        let view = TrackpadView()
        view.onTouches = onTouches
        return view
    }

    func updateUIView(_ uiView: TrackpadView, context: Context) {
        uiView.onTouches = onTouches
    }
}

final class TrackpadView: UIView {
    var onTouches: ((CGSize, [TouchSample]) -> Void)?

    private var touchIDs: [ObjectIdentifier: UInt32] = [:]
    private var nextID: UInt32 = 1
    private var activeSamples: [UInt32: TouchSample] = [:]

    private let lightHaptic = UIImpactFeedbackGenerator(style: .light)
    private let softHaptic = UIImpactFeedbackGenerator(style: .soft)
    private var prevFingerCount = 0

    // Continuous scroll haptic state
    private var scrollHapticAccum: CGFloat = 0
    private var prevScrollCentroid: CGPoint?
    private let scrollHapticStep: CGFloat = 32  // points between ticks

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        isMultipleTouchEnabled = true
        backgroundColor = UIColor(white: 0.06, alpha: 1)
        contentScaleFactor = UIScreen.main.scale
        lightHaptic.prepare()
        softHaptic.prepare()
    }

    private func updateHaptics(activeTouches: [TouchSample]) {
        let count = activeTouches.count

        // Finger-count transition haptic
        if count != prevFingerCount {
            if count > prevFingerCount && count >= 1 && count <= 4 {
                lightHaptic.impactOccurred(intensity: count == 1 ? 0.45 : 0.7)
            }
            prevFingerCount = count
            scrollHapticAccum = 0
            prevScrollCentroid = nil
        }

        // Continuous soft tick while two-finger scrolling
        if count == 2 {
            let avgX = activeTouches.reduce(CGFloat(0)) { $0 + CGFloat($1.x) } / 2 * bounds.width
            let avgY = activeTouches.reduce(CGFloat(0)) { $0 + CGFloat($1.y) } / 2 * bounds.height
            let centroid = CGPoint(x: avgX, y: avgY)
            if let prev = prevScrollCentroid {
                scrollHapticAccum += hypot(centroid.x - prev.x, centroid.y - prev.y)
                while scrollHapticAccum >= scrollHapticStep {
                    softHaptic.impactOccurred(intensity: 0.35)
                    scrollHapticAccum -= scrollHapticStep
                }
            }
            prevScrollCentroid = centroid
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        handle(touches, phase: .began)
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        handle(touches, phase: .moved)
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        handle(touches, phase: .ended)
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        handle(touches, phase: .cancelled)
    }

    private func handle(_ touches: Set<UITouch>, phase: TouchPhase) {
        let surface = bounds.size
        guard surface.width > 0, surface.height > 0 else { return }

        for t in touches {
            let key = ObjectIdentifier(t)
            let id: UInt32
            if let existing = touchIDs[key] {
                id = existing
            } else {
                id = nextID
                nextID &+= 1
                touchIDs[key] = id
            }

            let p = t.location(in: self)
            let nx = Float(max(0, min(1, p.x / surface.width)))
            let ny = Float(max(0, min(1, p.y / surface.height)))
            let force = (t.maximumPossibleForce > 0) ? Float(t.force / t.maximumPossibleForce) : 0
            let major = Float(t.majorRadius / max(surface.width, surface.height))

            activeSamples[id] = TouchSample(
                id: id, x: nx, y: ny,
                force: force, majorRadius: major,
                phase: phase
            )

            if phase == .ended || phase == .cancelled {
                touchIDs.removeValue(forKey: key)
            }
        }

        let snapshot = Array(activeSamples.values)
        onTouches?(surface, snapshot)

        // Purge ended/cancelled before computing haptic state for next frame
        for sample in snapshot where sample.phase == .ended || sample.phase == .cancelled {
            activeSamples.removeValue(forKey: sample.id)
        }
        updateHaptics(activeTouches: Array(activeSamples.values))
    }
}
