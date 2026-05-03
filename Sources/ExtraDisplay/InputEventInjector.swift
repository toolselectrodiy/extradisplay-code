import ApplicationServices
import Foundation

final class InputEventInjector {
    func injectClick(normalizedX: Double, normalizedY: Double, metadata: FrameMetadata) {
        let bounds = metadata.displayBounds
        let point = CGPoint(
            x: bounds.origin.x + CGFloat(normalizedX) * bounds.width,
            y: bounds.origin.y + CGFloat(1.0 - normalizedY) * bounds.height
        )

        let move = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)
        let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left)
        let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left)

        [move, down, up].forEach { event in
            event?.post(tap: .cghidEventTap)
        }
    }
}
