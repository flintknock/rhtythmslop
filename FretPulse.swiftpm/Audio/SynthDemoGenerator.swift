import Foundation

/// Generates built-in playable synth-rock WAV tracks and starter charts so the player
/// can jump straight into playing on iPad before importing their own music.
enum SynthDemoGenerator {
    struct DemoSpec {
        let id: UUID
        let title: String
        let artist: String
        let fileName: String
        let bpm: Double
        let measures: Int
        let accentHex: String
        let style: TrackStyle
    }

    enum TrackStyle {
        case neonOverdrive
        case midnightFretboard
        case hypernovaSolo
    }

    static let demoSpecs: [DemoSpec] = [
        DemoSpec(
            id: UUID(uuidString: "A1111111-1111-4111-8111-111111111101")!,
            title: "Neon Overdrive",
            artist: "FretPulse Originals",
            fileName: "demo_neon_overdrive.wav",
            bpm: 124.0,
            measures: 24,
            accentHex: "#8B5CF6",
            style: .neonOverdrive
        ),
        DemoSpec(
            id: UUID(uuidString: "A1111111-1111-4111-8111-111111111102")!,
            title: "Midnight Fretboard",
            artist: "FretPulse Originals",
            fileName: "demo_midnight_fretboard.wav",
            bpm: 142.0,
            measures: 28,
            accentHex: "#EC4899",
            style: .midnightFretboard
        ),
        DemoSpec(
            id: UUID(uuidString: "A1111111-1111-4111-8111-111111111103")!,
            title: "Hypernova Solo",
            artist: "FretPulse Originals",
            fileName: "demo_hypernova_solo.wav",
            bpm: 162.0,
            measures: 32,
            accentHex: "#06B6D4",
            style: .hypernovaSolo
        )
    ]

    static func ensureDemoTrack(spec: DemoSpec, audioDirectory: URL) throws -> SongItem {
        let fileURL = audioDirectory.appendingPathComponent(spec.fileName)
        let sampleRate: Double = 44100.0
        let beatDuration = 60.0 / spec.bpm
        let leadIn = beatDuration * 4.0 // 1 measure count-in
        let totalBeats = Double(spec.measures * 4) + 4.0
        let duration = totalBeats * beatDuration

        var waveformPeaks: [Float] = []

        if !FileManager.default.fileExists(atPath: fileURL.path) {
            let samples = synthesizeTrack(
                spec: spec,
                sampleRate: sampleRate,
                beatDuration: beatDuration,
                leadIn: leadIn,
                duration: duration
            )
            waveformPeaks = computePeaks(from: samples, bucketCount: 420)
            try writeMonoWav(samples: samples, sampleRate: Int(sampleRate), to: fileURL)
        } else {
            waveformPeaks = synthesizeFallbackPeaks(bucketCount: 420, style: spec.style)
        }

        let charts = generateCharts(spec: spec, beatDuration: beatDuration, leadIn: leadIn)

        return SongItem(
            id: spec.id,
            title: spec.title,
            artist: spec.artist,
            audioFileName: spec.fileName,
            duration: duration,
            bpm: spec.bpm,
            beatOffset: leadIn,
            waveformPeaks: waveformPeaks,
            charts: charts,
            isBuiltIn: true,
            accentHex: spec.accentHex
        )
    }

    // MARK: - Synthesis

    private struct RiffEvent {
        let beat: Double
        let midiNote: Int
        let durationBeats: Double
        let lane: Int
        let isChord: Bool
        let chordSecondLane: Int?
        let isStarPower: Bool
    }

