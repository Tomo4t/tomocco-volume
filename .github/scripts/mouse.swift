// Real clicks and drags for the build server: mouse [right] X Y [toX toY]
import CoreGraphics
import Foundation

let a = CommandLine.arguments.dropFirst().compactMap { Double($0) }
let isRight = CommandLine.arguments.contains("right")
let source = CGEventSource(stateID: .hidSystemState)
func post(_ type: CGEventType, _ x: Double, _ y: Double, wait: UInt32) {
    CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: CGPoint(x: x, y: y), mouseButton: isRight ? .right : .left)?.post(tap: .cghidEventTap)
    usleep(wait)
}
post(.mouseMoved, a[0], a[1], wait: 80_000)
post(isRight ? .rightMouseDown : .leftMouseDown, a[0], a[1], wait: 60_000)
var end = (a[0], a[1])
if a.count == 4 {
    for step in 1...20 {
        let t = Double(step) / 20
        end = (a[0] + (a[2] - a[0]) * t, a[1] + (a[3] - a[1]) * t)
        post(.leftMouseDragged, end.0, end.1, wait: 15_000)
    }
}
post(isRight ? .rightMouseUp : .leftMouseUp, end.0, end.1, wait: 80_000)
