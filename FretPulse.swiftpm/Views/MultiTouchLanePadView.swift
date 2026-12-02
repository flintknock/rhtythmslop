import SwiftUI
#if os(iOS)
import UIKit

/// True zero-latency multi-touch overlay backed by UIKit so 2–5 finger chords work
/// reliably on iPad touchscreens without SwiftUI gesture conflicts.
struct MultiTouchLanePadView: UIViewRepresentable {
    let laneCount: Int
    let onLaneTouchDown: (Int) -> Void
    let onLaneTouchUp: (Int) -> Void

    func makeUIView(context: Context) -> MultiTouchLaneUIView {
        let view = MultiTouchLaneUIView()
        view.laneCount = laneCount
        view.onLaneTouchDown = onLaneTouchDown
        view.onLaneTouchUp = onLaneTouchUp
        return view
    }

    func updateUIView(_ uiView: MultiTouchLaneUIView, context: Context) {
        uiView.laneCount = laneCount
        uiView.onLaneTouchDown = onLaneTouchDown
        uiView.onLaneTouchUp = onLaneTouchUp
    }
}

final class MultiTouchLaneUIView: UIView {
    var laneCount: Int = 5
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

    private func laneForPoint(_ point: CGPoint) -> Int {
        guard bounds.width > 1, laneCount > 0 else { return 0 }
        let normalized = min(max(point.x / bounds.width, 0.0), 0.9999)
        return min(laneCount - 1, max(0, Int(normalized * CGFloat(laneCount))))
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

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let id = ObjectIdentifier(touch)
            let lane = laneForPoint(touch.location(in: self))
            touchToLane[id] = lane
            incrementLane(lane)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let id = ObjectIdentifier(touch)
            let newLane = laneForPoint(touch.location(in: self))
            if let oldLane = touchToLane[id], oldLane != newLane {
                touchToLane[id] = newLane
                decrementLane(oldLane)
                incrementLane(newLane)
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

/// Mouse/trackpad fallback overlay on macOS when on-screen lane pads are enabled.
struct MultiTouchLanePadView: NSViewRepresentable {
    let laneCount: Int
    let onLaneTouchDown: (Int) -> Void
    let onLaneTouchUp: (Int) -> Void

    func makeNSView(context: Context) -> MultiTouchLaneNSView {
        let view = MultiTouchLaneNSView()
        view.laneCount = laneCount
        view.onLaneTouchDown = onLaneTouchDown
        view.onLaneTouchUp = onLaneTouchUp
        return view
    }

    func updateNSView(_ nsView: MultiTouchLaneNSView, context: Context) {
        nsView.laneCount = laneCount
        nsView.onLaneTouchDown = onLaneTouchDown
        nsView.onLaneTouchUp = onLaneTouchUp
    }
}

final class MultiTouchLaneNSView: NSView {
    var laneCount: Int = 5
    var onLaneTouchDown: ((Int) -> Void)?
    var onLaneTouchUp: ((Int) -> Void)?

    private var activeLane: Int?

    private func laneForPoint(_ point: CGPoint) -> Int {
        guard bounds.width > 1, laneCount > 0 else { return 0 }
        let normalized = min(max(point.x / bounds.width, 0.0), 0.9999)
        return min(laneCount - 1, max(0, Int(normalized * CGFloat(laneCount))))
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        let lane = laneForPoint(pt)
        activeLane = lane
        onLaneTouchDown?(lane)
    }

    override func mouseDragged(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        let newLane = laneForPoint(pt)
        if let old = activeLane, old != newLane {
            activeLane = newLane
            onLaneTouchUp?(old)
            onLaneTouchDown?(newLane)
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
