import SwiftUI

/// Shared perspective geometry for the 5-lane highway so both the Canvas renderer
/// and the direct-tap circle multi-touch overlay align pixel-for-pixel.
struct HighwayLayout {
    let size: CGSize
    let perspectiveK: Double = 1.65

    var horizonY: CGFloat { size.height * 0.08 }
    var strikelineY: CGFloat { size.height * 0.84 }
    var bottomY: CGFloat { size.height * 0.99 }

    var highwayBottomWidth: CGFloat { min(size.width * 0.92, size.height * 0.94) }
    var highwayTopWidth: CGFloat { highwayBottomWidth * 0.25 }
    var centerX: CGFloat { size.width * 0.5 }

    var strikeHalfWidth: CGFloat { halfWidthForProgress(1.0) }
    var laneWidthAtStrike: CGFloat { (strikeHalfWidth * 2.0) / CGFloat(LanePalette.laneCount) }

    func perspT(_ p: Double) -> Double {
        let clamped = max(-0.08, min(1.22, p))
        return clamped / (1.0 + perspectiveK * (1.0 - clamped))
    }

    func yForProgress(_ p: Double) -> CGFloat {
        let t = perspT(p)
        return horizonY + (strikelineY - horizonY) * CGFloat(t)
    }

    func halfWidthForProgress(_ p: Double) -> CGFloat {
        let t = perspT(p)
        let width = highwayTopWidth + (highwayBottomWidth - highwayTopWidth) * CGFloat(t)
        return width * 0.5
    }

    /// Maps a screen-space tap/click near the strikeline circles to a visual lane index (0..<laneCount),
    /// or `nil` if the touch is outside the playable circle target zone.
    func visualLane(for point: CGPoint, laneCount: Int = LanePalette.laneCount) -> Int? {
        guard size.width > 40, size.height > 40, laneCount > 0 else { return nil }

        // Generous vertical tap band centered around the strikeline circles down to the bottom edge
        let minTouchY = strikelineY - max(125, size.height * 0.26)
        guard point.y >= minTouchY && point.y <= size.height else { return nil }

        let strikeLeft = centerX - strikeHalfWidth
        let strikeRight = centerX + strikeHalfWidth
        let edgeMargin = laneWidthAtStrike * 0.55

        guard point.x >= (strikeLeft - edgeMargin) && point.x <= (strikeRight + edgeMargin) else {
            return nil
        }

        let normalized = min(max((point.x - strikeLeft) / max(1, strikeRight - strikeLeft), 0.0), 0.9999)
        return min(laneCount - 1, max(0, Int(normalized * CGFloat(laneCount))))
    }
}

/// High-FPS 3D perspective Rock Band / Guitar Hero note highway rendered via SwiftUI Canvas.
struct HighwayCanvasView: View {
    let songTime: Double
    let song: SongItem
    let notes: [Note]
    let noteStates: [RuntimeNoteState]
    let settings: PlaySettings
    let laneHeld: [Bool]
    let activeSustainLanes: [Bool]
    let hitBursts: [HitBurstEvent]
    let isOverdriveActive: Bool
    let combo: Int
    var useKeyboardHints: Bool = false
    var showButtonHints: Bool = true

    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            guard w > 40, h > 40 else { return }

            let layout = HighwayLayout(size: size)
            let horizonY = layout.horizonY
            let strikelineY = layout.strikelineY
            let bottomY = layout.bottomY
            let highwayBottomWidth = layout.highwayBottomWidth
            let highwayTopWidth = layout.highwayTopWidth
            let centerX = layout.centerX

            func yForProgress(_ p: Double) -> CGFloat {
                layout.yForProgress(p)
            }

            func halfWidthForProgress(_ p: Double) -> CGFloat {
                layout.halfWidthForProgress(p)
            }

            func visualLane(_ logicalLane: Int) -> Int {
                settings.leftyFlip ? (LanePalette.laneCount - 1 - logicalLane) : logicalLane
            }

            func xForLane(_ logicalLane: Int, progress p: Double) -> CGFloat {
                let vLane = visualLane(logicalLane)
                let hw = halfWidthForProgress(p)
                let laneFrac = (CGFloat(vLane) + 0.5) / CGFloat(LanePalette.laneCount)
                return (centerX - hw) + laneFrac * (hw * 2.0)
            }

