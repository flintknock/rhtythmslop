import SwiftUI
#if os(iOS)
import UIKit

/// True zero-latency multi-touch overlay aligned pixel-for-pixel with the 5 strikeline
/// circles on the highway so players can tap the circles directly (including 2–5 finger chords).
struct MultiTouchLanePadView: UIViewRepresentable {
    let laneCount: Int
    let isEnabled: Bool
    let onLaneTouchDown: (Int) -> Void
    let onLaneTouchUp: (Int) -> Void

    func makeUIView(context: Context) -> MultiTouchLaneUIView {
        let view = MultiTouchLaneUIView()
        view.laneCount = laneCount
        view.isInputEnabled = isEnabled
        view.onLaneTouchDown = onLaneTouchDown
        view.onLaneTouchUp = onLaneTouchUp
        return view
    }

    func updateUIView(_ uiView: MultiTouchLaneUIView, context: Context) {
        uiView.laneCount = laneCount
        uiView.isInputEnabled = isEnabled
        uiView.onLaneTouchDown = onLaneTouchDown
        uiView.onLaneTouchUp = onLaneTouchUp
    }
}

final class MultiTouchLaneUIView: UIView {
    var laneCount: Int = 5
    var isInputEnabled: Bool = true {
        didSet {
            if !isInputEnabled {
                releaseAllTouches()
            }
        }
    }
    var onLaneTouchDown: ((Int) -> Void)?
    var onLaneTouchUp: ((Int) -> Void)?

    private var touchToLane: [ObjectIdentifier: Int] = [:]
    private var laneTouchCounts: [Int] = Array(repeating: 0, count: 5)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        isMultipleTouchEnabled = true
        backgroundColor = .clear
    }

    private func laneForPoint(_ point: CGPoint) -> Int? {
        HighwayLayout(size: bounds.size).visualLane(for: point, laneCount: laneCount)
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard isInputEnabled else { return false }
        return laneForPoint(point) != nil
    }

    private func incrementLane(_ lane: Int) {
        guard lane >= 0 && lane < laneTouchCounts.count else { return }
        laneTouchCounts[lane] += 1
        if laneTouchCounts[lane] == 1 {
            onLaneTouchDown?(lane)
        }
    }

    private func decrementLane(_ lane: Int) {
        guard lane >= 0 && lane < laneTouchCounts.count else { return }
        laneTouchCounts[lane] = max(0, laneTouchCounts[lane] - 1)
        if laneTouchCounts[lane] == 0 {
            onLaneTouchUp?(lane)
        }
    }

    private func releaseAllTouches() {
        touchToLane.removeAll()
        for lane in 0..<laneTouchCounts.count {
            if laneTouchCounts[lane] > 0 {
                laneTouchCounts[lane] = 0
                onLaneTouchUp?(lane)
            }
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard isInputEnabled else { return }
        for touch in touches {
            let id = ObjectIdentifier(touch)
            if let lane = laneForPoint(touch.location(in: self)) {
                touchToLane[id] = lane
                incrementLane(lane)
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard isInputEnabled else { return }
        for touch in touches {
            let id = ObjectIdentifier(touch)
            let newLane = laneForPoint(touch.location(in: self))
            let oldLane = touchToLane[id]
            if oldLane != newLane {
                if let old = oldLane {
                    decrementLane(old)
                }
                if let next = newLane {
                    touchToLane[id] = next
                    incrementLane(next)
                } else {
                    touchToLane.removeValue(forKey: id)
                }
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let id = ObjectIdentifier(touch)
            if let lane = touchToLane.removeValue(forKey: id) {
                decrementLane(lane)
            }
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        touchesEnded(touches, with: event)
    }
}
#elseif os(macOS)
import AppKit

/// Direct mouse/trackpad click overlay aligned with the 5 strikeline circles on macOS.
struct MultiTouchLanePadView: NSViewRepresentable {
    let laneCount: Int
    let isEnabled: Bool
    let onLaneTouchDown: (Int) -> Void
    let onLaneTouchUp: (Int) -> Void

    func makeNSView(context: Context) -> MultiTouchLaneNSView {
        let view = MultiTouchLaneNSView()
        view.laneCount = laneCount
        view.isInputEnabled = isEnabled
        view.onLaneTouchDown = onLaneTouchDown
        view.onLaneTouchUp = onLaneTouchUp
        return view
    }

    func updateNSView(_ nsView: MultiTouchLaneNSView, context: Context) {
        nsView.laneCount = laneCount
        nsView.isInputEnabled = isEnabled
        nsView.onLaneTouchDown = onLaneTouchDown
        nsView.onLaneTouchUp = onLaneTouchUp
    }
}

final class MultiTouchLaneNSView: NSView {
    var laneCount: Int = 5
    var isInputEnabled: Bool = true {
        didSet {
            if !isInputEnabled, let old = activeLane {
                activeLane = nil
                onLaneTouchUp?(old)
            }
        }
    }
    var onLaneTouchDown: ((Int) -> Void)?
    var onLaneTouchUp: ((Int) -> Void)?

    private var activeLane: Int?

    override var isFlipped: Bool { true }

    private func laneForPoint(_ point: CGPoint) -> Int? {
        HighwayLayout(size: bounds.size).visualLane(for: point, laneCount: laneCount)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard isInputEnabled else { return nil }
        let local = convert(point, from: superview)
        return laneForPoint(local) != nil ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        guard isInputEnabled else { return }
        let pt = convert(event.locationInWindow, from: nil)
        if let lane = laneForPoint(pt) {
            activeLane = lane
            onLaneTouchDown?(lane)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard isInputEnabled else { return }
        let pt = convert(event.locationInWindow, from: nil)
        let newLane = laneForPoint(pt)
        if activeLane != newLane {
            if let old = activeLane {
                onLaneTouchUp?(old)
            }
            activeLane = newLane
            if let next = newLane {
                onLaneTouchDown?(next)
            }
        }
    }

    override func mouseUp(with event: NSEvent) {
        if let old = activeLane {
            activeLane = nil
            onLaneTouchUp?(old)
        }
    }
}
#endif
