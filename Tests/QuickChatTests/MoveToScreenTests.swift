import AppKit
import Testing
@testable import QuickChat

/// `QuickChatPanel.frame(_:movedFrom:to:)`: where the panel lands on another display.
struct MoveToScreenTests {
    private let laptop = NSRect(x: 0, y: 0, width: 1500, height: 900)
    private let monitor = NSRect(x: 1500, y: -200, width: 2500, height: 1400)
    private let size = NSSize(width: 420, height: 560)

    private func moved(_ frame: NSRect, from: NSRect, to: NSRect) -> NSRect {
        QuickChatPanel.frame(frame, movedFrom: from, to: to)
    }

    @Test func cornersStayCorners() {
        let topRight = NSRect(origin: NSPoint(x: laptop.maxX - size.width, y: laptop.maxY - size.height), size: size)
        #expect(moved(topRight, from: laptop, to: monitor)
                == NSRect(origin: NSPoint(x: monitor.maxX - size.width, y: monitor.maxY - size.height), size: size))
        let bottomLeft = NSRect(origin: laptop.origin, size: size)
        #expect(moved(bottomLeft, from: laptop, to: monitor) == NSRect(origin: monitor.origin, size: size))
    }

    @Test func centerStaysCentered() {
        let centered = NSRect(x: laptop.midX - size.width / 2, y: laptop.midY - size.height / 2,
                              width: size.width, height: size.height)
        let result = moved(centered, from: laptop, to: monitor)
        #expect(result.midX == monitor.midX && result.midY == monitor.midY && result.size == size)
    }

    @Test func roundTripReturnsToTheSameSpot() {
        let frame = NSRect(origin: NSPoint(x: 300, y: 120), size: size)
        #expect(moved(moved(frame, from: laptop, to: monitor), from: monitor, to: laptop) == frame)
    }

    @Test func tooBigForTheTargetShrinksToFit() {
        let big = NSRect(x: 1600, y: 0, width: 2000, height: 1200)
        #expect(moved(big, from: monitor, to: laptop) == laptop)
    }

    @Test func partlyOffscreenIsPulledBackOn() {
        let hanging = NSRect(origin: NSPoint(x: -100, y: laptop.maxY - 100), size: size)
        #expect(moved(hanging, from: laptop, to: monitor)
                == NSRect(origin: NSPoint(x: monitor.minX, y: monitor.maxY - size.height), size: size))
    }

    @Test func fromAnAreaJustAroundTheFrameCenters() {
        let lost = NSRect(origin: NSPoint(x: 5000, y: 5000), size: size)
        let result = moved(lost, from: lost.insetBy(dx: -1, dy: -1), to: monitor)
        #expect(result.midX == monitor.midX && result.midY == monitor.midY)
    }
}