            // 1. Stage Ambient Glow behind the highway
            let beatDur = 60.0 / max(60.0, song.bpm)
            let beatPhase = max(0.0, (songTime - song.beatOffset)).truncatingRemainder(dividingBy: beatDur) / beatDur
            let beatPulse = max(0.0, 1.0 - beatPhase * 2.6)

            let auraColor: Color = isOverdriveActive
                ? Color(red: 0.15, green: 0.92, blue: 1.0)
                : (combo >= 30 ? Color(red: 0.82, green: 0.28, blue: 1.0) : song.accentColor)

            let glowRect = CGRect(x: centerX - highwayBottomWidth * 0.68, y: horizonY - 30, width: highwayBottomWidth * 1.36, height: h * 0.85)
            context.fill(
                Path(ellipseIn: glowRect),
                with: .radialGradient(
                    Gradient(colors: [
                        auraColor.opacity(0.24 + beatPulse * 0.14),
                        auraColor.opacity(0.05),
                        .clear
                    ]),
                    center: CGPoint(x: centerX, y: h * 0.42),
                    startRadius: 10,
                    endRadius: highwayBottomWidth * 0.72
                )
            )

            // 2. Trapezoid Highway Deck
            let topLeft = CGPoint(x: centerX - highwayTopWidth * 0.5, y: horizonY)
            let topRight = CGPoint(x: centerX + highwayTopWidth * 0.5, y: horizonY)
            let bottomScale = (bottomY - horizonY) / max(1, (strikelineY - horizonY))
            let deckBottomHalfW = (highwayTopWidth + (highwayBottomWidth - highwayTopWidth) * bottomScale) * 0.5
            let bottomLeft = CGPoint(x: centerX - deckBottomHalfW, y: bottomY)
            let bottomRight = CGPoint(x: centerX + deckBottomHalfW, y: bottomY)

            var deckPath = Path()
            deckPath.move(to: topLeft)
            deckPath.addLine(to: topRight)
            deckPath.addLine(to: bottomRight)
            deckPath.addLine(to: bottomLeft)
            deckPath.closeSubpath()

            let deckTopColor = isOverdriveActive
                ? Color(red: 0.06, green: 0.14, blue: 0.24).opacity(0.92)
                : Color(red: 0.06, green: 0.06, blue: 0.11).opacity(0.92)
            let deckMidColor = isOverdriveActive
                ? Color(red: 0.08, green: 0.22, blue: 0.34).opacity(0.96)
                : Color(red: 0.09, green: 0.09, blue: 0.16).opacity(0.96)

            context.fill(
                deckPath,
                with: .linearGradient(
                    Gradient(colors: [deckTopColor, deckMidColor, Color(red: 0.04, green: 0.04, blue: 0.08)]),
                    startPoint: CGPoint(x: centerX, y: horizonY),
                    endPoint: CGPoint(x: centerX, y: bottomY)
                )
            )

            // 3. Lane Hold Illumination Beams
            for logicalLane in 0..<LanePalette.laneCount {
                if laneHeld[logicalLane] || activeSustainLanes[logicalLane] {
                    let vLane = visualLane(logicalLane)
                    let f0 = CGFloat(vLane) / CGFloat(LanePalette.laneCount)
                    let f1 = CGFloat(vLane + 1) / CGFloat(LanePalette.laneCount)

                    let tl = CGPoint(x: topLeft.x + (topRight.x - topLeft.x) * f0, y: horizonY)
                    let tr = CGPoint(x: topLeft.x + (topRight.x - topLeft.x) * f1, y: horizonY)
                    let bl = CGPoint(x: bottomLeft.x + (bottomRight.x - bottomLeft.x) * f0, y: bottomY)
                    let br = CGPoint(x: bottomLeft.x + (bottomRight.x - bottomLeft.x) * f1, y: bottomY)

                    var laneBeam = Path()
                    laneBeam.move(to: tl)
                    laneBeam.addLine(to: tr)
                    laneBeam.addLine(to: br)
                    laneBeam.addLine(to: bl)
                    laneBeam.closeSubpath()

                    let baseCol = isOverdriveActive ? Color.cyan : LanePalette.color(for: logicalLane)
                    let intensity = activeSustainLanes[logicalLane] ? 0.34 : 0.18
                    context.fill(
                        laneBeam,
                        with: .linearGradient(
                            Gradient(colors: [.clear, baseCol.opacity(intensity * 0.5), baseCol.opacity(intensity)]),
                            startPoint: CGPoint(x: centerX, y: horizonY),
                            endPoint: CGPoint(x: centerX, y: strikelineY)
                        )
                    )
                }
            }

