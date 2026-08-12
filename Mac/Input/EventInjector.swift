import Foundation
import CoreGraphics
import AppKit

enum EventInjector {
    private static let source: CGEventSource? = CGEventSource(stateID: .hidSystemState)

    private static let cursorLock = NSLock()
    private static var virtualCursor: CGPoint = .zero
    private static var cursorInitialized = false
    private static var heldButtons: Set<CGMouseButton.RawValue> = []

    static func currentMouseLocation() -> CGPoint {
        let event = CGEvent(source: source)
        return event?.location ?? .zero
    }

    /// Re-sync the virtual cursor with the system cursor — call when no fingers are down
    /// so user's other input devices (real mouse) don't fight us.
    static func resyncCursor() {
        cursorLock.lock()
        virtualCursor = currentMouseLocation()
        cursorInitialized = true
        cursorLock.unlock()
    }

    static func moveCursor(by delta: CGVector) {
        cursorLock.lock()
        if !cursorInitialized {
            virtualCursor = currentMouseLocation()
            cursorInitialized = true
        }
        virtualCursor.x += delta.dx
        virtualCursor.y += delta.dy
        let target = clampToScreens(virtualCursor)
        virtualCursor = target
        let heldLeft = heldButtons.contains(CGMouseButton.left.rawValue)
        let heldRight = heldButtons.contains(CGMouseButton.right.rawValue)
        cursorLock.unlock()

        let eventType: CGEventType
        let button: CGMouseButton
        if heldLeft {
            eventType = .leftMouseDragged
            button = .left
        } else if heldRight {
            eventType = .rightMouseDragged
            button = .right
        } else {
            eventType = .mouseMoved
            button = .left
        }
        let move = CGEvent(mouseEventSource: source, mouseType: eventType,
                           mouseCursorPosition: target, mouseButton: button)
        move?.setIntegerValueField(.mouseEventDeltaX, value: Int64(delta.dx))
        move?.setIntegerValueField(.mouseEventDeltaY, value: Int64(delta.dy))
        move?.post(tap: .cghidEventTap)
    }

    static func mouseDown(button: CGMouseButton = .left) {
        cursorLock.lock()
        if !cursorInitialized {
            virtualCursor = currentMouseLocation()
            cursorInitialized = true
        }
        heldButtons.insert(button.rawValue)
        let pt = virtualCursor
        cursorLock.unlock()

        let type: CGEventType = button == .left ? .leftMouseDown : (button == .right ? .rightMouseDown : .otherMouseDown)
        let event = CGEvent(mouseEventSource: source, mouseType: type,
                            mouseCursorPosition: pt, mouseButton: button)
        event?.setIntegerValueField(.mouseEventClickState, value: 1)
        event?.post(tap: .cghidEventTap)
    }

    static func mouseUp(button: CGMouseButton = .left) {
        cursorLock.lock()
        heldButtons.remove(button.rawValue)
        let pt = virtualCursor
        cursorLock.unlock()

        let type: CGEventType = button == .left ? .leftMouseUp : (button == .right ? .rightMouseUp : .otherMouseUp)
        let event = CGEvent(mouseEventSource: source, mouseType: type,
                            mouseCursorPosition: pt, mouseButton: button)
        event?.setIntegerValueField(.mouseEventClickState, value: 1)
        event?.post(tap: .cghidEventTap)
    }

    static func click(button: CGMouseButton = .left) {
        mouseDown(button: button)
        mouseUp(button: button)
    }

    static func drag(to point: CGPoint, button: CGMouseButton = .left) {
        let type: CGEventType = button == .left ? .leftMouseDragged : (button == .right ? .rightMouseDragged : .otherMouseDragged)
        let event = CGEvent(mouseEventSource: source, mouseType: type,
                            mouseCursorPosition: point, mouseButton: button)
        event?.post(tap: .cghidEventTap)
    }

    enum MomentumPhase: Int64 {
        case none = 0
        case began = 1
        case changed = 2
        case ended = 4
    }

