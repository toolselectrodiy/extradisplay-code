import ApplicationServices
import Foundation

final class InputEventInjector {
    enum PointerPhase: String, Decodable {
        case down
        case move
        case up
        case cancel
    }

    enum GestureAction: String, Decodable {
        case secondaryClick
        case zoomIn
        case zoomOut
        case browserBack
        case browserForward
    }

    private let eventSource = CGEventSource(stateID: .hidSystemState)
    private var isPointerDown = false

    func injectClick(normalizedX: Double, normalizedY: Double, metadata: FrameMetadata) {
        injectPointer(phase: .down, normalizedX: normalizedX, normalizedY: normalizedY, metadata: metadata)
        injectPointer(phase: .up, normalizedX: normalizedX, normalizedY: normalizedY, metadata: metadata)
    }

    func injectPointer(phase: PointerPhase, normalizedX: Double, normalizedY: Double, metadata: FrameMetadata) {
        let point = displayPoint(normalizedX: normalizedX, normalizedY: normalizedY, metadata: metadata)

        switch phase {
        case .down:
            postMouse(type: .mouseMoved, at: point)
            postMouse(type: .leftMouseDown, at: point, button: .left)
            isPointerDown = true
        case .move:
            postMouse(type: isPointerDown ? .leftMouseDragged : .mouseMoved, at: point, button: .left)
        case .up:
            postMouse(type: isPointerDown ? .leftMouseUp : .mouseMoved, at: point, button: .left)
            isPointerDown = false
        case .cancel:
            if isPointerDown {
                postMouse(type: .leftMouseUp, at: point, button: .left)
            }
            isPointerDown = false
        }
    }

    func injectScroll(deltaX: Double, deltaY: Double, normalizedX: Double, normalizedY: Double, metadata: FrameMetadata) {
        let point = displayPoint(normalizedX: normalizedX, normalizedY: normalizedY, metadata: metadata)
        postMouse(type: .mouseMoved, at: point)

        let wheelX = Int32(clamp(deltaX, min: -120, max: 120))
        let wheelY = Int32(clamp(deltaY, min: -120, max: 120))
        guard wheelX != 0 || wheelY != 0 else { return }

        postScroll(wheelX: wheelX, wheelY: wheelY)
    }

    private func postScroll(wheelX: Int32, wheelY: Int32, flags: CGEventFlags = []) {
        let event = CGEvent(
            scrollWheelEvent2Source: eventSource,
            units: .pixel,
            wheelCount: 2,
            wheel1: wheelY,
            wheel2: wheelX,
            wheel3: 0
        )
        event?.flags = flags
        event?.post(tap: .cghidEventTap)
    }

    func injectGesture(action: GestureAction, normalizedX: Double, normalizedY: Double, metadata: FrameMetadata) {
        let point = displayPoint(normalizedX: normalizedX, normalizedY: normalizedY, metadata: metadata)

        if isPointerDown {
            postMouse(type: .leftMouseUp, at: point, button: .left)
            isPointerDown = false
        }

        switch action {
        case .secondaryClick:
            postMouse(type: .mouseMoved, at: point, button: .right)
            postMouse(type: .rightMouseDown, at: point, button: .right)
            postMouse(type: .rightMouseUp, at: point, button: .right)
        case .zoomIn:
            postKey(keyCode: 24, flags: .maskCommand)
        case .zoomOut:
            postKey(keyCode: 27, flags: .maskCommand)
        case .browserBack:
            postKey(keyCode: 33, flags: .maskCommand)
        case .browserForward:
            postKey(keyCode: 30, flags: .maskCommand)
        }
    }

    private func postMouse(type: CGEventType, at point: CGPoint, button: CGMouseButton = .left) {
        let event = CGEvent(mouseEventSource: eventSource, mouseType: type, mouseCursorPosition: point, mouseButton: button)
        event?.setIntegerValueField(.mouseEventButtonNumber, value: button == .right ? 1 : 0)
        if type == .leftMouseDown || type == .leftMouseUp || type == .rightMouseDown || type == .rightMouseUp {
            event?.setIntegerValueField(.mouseEventClickState, value: 1)
        }
        event?.post(tap: .cghidEventTap)
    }

    private func postKey(keyCode: CGKeyCode, flags: CGEventFlags) {
        let keyDown = CGEvent(keyboardEventSource: eventSource, virtualKey: keyCode, keyDown: true)
        let keyUp = CGEvent(keyboardEventSource: eventSource, virtualKey: keyCode, keyDown: false)
        keyDown?.flags = flags
        keyUp?.flags = flags
        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }

    private func clamp(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }

    private func clamp(_ value: Double, min minimum: Double, max maximum: Double) -> Double {
        Swift.min(Swift.max(value, minimum), maximum)
    }

    private func displayPoint(normalizedX: Double, normalizedY: Double, metadata: FrameMetadata) -> CGPoint {
        let bounds = metadata.displayBounds
        return CGPoint(
            x: bounds.origin.x + CGFloat(clamp(normalizedX)) * bounds.width,
            y: bounds.origin.y + CGFloat(clamp(normalizedY)) * bounds.height
        )
    }
}