            // 4. Scrolling Beat & Measure Grid Lines
            let windowSeconds = settings.highwayWindowSeconds
            let firstBeatIndex = Int(floor((songTime - 0.25 - song.beatOffset) / beatDur))
            let lastBeatIndex = Int(ceil((songTime + windowSeconds - song.beatOffset) / beatDur))

            if firstBeatIndex <= lastBeatIndex {
                for beatIdx in firstBeatIndex...lastBeatIndex {
                    let beatTime = song.beatOffset + Double(beatIdx) * beatDur
                    let dt = beatTime - songTime
                    let p = 1.0 - (dt / windowSeconds)
                    guard p >= 0.0 && p <= 1.12 else { continue }

                    let y = yForProgress(p)
                    let hw = halfWidthForProgress(p)
                    let isMeasure = (beatIdx % 4 == 0)

                    var line = Path()
                    line.move(to: CGPoint(x: centerX - hw, y: y))
                    line.addLine(to: CGPoint(x: centerX + hw, y: y))

                    let alpha = min(1.0, p * 1.4) * (isMeasure ? 0.45 : 0.16)
                    context.stroke(
                        line,
                        with: .color(isOverdriveActive ? Color.cyan.opacity(alpha) : Color.white.opacity(alpha)),
                        lineWidth: isMeasure ? 2.0 : 1.0
                    )
                }
            }

            // 5. Inner Lane Dividers & Glowing Outer Rails
            for div in 1..<LanePalette.laneCount {
                let frac = CGFloat(div) / CGFloat(LanePalette.laneCount)
                let start = CGPoint(x: topLeft.x + (topRight.x - topLeft.x) * frac, y: horizonY)
                let end = CGPoint(x: bottomLeft.x + (bottomRight.x - bottomLeft.x) * frac, y: bottomY)
                var divPath = Path()
                divPath.move(to: start)
                divPath.addLine(to: end)
                context.stroke(divPath, with: .color(Color.white.opacity(0.14)), lineWidth: 1.2)
            }

            var leftRail = Path()
            leftRail.move(to: topLeft)
            leftRail.addLine(to: bottomLeft)
            var rightRail = Path()
            rightRail.move(to: topRight)
            rightRail.addLine(to: bottomRight)

            let railColor = isOverdriveActive
                ? Color(red: 0.25, green: 0.96, blue: 1.0)
                : auraColor.opacity(0.85)
            context.stroke(leftRail, with: .color(railColor), lineWidth: 3.5)
            context.stroke(rightRail, with: .color(railColor), lineWidth: 3.5)

            // 6. Strikeline Bar & 5 Directly Tappable Fret Target Circles
            let strikeHW = layout.strikeHalfWidth
            var strikeBar = Path()
            strikeBar.move(to: CGPoint(x: centerX - strikeHW, y: strikelineY))
            strikeBar.addLine(to: CGPoint(x: centerX + strikeHW, y: strikelineY))
            context.stroke(
                strikeBar,
                with: .color(isOverdriveActive ? Color.cyan.opacity(0.7) : Color.white.opacity(0.35)),
                lineWidth: 2.5
            )