    private static func buildRiffEvents(spec: DemoSpec) -> [RiffEvent] {
        var events: [RiffEvent] = []

        switch spec.style {
        case .neonOverdrive:
            // E minor pentatonic synth-rock groove
            let scale = [52, 55, 57, 59, 62, 64] // E3, G3, A3, B3, D4, E4
            for m in 0..<spec.measures {
                let baseBeat = Double(m * 4)
                let star = (m >= 8 && m < 10) || (m >= 18 && m < 20)
                let section = m / 4

                if section % 3 == 0 {
                    // Verse driving groove
                    let pattern: [(Double, Int, Double, Int, Bool)] = [
                        (0.0, scale[0], 0.45, 0, false),
                        (0.5, scale[1], 0.40, 1, false),
                        (1.0, scale[2], 0.45, 2, false),
                        (1.5, scale[1], 0.40, 1, false),
                        (2.0, scale[3], 0.85, 3, true),
                        (3.0, scale[2], 0.45, 2, false),
                        (3.5, scale[4], 0.45, 4, false)
                    ]
                    for item in pattern {
                        events.append(RiffEvent(
                            beat: baseBeat + item.0,
                            midiNote: item.1,
                            durationBeats: item.2,
                            lane: item.3,
                            isChord: item.4,
                            chordSecondLane: item.4 ? 1 : nil,
                            isStarPower: star
                        ))
                    }
                } else if section % 3 == 1 {
                    // Chorus soaring power chords + sustains
                    let pattern: [(Double, Int, Double, Int, Bool, Int?)] = [
                        (0.0, scale[5], 1.4, 4, true, 2),
                        (1.5, scale[4], 0.45, 3, false, nil),
                        (2.0, scale[3], 0.9, 2, true, 0),
                        (3.0, scale[2], 0.45, 1, false, nil),
                        (3.5, scale[3], 0.45, 2, false, nil)
                    ]
                    for item in pattern {
                        events.append(RiffEvent(
                            beat: baseBeat + item.0,
                            midiNote: item.1,
                            durationBeats: item.2,
                            lane: item.3,
                            isChord: item.4,
                            chordSecondLane: item.5,
                            isStarPower: star
                        ))
                    }
                } else {
                    // Synth solo arpeggio run
                    let runLanes = [0, 1, 2, 3, 4, 3, 2, 1]
                    for step in 0..<8 {
                        let lane = runLanes[(step + m) % runLanes.count]
                        let note = scale[min(lane + 1, scale.count - 1)]
                        events.append(RiffEvent(
                            beat: baseBeat + Double(step) * 0.5,
                            midiNote: note,
                            durationBeats: 0.35,
                            lane: lane,
                            isChord: step == 0,
                            chordSecondLane: step == 0 ? (lane + 2) % 5 : nil,
                            isStarPower: star
                        ))
                    }
                }
            }

        case .midnightFretboard:
            // D minor punk / pop-rock riff
            let scale = [50, 53, 55, 57, 60, 62] // D3, F3, G3, A3, C4, D4
            for m in 0..<spec.measures {
                let baseBeat = Double(m * 4)
                let star = (m >= 6 && m < 8) || (m >= 16 && m < 18) || (m >= 24 && m < 26)
                let barType = m % 4

                if barType < 3 {
                    let pattern: [(Double, Int, Double, Int, Bool)] = [
                        (0.0, scale[0], 0.35, 0, true),
                        (0.5, scale[0], 0.35, 0, false),
                        (1.0, scale[2], 0.40, 2, false),
                        (1.5, scale[3], 0.40, 3, false),
                        (2.0, scale[4], 0.80, 4, true),
                        (3.0, scale[3], 0.35, 3, false),
                        (3.5, scale[1], 0.35, 1, false)
                    ]
                    for item in pattern {
                        events.append(RiffEvent(
                            beat: baseBeat + item.0,
                            midiNote: item.1 + (barType == 2 ? 2 : 0),
                            durationBeats: item.2,
                            lane: item.3,
                            isChord: item.4,
                            chordSecondLane: item.4 ? (item.3 == 0 ? 2 : 2) : nil,
                            isStarPower: star
                        ))
                    }
                } else {
                    // Syncopated fill
                    let fill: [(Double, Int, Double, Int)] = [
                        (0.0, scale[5], 0.25, 4),
                        (0.25, scale[4], 0.25, 3),
                        (0.5, scale[3], 0.25, 2),
                        (0.75, scale[1], 0.25, 1),
                        (1.0, scale[0], 0.9, 0),
                        (2.0, scale[2], 0.45, 2),
                        (2.5, scale[3], 0.45, 3),
                        (3.0, scale[5], 0.9, 4)
                    ]
                    for item in fill {
                        events.append(RiffEvent(
                            beat: baseBeat + item.0,
                            midiNote: item.1,
                            durationBeats: item.2,
                            lane: item.3,
                            isChord: item.0 == 3.0,
                            chordSecondLane: item.0 == 3.0 ? 2 : nil,
                            isStarPower: star
                        ))
                    }
                }
            }

        case .hypernovaSolo:
            // A minor shredder / arcade metal
            let scale = [57, 60, 62, 64, 67, 69] // A3, C4, D4, E4, G4, A4
            for m in 0..<spec.measures {
                let baseBeat = Double(m * 4)
                let star = (m >= 8 && m < 10) || (m >= 20 && m < 22) || (m >= 28 && m < 30)
                let phrase = m % 4

                if phrase == 0 || phrase == 1 {
                    // Gallop riff
                    let steps: [(Double, Int, Int)] = [
                        (0.0, 0, 0), (0.5, 1, 1), (0.75, 2, 2),
                        (1.0, 3, 3), (1.5, 2, 2), (2.0, 4, 4),
                        (2.5, 3, 3), (2.75, 2, 2), (3.0, 1, 1), (3.5, 3, 3)
                    ]
                    for s in steps {
                        events.append(RiffEvent(
                            beat: baseBeat + s.0,
                            midiNote: scale[s.1] + (phrase == 1 ? 2 : 0),
                            durationBeats: 0.25,
                            lane: s.2,
                            isChord: s.0 == 0.0 || s.0 == 2.0,
                            chordSecondLane: (s.0 == 0.0 ? 2 : (s.0 == 2.0 ? 1 : nil)),
                            isStarPower: star
                        ))
                    }
                } else if phrase == 2 {
                    // Shredding 16th/8th cascade
                    let cascade = [0, 1, 2, 3, 4, 3, 2, 1, 0, 2, 4, 3, 2, 4, 3, 1]
                    for i in 0..<12 {
                        let beatOff = Double(i) * (4.0 / 12.0)
                        let lane = cascade[i % cascade.count]
                        events.append(RiffEvent(
                            beat: baseBeat + beatOff,
                            midiNote: scale[min(lane + 1, scale.count - 1)],
                            durationBeats: 0.22,
                            lane: lane,
                            isChord: false,
                            chordSecondLane: nil,
                            isStarPower: star
                        ))
                    }
                } else {
                    // Big anthem finish bar
                    let anthem: [(Double, Int, Double, Int, Bool, Int?)] = [
                        (0.0, scale[5], 1.35, 4, true, 1),
                        (1.5, scale[3], 0.45, 2, false, nil),
                        (2.0, scale[4], 0.90, 3, true, 0),
                        (3.0, scale[5], 0.95, 4, true, 2)
                    ]
                    for a in anthem {
                        events.append(RiffEvent(
                            beat: baseBeat + a.0,
                            midiNote: a.1,
                            durationBeats: a.2,
                            lane: a.3,
                            isChord: a.4,
                            chordSecondLane: a.5,
                            isStarPower: star
                        ))
                    }
                }
            }
        }

        return events
    }