    /// High-precision continuous scroll. dx/dy are pixels (can be fractional).
    /// Internally encoded as Q16.16 fixed-point so sub-pixel motion isn't quantized.
    static func scrollPrecise(dx: Double, dy: Double,
                              phase: CGScrollPhase = .changed,
                              momentum: MomentumPhase = .none) {
        let pixelDy = Int32(dy.rounded())
        let pixelDx = Int32(dx.rounded())
        guard let event = CGEvent(scrollWheelEvent2Source: source,
                                  units: .pixel,
                                  wheelCount: 2,
                                  wheel1: pixelDy,
                                  wheel2: pixelDx,
                                  wheel3: 0) else { return }
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase.rawValue))
        if momentum != .none {
            event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum.rawValue)
        }
        // Sub-pixel deltas via fixed-point fields (kCGScrollWheelEventFixedPtDeltaAxis1/2 = 93/94)
        let fixed1 = Int64((dy * 65536.0).rounded())
        let fixed2 = Int64((dx * 65536.0).rounded())
        if let axis1 = CGEventField(rawValue: 93) { event.setIntegerValueField(axis1, value: fixed1) }
        if let axis2 = CGEventField(rawValue: 94) { event.setIntegerValueField(axis2, value: fixed2) }
        event.post(tap: .cghidEventTap)
    }

    static func scroll(dx: Int32, dy: Int32, phase: CGScrollPhase = .changed) {
        scrollPrecise(dx: Double(dx), dy: Double(dy), phase: phase, momentum: .none)
    }

    // MARK: - Private gesture API (kCGEventGesture = 29)

    private static let gestureEventType = CGEventType(rawValue: 29)!

    private enum GestureField: Int {
        case subtype = 110
        case phase = 132
        case value = 113
        case directionInt = 119
        case swipeMotion = 123
    }

    private enum GestureSubtype: Int64 {
        case beginEnd = 0
        case rotate = 5
        case swipe = 6
        case magnify = 8
        case smartMagnify = 18
    }

    private enum NSPhase: Int64 {
        case began = 1
        case stationary = 2
        case changed = 4
        case ended = 8
        case cancelled = 16
        case mayBegin = 32
    }

    private static func field(_ raw: Int) -> CGEventField {
        CGEventField(rawValue: UInt32(raw))!
    }

    static func magnify(amount: Double, phase: NSEvent.Phase) {
        guard let event = CGEvent(source: source) else { return }
        event.type = gestureEventType
        event.setIntegerValueField(field(GestureField.subtype.rawValue), value: GestureSubtype.magnify.rawValue)
        event.setIntegerValueField(field(GestureField.phase.rawValue), value: Int64(phase.rawValue))
        event.setDoubleValueField(field(GestureField.value.rawValue), value: amount)
        event.post(tap: .cghidEventTap)
    }

    static func rotate(degrees: Double, phase: NSEvent.Phase) {
        guard let event = CGEvent(source: source) else { return }
        event.type = gestureEventType
        event.setIntegerValueField(field(GestureField.subtype.rawValue), value: GestureSubtype.rotate.rawValue)
        event.setIntegerValueField(field(GestureField.phase.rawValue), value: Int64(phase.rawValue))
        event.setDoubleValueField(field(GestureField.value.rawValue), value: degrees)
        event.post(tap: .cghidEventTap)
    }

    /// 3-finger swipe → Mission Control / app switch.
    /// direction: -1 = left, +1 = right (horizontal); for vertical use swipeVertical.
    static func swipeHorizontal(direction: Int) {
        sendSwipe(field: .directionInt, value: Int64(direction))
    }

    static func swipeVertical(direction: Int) {
        sendSwipe(field: .swipeMotion, value: Int64(direction))
    }

    private static func sendSwipe(field gf: GestureField, value: Int64) {
        guard let event = CGEvent(source: source) else { return }
        event.type = gestureEventType
        event.setIntegerValueField(field(GestureField.subtype.rawValue), value: GestureSubtype.swipe.rawValue)
        event.setIntegerValueField(field(gf.rawValue), value: value)
        event.post(tap: .cghidEventTap)
    }

    /// Send Mission Control via simulated F3 keypress as a robust fallback.
    static func missionControl() {
        keyTap(virtual: 0xA0)
    }

    static func appExpose() {
        keyTap(virtual: 0xA1)
    }

    static func launchpad() {
        keyTap(virtual: 0x83)
    }

    private static func keyTap(virtual: CGKeyCode) {
        let down = CGEvent(keyboardEventSource: source, virtualKey: virtual, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: virtual, keyDown: false)
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }

    private static func clampToScreens(_ pt: CGPoint) -> CGPoint {
        // CGEvent uses Quartz coords (top-left origin, y down); NSScreen.frame uses AppKit (bottom-left, y up).
        // Mixing them clamps the vertical range to the main display height, so use CGDisplayBounds.
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)
        let rects = ids.map { CGDisplayBounds($0) }
        guard !rects.isEmpty else { return pt }

        // Already on a display: leave it alone.
        if rects.contains(where: { $0.contains(pt) }) { return pt }

        // A union is one rectangle, so on layouts that do not tile cleanly it covers
        // regions no display occupies (e.g. 1312x848 built-in with a 2560x1440 external
        // to its left leaves x 0..1312, y 848..1440 empty). A cursor driven in there is
        // off-screen and disappears — snap it to the nearest display instead.
        var best = pt
        var bestDist = Double.infinity
        for r in rects {
            let cx = min(max(pt.x, r.minX), r.maxX - 1)
            let cy = min(max(pt.y, r.minY), r.maxY - 1)
            let d = Double(hypot(pt.x - cx, pt.y - cy))
            if d < bestDist { bestDist = d; best = CGPoint(x: cx, y: cy) }
        }
        return best
    }
}