            let laneWidthAtStrike = layout.laneWidthAtStrike
            for logicalLane in 0..<LanePalette.laneCount {
                let x = xForLane(logicalLane, progress: 1.0)
                let pressed = laneHeld[logicalLane]
                let laneColor = LanePalette.color(for: logicalLane)
                let rx = laneWidthAtStrike * 0.41
                let ry = rx * 0.56
                let yOffset: CGFloat = pressed ? 4.0 : 0.0

                let outerRect = CGRect(x: x - rx, y: strikelineY - ry + yOffset, width: rx * 2, height: ry * 2)

                // Subtle outer tap halo so each circle feels tactile and easy to hit directly
                context.fill(
                    Path(ellipseIn: outerRect.insetBy(dx: -6, dy: -5)),
                    with: .color(laneColor.opacity(pressed ? 0.42 : 0.12))
                )

                context.fill(
                    Path(ellipseIn: outerRect),
                    with: .color(pressed ? laneColor.opacity(0.88) : Color(red: 0.10, green: 0.10, blue: 0.16))
                )
                context.stroke(
                    Path(ellipseIn: outerRect),
                    with: .color(pressed ? .white : laneColor.opacity(0.95)),
                    lineWidth: pressed ? 3.8 : 3.0
                )

                // Inner specular ring
                let innerRect = outerRect.insetBy(dx: rx * 0.34, dy: ry * 0.34)
                context.fill(
                    Path(ellipseIn: innerRect),
                    with: .color(pressed ? .white.opacity(0.88) : laneColor.opacity(0.28))
                )

                // Controller or keyboard button hint pill below strikeline (hidden in pure touch mode)
                if showButtonHints {
                    let hintLabel = useKeyboardHints
                        ? settings.controllerPreset.keyboardLabel(for: logicalLane)
                        : settings.controllerPreset.label(for: logicalLane)
                    let labelText = Text(hintLabel)
                        .font(.system(size: max(10, min(14, laneWidthAtStrike * 0.16)), weight: .heavy, design: .rounded))
                        .foregroundColor(pressed ? .white : laneColor.opacity(0.85))
                    context.draw(labelText, at: CGPoint(x: x, y: strikelineY + ry + 16), anchor: .center)
                }
            }

            // 7. Sustain Tails (drawn BEFORE note heads so heads sit cleanly on top)
            for idx in 0..<notes.count {
                let note = notes[idx]
                guard note.isSustain else { continue }
                let state = noteStates[safe: idx] ?? .upcoming
                if state == .hit { continue }

                let headDt = note.time - songTime
                let tailDt = note.endTime - songTime
                if headDt > windowSeconds || tailDt < -0.18 { continue }

                let rawHeadP = 1.0 - (headDt / windowSeconds)
                let rawTailP = 1.0 - (tailDt / windowSeconds)

                let clampedHeadP = state == .holding ? min(1.0, rawHeadP) : min(1.12, max(0.0, rawHeadP))
                let clampedTailP = max(0.0, min(1.08, rawTailP))
                if clampedTailP >= clampedHeadP { continue }

                let yHead = yForProgress(clampedHeadP)
                let yTail = yForProgress(clampedTailP)
                let xHead = xForLane(note.lane, progress: clampedHeadP)
                let xTail = xForLane(note.lane, progress: clampedTailP)

                let wHead = (halfWidthForProgress(clampedHeadP) * 2.0 / CGFloat(LanePalette.laneCount)) * 0.17
                let wTail = (halfWidthForProgress(clampedTailP) * 2.0 / CGFloat(LanePalette.laneCount)) * 0.15

                var ribbon = Path()
                ribbon.move(to: CGPoint(x: xTail - wTail, y: yTail))
                ribbon.addLine(to: CGPoint(x: xTail + wTail, y: yTail))
                ribbon.addLine(to: CGPoint(x: xHead + wHead, y: yHead))
                ribbon.addLine(to: CGPoint(x: xHead - wHead, y: yHead))
                ribbon.closeSubpath()

                let baseCol: Color
                if state == .missed {
                    baseCol = Color.gray.opacity(0.35)
                } else if note.isStarPower || isOverdriveActive {
                    baseCol = Color(red: 0.25, green: 0.96, blue: 1.0)
                } else {
                    baseCol = LanePalette.color(for: note.lane)
                }

                let ribbonAlpha = state == .holding ? 0.92 : 0.62
                context.fill(ribbon, with: .color(baseCol.opacity(ribbonAlpha)))
                context.stroke(ribbon, with: .color(state == .holding ? .white.opacity(0.9) : baseCol), lineWidth: state == .holding ? 2.4 : 1.2)
            }