    private static func synthesizeTrack(
        spec: DemoSpec,
        sampleRate: Double,
        beatDuration: Double,
        leadIn: Double,
        duration: Double
    ) -> [Float] {
        let totalSamples = Int(duration * sampleRate)
        var buffer = [Float](repeating: 0, count: totalSamples)
        let riffEvents = buildRiffEvents(spec: spec)

        // 1. Count-in hi-hat clicks during leadIn
        for beat in 0..<4 {
            let t = Double(beat) * beatDuration
            addHiHat(to: &buffer, startTime: t, sampleRate: sampleRate, amplitude: beat == 0 ? 0.28 : 0.18, decay: 0.05)
        }

        // 2. Drums (kick on 1 & 3, snare on 2 & 4, driving 8th hi-hats)
        let totalSongBeats = spec.measures * 4
        for beat in 0..<totalSongBeats {
            let t = leadIn + Double(beat) * beatDuration
            let beatInBar = beat % 4

            if beatInBar == 0 || beatInBar == 2 {
                addKick(to: &buffer, startTime: t, sampleRate: sampleRate, amplitude: 0.42)
            }
            if beatInBar == 1 || beatInBar == 3 {
                addSnare(to: &buffer, startTime: t, sampleRate: sampleRate, amplitude: 0.28)
            }
            if spec.style == .hypernovaSolo && beatInBar == 2 {
                addKick(to: &buffer, startTime: t + beatDuration * 0.5, sampleRate: sampleRate, amplitude: 0.30)
            }

            addHiHat(to: &buffer, startTime: t, sampleRate: sampleRate, amplitude: 0.10, decay: 0.035)
            addHiHat(to: &buffer, startTime: t + beatDuration * 0.5, sampleRate: sampleRate, amplitude: 0.08, decay: 0.03)
        }

        // 3. Bassline (root pulse every 8th note)
        let bassRoots: [Int]
        switch spec.style {
        case .neonOverdrive: bassRoots = [40, 40, 43, 45]      // E2, E2, G2, A2
        case .midnightFretboard: bassRoots = [38, 41, 43, 45]  // D2, F2, G2, A2
        case .hypernovaSolo: bassRoots = [45, 43, 41, 43]      // A2, G2, F2, G2
        }

        for m in 0..<spec.measures {
            let rootMidi = bassRoots[m % bassRoots.count]
            let freq = midiToFreq(rootMidi)
            for eighth in 0..<8 {
                let t = leadIn + (Double(m * 4) + Double(eighth) * 0.5) * beatDuration
                addBassNote(
                    to: &buffer,
                    startTime: t,
                    duration: beatDuration * 0.42,
                    frequency: freq,
                    sampleRate: sampleRate,
                    amplitude: 0.22
                )
            }
        }

        // 4. Overdriven Synth-Guitar Lead & Power Chords
        for event in riffEvents {
            let t = leadIn + event.beat * beatDuration
            let dur = max(0.10, event.durationBeats * beatDuration)
            let freq = midiToFreq(event.midiNote)
            addGuitarNote(
                to: &buffer,
                startTime: t,
                duration: dur,
                frequency: freq,
                sampleRate: sampleRate,
                amplitude: event.isChord ? 0.22 : 0.26
            )
            if event.isChord {
                // Add fifth harmony for crunchy power chord!
                let fifthFreq = midiToFreq(event.midiNote + 7)
                addGuitarNote(
                    to: &buffer,
                    startTime: t,
                    duration: dur,
                    frequency: fifthFreq,
                    sampleRate: sampleRate,
                    amplitude: 0.16
                )
            }
        }

        // 5. Soft limiter / normalize
        var maxPeak: Float = 0.001
        for sample in buffer {
            let a = abs(sample)
            if a > maxPeak { maxPeak = a }
        }
        let normGain: Float = min(1.0, 0.92 / maxPeak)
        for i in 0..<buffer.count {
            buffer[i] = tanh(buffer[i] * normGain * 1.15) * 0.92
        }

        return buffer
    }

    private static func midiToFreq(_ midi: Int) -> Double {
        440.0 * pow(2.0, Double(midi - 69) / 12.0)
    }

    private static func addKick(to buffer: inout [Float], startTime: Double, sampleRate: Double, amplitude: Float) {
        let startIdx = Int(startTime * sampleRate)
        let length = Int(0.18 * sampleRate)
        guard startIdx >= 0, startIdx < buffer.count else { return }
        let endIdx = min(buffer.count, startIdx + length)
        var phase = 0.0
        for i in startIdx..<endIdx {
            let t = Double(i - startIdx) / sampleRate
            let freq = 48.0 + 120.0 * exp(-t * 32.0)
            phase += 2.0 * Double.pi * freq / sampleRate
            let env = Float(exp(-t * 18.0))
            buffer[i] += Float(sin(phase)) * env * amplitude
        }
    }

    private static func addSnare(to buffer: inout [Float], startTime: Double, sampleRate: Double, amplitude: Float) {
        let startIdx = Int(startTime * sampleRate)
        let length = Int(0.16 * sampleRate)
        guard startIdx >= 0, startIdx < buffer.count else { return }
        let endIdx = min(buffer.count, startIdx + length)
        var seed: UInt32 = UInt32(truncatingIfNeeded: startIdx &* 2654435761)
        for i in startIdx..<endIdx {
            let t = Double(i - startIdx) / sampleRate
            seed = seed &* 1664525 &+ 1013904223
            let noise = Float(Int32(bitPattern: seed)) / Float(Int32.max)
            let body = Float(sin(2.0 * Double.pi * 195.0 * t)) * Float(exp(-t * 28.0))
            let env = Float(exp(-t * 22.0))
            buffer[i] += (noise * 0.65 + body * 0.45) * env * amplitude
        }
    }