            // 8. 3D Note Gems (sorted naturally by time; earlier notes closer to bottom draw on top)
            for idx in 0..<notes.count {
                let note = notes[idx]
                let state = noteStates[safe: idx] ?? .upcoming
                if state == .hit || state == .holding { continue }

                let dt = note.time - songTime
                if dt > windowSeconds { break } // Notes are sorted by time!
                if dt < -0.18 { continue }

                let p = 1.0 - (dt / windowSeconds)
                guard p >= 0.0 && p <= 1.14 else { continue }

                let y = yForProgress(p)
                let x = xForLane(note.lane, progress: p)
                let laneW = (halfWidthForProgress(p) * 2.0) / CGFloat(LanePalette.laneCount)
                let rx = laneW * 0.38
                let ry = rx * 0.50

                let fadeAlpha = min(1.0, p * 4.5) * (state == .missed ? 0.35 : 1.0)
                let noteColor = (note.isStarPower || isOverdriveActive)
                    ? Color(red: 0.20, green: 0.95, blue: 1.0)
                    : LanePalette.color(for: note.lane)

                // Drop shadow / 3D thickness rim
                let baseRect = CGRect(x: x - rx, y: y - ry + ry * 0.22, width: rx * 2, height: ry * 2)
                context.fill(
                    Path(ellipseIn: baseRect),
                    with: .color(Color.black.opacity(0.65 * fadeAlpha))
                )

                // Outer gem body
                let gemRect = CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2)
                context.fill(
                    Path(ellipseIn: gemRect),
                    with: .color(noteColor.opacity(fadeAlpha))
                )
                context.stroke(
                    Path(ellipseIn: gemRect),
                    with: .color(Color.white.opacity(0.92 * fadeAlpha)),
                    lineWidth: max(1.2, rx * 0.09)
                )

                // Inner glowing cap (HOPO notes glow bright white in Strum Mode!)
                let showHopoGlow = settings.strumMode && note.isHopo
                let capRect = gemRect.insetBy(dx: rx * 0.30, dy: ry * 0.28)
                context.fill(
                    Path(ellipseIn: capRect),
                    with: .color(showHopoGlow ? Color.white.opacity(0.95 * fadeAlpha) : Color.white.opacity(0.55 * fadeAlpha))
                )

                // Star Power spark dot
                if note.isStarPower {
                    let starR = max(2.5, rx * 0.22)
                    let starRect = CGRect(x: x - starR, y: y - starR, width: starR * 2, height: starR * 2)
                    context.fill(Path(ellipseIn: starRect), with: .color(.white.opacity(fadeAlpha)))
                }
            }

            // 9. Strikeline Hit Burst Flares
            for burst in hitBursts {
                let age = songTime - burst.createdAt
                guard age >= 0 && age <= 0.40 else { continue }
                let norm = age / 0.40
                let x = xForLane(burst.lane, progress: 1.0)
                let ringRadius = laneWidthAtStrike * (0.30 + CGFloat(norm) * 0.54)
                let ringAlpha = (1.0 - norm) * 0.9

                let burstColor: Color
                if burst.judgement == .miss {
                    burstColor = Color.red
                } else if burst.isStarPower {
                    burstColor = Color.cyan
                } else {
                    burstColor = LanePalette.color(for: burst.lane)
                }

                let ringRect = CGRect(
                    x: x - ringRadius,
                    y: strikelineY - ringRadius * 0.54,
                    width: ringRadius * 2,
                    height: ringRadius * 1.08
                )
                context.stroke(
                    Path(ellipseIn: ringRect),
                    with: .color(burstColor.opacity(ringAlpha)),
                    lineWidth: max(1.5, 5.5 * (1.0 - CGFloat(norm)))
                )

                // Vertical light pillar flash on hit
                if burst.judgement != .miss && norm < 0.55 {
                    let pillarH = (strikelineY - horizonY) * 0.38 * CGFloat(1.0 - norm / 0.55)
                    let pillarW = laneWidthAtStrike * 0.44
                    let pillarRect = CGRect(x: x - pillarW * 0.5, y: strikelineY - pillarH, width: pillarW, height: pillarH)
                    context.fill(
                        Path(pillarRect),
                        with: .linearGradient(
                            Gradient(colors: [.clear, burstColor.opacity(0.45 * (1.0 - norm / 0.55))]),
                            startPoint: CGPoint(x: x, y: strikelineY - pillarH),
                            endPoint: CGPoint(x: x, y: strikelineY)
                        )
                    )
                }
            }
        }
    }
}