    private static func addHiHat(to buffer: inout [Float], startTime: Double, sampleRate: Double, amplitude: Float, decay: Double) {
        let startIdx = Int(startTime * sampleRate)
        let length = Int(decay * 3.0 * sampleRate)
        guard startIdx >= 0, startIdx < buffer.count else { return }
        let endIdx = min(buffer.count, startIdx + length)
        var seed: UInt32 = UInt32(truncatingIfNeeded: (startIdx + 91) &* 2246822519)
        var prevNoise: Float = 0
        for i in startIdx..<endIdx {
            let t = Double(i - startIdx) / sampleRate
            seed = seed &* 1664525 &+ 1013904223
            let noise = Float(Int32(bitPattern: seed)) / Float(Int32.max)
            // Simple 1-pole high-pass
            let hp = noise - prevNoise * 0.82
            prevNoise = noise
            let env = Float(exp(-t / decay))
            buffer[i] += hp * env * amplitude
        }
    }

    private static func addBassNote(
        to buffer: inout [Float],
        startTime: Double,
        duration: Double,
        frequency: Double,
        sampleRate: Double,
        amplitude: Float
    ) {
        let startIdx = Int(startTime * sampleRate)
        let length = Int(duration * sampleRate)
        guard startIdx >= 0, startIdx < buffer.count else { return }
        let endIdx = min(buffer.count, startIdx + length)
        for i in startIdx..<endIdx {
            let t = Double(i - startIdx) / sampleRate
            let frac = t / max(duration, 0.001)
            let attack = min(1.0, t / 0.008)
            let release = max(0.0, 1.0 - max(0.0, (frac - 0.72) / 0.28))
            let phase = (t * frequency).truncatingRemainder(dividingBy: 1.0)
            let saw = Float(2.0 * phase - 1.0)
            let sub = Float(sin(2.0 * Double.pi * frequency * t))
            let wave = saw * 0.45 + sub * 0.65
            buffer[i] += wave * Float(attack * release) * amplitude
        }
    }

    private static func addGuitarNote(
        to buffer: inout [Float],
        startTime: Double,
        duration: Double,
        frequency: Double,
        sampleRate: Double,
        amplitude: Float
    ) {
        let startIdx = Int(startTime * sampleRate)
        let length = Int(duration * sampleRate)
        guard startIdx >= 0, startIdx < buffer.count else { return }
        let endIdx = min(buffer.count, startIdx + length)
        for i in startIdx..<endIdx {
            let t = Double(i - startIdx) / sampleRate
            let frac = t / max(duration, 0.001)
            let attack = min(1.0, t / 0.006)
            let decay = exp(-t * 2.2)
            let release = max(0.0, 1.0 - max(0.0, (frac - 0.80) / 0.20))

            let p1 = (t * frequency).truncatingRemainder(dividingBy: 1.0)
            let p2 = (t * frequency * 1.004).truncatingRemainder(dividingBy: 1.0)
            let raw = Float((2.0 * p1 - 1.0) * 0.55 + (p2 < 0.5 ? 1.0 : -1.0) * 0.35 + sin(2.0 * Double.pi * frequency * 2.0 * t) * 0.25)
            // Warm overdrive saturation
            let driven = tanh(raw * 2.4)
            buffer[i] += driven * Float(attack * release * (0.45 + 0.55 * decay)) * amplitude
        }
    }

    // MARK: - Chart Generation for Built-In Demos

    private static func generateCharts(spec: DemoSpec, beatDuration: Double, leadIn: Double) -> [SongChart] {
        let events = buildRiffEvents(spec: spec)

        return Difficulty.allCases.map { difficulty in
            var notes: [Note] = []
            var lastTime: Double = -10.0
            var lastLane: Int = -1

            for event in events {
                let noteTime = leadIn + event.beat * beatDuration

                // Filter density per difficulty
                if noteTime - lastTime < difficulty.minNoteInterval {
                    continue
                }

                // Map lane into active lane range for Easy/Medium
                let mappedLane: Int
                switch difficulty {
                case .easy:
                    mappedLane = min(2, (event.lane * 3) / 5)
                case .medium:
                    mappedLane = min(3, (event.lane * 4) / 5)
                case .hard, .expert:
                    mappedLane = event.lane
                }

                let sustainDur: Double
                if event.durationBeats >= 0.75 {
                    sustainDur = max(0.0, (event.durationBeats - 0.12) * beatDuration)
                } else {
                    sustainDur = 0.0
                }

                let isHopo = (difficulty == .hard || difficulty == .expert)
                    && !event.isChord
                    && (noteTime - lastTime) <= beatDuration * 0.52
                    && mappedLane != lastLane

                notes.append(Note(
                    time: noteTime,
                    lane: mappedLane,
                    duration: sustainDur,
                    isStarPower: event.isStarPower,
                    isHopo: isHopo
                ))

                if difficulty.allowsChords, event.isChord, let second = event.chordSecondLane {
                    let mappedSecond = min(difficulty.activeLaneCount - 1, second)
                    if mappedSecond != mappedLane {
                        notes.append(Note(
                            time: noteTime,
                            lane: mappedSecond,
                            duration: sustainDur,
                            isStarPower: event.isStarPower,
                            isHopo: false
                        ))
                    }
                }

                lastTime = noteTime
                lastLane = mappedLane
            }

            return SongChart(difficulty: difficulty, notes: notes, isCustomEdited: false)
        }
    }

    // MARK: - WAV Writer & Peaks

    private static func computePeaks(from samples: [Float], bucketCount: Int) -> [Float] {
        guard !samples.isEmpty, bucketCount > 0 else { return [] }
        let step = max(1, samples.count / bucketCount)
        var peaks: [Float] = []
        peaks.reserveCapacity(bucketCount)
        var i = 0
        while i < samples.count && peaks.count < bucketCount {
            let end = min(samples.count, i + step)
            var peak: Float = 0
            for j in i..<end {
                let a = abs(samples[j])
                if a > peak { peak = a }
            }
            peaks.append(peak)
            i += step
        }
        return peaks
    }

    private static func synthesizeFallbackPeaks(bucketCount: Int, style: TrackStyle) -> [Float] {
        (0..<bucketCount).map { idx in
            let x = Double(idx) / Double(max(1, bucketCount))
            let wave = 0.45 + 0.35 * abs(sin(x * 38.0 + (style == .hypernovaSolo ? 1.4 : 0.3)))
            return Float(min(1.0, wave))
        }
    }

    private static func writeMonoWav(samples: [Float], sampleRate: Int, to url: URL) throws {
        let numChannels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let byteRate = UInt32(sampleRate) * UInt32(numChannels) * UInt32(bitsPerSample / 8)
        let blockAlign = numChannels * (bitsPerSample / 8)
        let dataSize = UInt32(samples.count * 2)
        let chunkSize = 36 + dataSize

        var data = Data()
        data.reserveCapacity(Int(44 + dataSize))

        func appendUInt32(_ value: UInt32) {
            var v = value.littleEndian
            withUnsafeBytes(of: &v) { data.append(contentsOf: $0) }
        }
        func appendUInt16(_ value: UInt16) {
            var v = value.littleEndian
            withUnsafeBytes(of: &v) { data.append(contentsOf: $0) }
        }

        data.append("RIFF".data(using: .ascii)!)
        appendUInt32(chunkSize)
        data.append("WAVE".data(using: .ascii)!)
        data.append("fmt ".data(using: .ascii)!)
        appendUInt32(16) // PCM fmt chunk size
        appendUInt16(1)  // PCM audio format
        appendUInt16(numChannels)
        appendUInt32(UInt32(sampleRate))
        appendUInt32(byteRate)
        appendUInt16(blockAlign)
        appendUInt16(bitsPerSample)
        data.append("data".data(using: .ascii)!)
        appendUInt32(dataSize)

        var pcm = [Int16](repeating: 0, count: samples.count)
        for i in 0..<samples.count {
            let clamped = max(-1.0, min(1.0, samples[i]))
            pcm[i] = Int16(clamped * Float(Int16.max))
        }
        pcm.withUnsafeBytes { raw in
            data.append(contentsOf: raw)
        }

        try data.write(to: url, options: .atomic)
    }
}
