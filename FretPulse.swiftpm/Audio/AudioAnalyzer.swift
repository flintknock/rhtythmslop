import Foundation
import AVFoundation
import Accelerate

struct AudioAnalysisResult {
    let duration: Double
    let bpm: Double
    let beatOffset: Double
    let waveformPeaks: [Float]
    let charts: [SongChart]
}

enum AudioAnalyzerError: LocalizedError {
    case unreadableAudio
    case emptyAudio
    case fftSetupFailed

    var errorDescription: String? {
        switch self {
        case .unreadableAudio:
            return "Could not decode this audio file. Try MP3, M4A, WAV, AIFF, or FLAC."
        case .emptyAudio:
            return "The selected audio file appears to be empty."
        case .fftSetupFailed:
            return "Audio analyzer failed to initialize FFT."
        }
    }
}

/// Analyzes any iOS-readable audio file (MP3, M4A, WAV, FLAC, AIFF) using Accelerate vDSP FFT
/// to extract waveform peaks, BPM, beat grid, and multi-difficulty Rock Band / Guitar Hero charts.
final class AudioAnalyzer {
    private struct SpectralFrame {
        let time: Double
        let totalFlux: Float
        let bandFlux: [Float]     // 5 frequency bands
        let bandEnergy: [Float]   // 5 frequency bands
        let rms: Float
        let centroid: Float       // Normalized 0..1 spectral centroid
    }

    /// Analyze an audio URL and return BPM, waveform peaks, and all 4 difficulty charts.
    static func analyzeAudio(
        at url: URL,
        sensitivity: Double = 1.0,
        progressHandler: ((Double, String) -> Void)? = nil
    ) throws -> AudioAnalysisResult {
        progressHandler?(0.05, "Decoding audio...")

        let (monoSamples, sampleRate) = try loadMonoSamples(from: url)
        let duration = Double(monoSamples.count) / sampleRate
        guard duration > 0.5 else {
            throw AudioAnalyzerError.emptyAudio
        }

        progressHandler?(0.25, "Building waveform...")
        let waveformPeaks = extractWaveformPeaks(samples: monoSamples, bucketCount: 480)

        progressHandler?(0.40, "Running FFT spectral analysis...")
        let frames = try computeSpectralFrames(samples: monoSamples, sampleRate: sampleRate)

        progressHandler?(0.68, "Detecting BPM & beat grid...")
        let hopDuration = 512.0 / sampleRate
        let (bpm, beatOffset) = estimateTempoAndOffset(frames: frames, hopDuration: hopDuration)

        progressHandler?(0.82, "Generating 5-lane charts...")
        let charts = Difficulty.allCases.map { difficulty in
            generateChart(
                for: difficulty,
                frames: frames,
                bpm: bpm,
                beatOffset: beatOffset,
                duration: duration,
                sensitivity: sensitivity
            )
        }

        progressHandler?(1.0, "Done!")

        return AudioAnalysisResult(
            duration: duration,
            bpm: bpm,
            beatOffset: beatOffset,
            waveformPeaks: waveformPeaks,
            charts: charts
        )
    }

    /// Regenerate a single difficulty chart with a custom sensitivity (used in the Chart Editor).
    static func regenerateChart(
        at url: URL,
        difficulty: Difficulty,
        bpmOverride: Double? = nil,
        beatOffsetOverride: Double? = nil,
        sensitivity: Double = 1.0
    ) throws -> SongChart {
        let (monoSamples, sampleRate) = try loadMonoSamples(from: url)
        let duration = Double(monoSamples.count) / sampleRate
        guard duration > 0.5 else { throw AudioAnalyzerError.emptyAudio }

        let frames = try computeSpectralFrames(samples: monoSamples, sampleRate: sampleRate)
        let hopDuration = 512.0 / sampleRate
        let detected = estimateTempoAndOffset(frames: frames, hopDuration: hopDuration)
        let finalBpm = bpmOverride ?? detected.0
        let finalOffset = beatOffsetOverride ?? detected.1

        return generateChart(
            for: difficulty,
            frames: frames,
            bpm: finalBpm,
            beatOffset: finalOffset,
            duration: duration,
            sensitivity: sensitivity
        )
    }

    // MARK: - Audio Decoding

    private static func loadMonoSamples(from url: URL) throws -> ([Float], Double) {
        let audioFile: AVAudioFile
        do {
            audioFile = try AVAudioFile(forReading: url)
        } catch {
            throw AudioAnalyzerError.unreadableAudio
        }

        let processingFormat = audioFile.processingFormat
        let sampleRate = processingFormat.sampleRate
        let channelCount = Int(processingFormat.channelCount)
        let totalFrames = AVAudioFrameCount(audioFile.length)
        guard totalFrames > 0, sampleRate > 0, channelCount > 0 else {
            throw AudioAnalyzerError.emptyAudio
        }

        // Cap analysis length at 12 minutes to protect memory on huge files
        let maxFrames = AVAudioFrameCount(min(Double(totalFrames), sampleRate * 720.0))
        let chunkSize: AVAudioFrameCount = 65536
        guard let buffer = AVAudioPCMBuffer(pcmFormat: processingFormat, frameCapacity: chunkSize) else {
            throw AudioAnalyzerError.unreadableAudio
        }

        var mono: [Float] = []
        mono.reserveCapacity(Int(maxFrames))

        var framesRead: AVAudioFrameCount = 0
        while framesRead < maxFrames {
            let remaining = maxFrames - framesRead
            let toRead = min(chunkSize, remaining)
            buffer.frameLength = 0
            do {
                try audioFile.read(into: buffer, frameCount: toRead)
            } catch {
                break
            }

            let actual = Int(buffer.frameLength)
            if actual == 0 { break }

            if let floatData = buffer.floatChannelData {
                if channelCount == 1 {
                    let ptr = floatData[0]
                    for i in 0..<actual {
                        mono.append(ptr[i])
                    }
                } else {
                    let left = floatData[0]
                    let right = floatData[1]
                    for i in 0..<actual {
                        mono.append((left[i] + right[i]) * 0.5)
                    }
                }
            } else {
                throw AudioAnalyzerError.unreadableAudio
            }

            framesRead += AVAudioFrameCount(actual)
        }

        guard !mono.isEmpty else {
            throw AudioAnalyzerError.emptyAudio
        }

        return (mono, sampleRate)
    }

    private static func extractWaveformPeaks(samples: [Float], bucketCount: Int) -> [Float] {
        guard !samples.isEmpty, bucketCount > 0 else { return [] }
        let step = max(1, samples.count / bucketCount)
        var peaks: [Float] = []
        peaks.reserveCapacity(bucketCount)

        var idx = 0
        var globalMax: Float = 0.001
        while idx < samples.count && peaks.count < bucketCount {
            let end = min(samples.count, idx + step)
            var peak: Float = 0
            for i in idx..<end {
                let a = abs(samples[i])
                if a > peak { peak = a }
            }
            if peak > globalMax { globalMax = peak }
            peaks.append(peak)
            idx += step
        }

        if globalMax > 0.001 {
            let inv = 1.0 / globalMax
            for i in 0..<peaks.count {
                peaks[i] = min(1.0, peaks[i] * inv)
            }
        }
        return peaks
    }

    // MARK: - STFT & Spectral Flux

    private static func computeSpectralFrames(samples: [Float], sampleRate: Double) throws -> [SpectralFrame] {
        let fftSize = 2048
        let halfN = fftSize / 2
        let hopSize = 512
        let log2n = vDSP_Length(11) // 2^11 = 2048

        guard let fftSetup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)) else {
            throw AudioAnalyzerError.fftSetupFailed
        }
        defer { vDSP_destroy_fftsetup(fftSetup) }

        var window = [Float](repeating: 0, count: fftSize)
        vDSP_hann_window(&window, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))

        // 5 musically motivated frequency bands in Hz
        let bandRangesHz: [(Double, Double)] = [
            (40.0, 180.0),      // Lane 0: Kick / Sub / Bass
            (180.0, 500.0),     // Lane 1: Low guitar / Snare body
            (500.0, 1400.0),    // Lane 2: Mid guitar / Vocals
            (1400.0, 3500.0),   // Lane 3: Lead guitar / Synth
            (3500.0, 10000.0)   // Lane 4: High riffs / Hi-hats / Cymbals
        ]
        let binHz = sampleRate / Double(fftSize)
        let bandBins: [(Int, Int)] = bandRangesHz.map { low, high in
            let lo = max(1, min(halfN - 1, Int(low / binHz)))
            let hi = max(lo + 1, min(halfN, Int(high / binHz)))
            return (lo, hi)
        }

        var windowed = [Float](repeating: 0, count: fftSize)
        var realp = [Float](repeating: 0, count: halfN)
        var imagp = [Float](repeating: 0, count: halfN)
        var magnitudes = [Float](repeating: 0, count: halfN)
        var prevLogMag = [Float](repeating: 0, count: halfN)

        let frameCount = max(0, (samples.count - fftSize) / hopSize)
        var frames: [SpectralFrame] = []
        frames.reserveCapacity(frameCount)

        for frameIdx in 0..<frameCount {
            let offset = frameIdx * hopSize
            let time = Double(offset) / sampleRate

            // Window & RMS
            var sumSq: Float = 0
            for i in 0..<fftSize {
                let s = samples[offset + i]
                sumSq += s * s
                windowed[i] = s * window[i]
            }
            let rms = sqrt(sumSq / Float(fftSize))

            // Pack even/odd samples into split complex format for vDSP_fft_zrip
            for k in 0..<halfN {
                realp[k] = windowed[2 * k]
                imagp[k] = windowed[2 * k + 1]
            }

            realp.withUnsafeMutableBufferPointer { rBuf in
                imagp.withUnsafeMutableBufferPointer { iBuf in
                    var split = DSPSplitComplex(realp: rBuf.baseAddress!, imagp: iBuf.baseAddress!)
                    vDSP_fft_zrip(fftSetup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                    vDSP_zvmags(&split, 1, &magnitudes, 1, vDSP_Length(halfN))
                }
            }

            // Log-compressed magnitudes + per-band flux & spectral centroid
            var bandFlux = [Float](repeating: 0, count: 5)
            var bandEnergy = [Float](repeating: 0, count: 5)
            var totalFlux: Float = 0
            var weightedFreqSum: Float = 0
            var magSum: Float = 0

            for k in 1..<halfN {
                let mag = sqrtf(max(0, magnitudes[k]))
                let logMag = log1pf(mag * 8.0)
                let diff = max(0, logMag - prevLogMag[k])
                prevLogMag[k] = logMag

                totalFlux += diff
                if k >= bandBins[0].0 && k < bandBins[4].1 {
                    weightedFreqSum += Float(k) * mag
                    magSum += mag
                }
            }

            for b in 0..<5 {
                let (lo, hi) = bandBins[b]
                var bFlux: Float = 0
                var bEnergy: Float = 0
                let count = Float(max(1, hi - lo))
                for k in lo..<hi {
                    let mag = sqrtf(max(0, magnitudes[k]))
                    let logMag = log1pf(mag * 8.0)
                    bEnergy += logMag
                    // Use current mag energy weight + overall differential approximation
                    bFlux += mag
                }
                bandEnergy[b] = bEnergy / count
                bandFlux[b] = bFlux / count
            }

            let rawCentroid = magSum > 0.0001 ? (weightedFreqSum / magSum) : Float(bandBins[2].0)
            let minBin = Float(bandBins[0].0)
            let maxBin = Float(bandBins[4].1)
            let normCentroid = min(1.0, max(0.0, log1pf(max(0, rawCentroid - minBin)) / log1pf(max(1, maxBin - minBin))))

            frames.append(SpectralFrame(
                time: time,
                totalFlux: totalFlux,
                bandFlux: bandFlux,
                bandEnergy: bandEnergy,
                rms: rms,
                centroid: normCentroid
            ))
        }

        // Compute true per-band positive flux delta across consecutive frames
        if frames.count > 1 {
            var refined: [SpectralFrame] = [frames[0]]
            refined.reserveCapacity(frames.count)
            for i in 1..<frames.count {
                let cur = frames[i]
                let prev = frames[i - 1]
                var bFlux = [Float](repeating: 0, count: 5)
                for b in 0..<5 {
                    bFlux[b] = max(0, cur.bandEnergy[b] - prev.bandEnergy[b])
                }
                refined.append(SpectralFrame(
                    time: cur.time,
                    totalFlux: cur.totalFlux,
                    bandFlux: bFlux,
                    bandEnergy: cur.bandEnergy,
                    rms: cur.rms,
                    centroid: cur.centroid
                ))
            }
            return refined
        }

        return frames
    }

    // MARK: - BPM & Beat Offset Estimation

    private static func estimateTempoAndOffset(frames: [SpectralFrame], hopDuration: Double) -> (Double, Double) {
        guard frames.count > 64 else { return (120.0, 0.0) }

        // Normalize onset strength curve (use up to first ~90 seconds for fast, reliable BPM detection)
        let maxFrames = min(frames.count, Int(90.0 / hopDuration))
        var onset = [Float](repeating: 0, count: maxFrames)
        var mean: Float = 0
        for i in 0..<maxFrames {
            onset[i] = frames[i].totalFlux
            mean += onset[i]
        }
        mean /= Float(maxFrames)
        for i in 0..<maxFrames {
            onset[i] = max(0, onset[i] - mean * 0.6)
        }

        // Autocorrelation over BPM range 75..185
        let minLag = max(4, Int((60.0 / 185.0) / hopDuration))
        let maxLag = min(maxFrames / 2, Int((60.0 / 75.0) / hopDuration))
        guard minLag < maxLag else { return (120.0, 0.0) }

        var bestLag = Int((60.0 / 120.0) / hopDuration)
        var bestScore: Double = -1.0

        for lag in minLag...maxLag {
            var sum: Double = 0
            let limit = maxFrames - lag
            var i = 0
            while i < limit {
                sum += Double(onset[i] * onset[i + lag])
                i += 1
            }
            let bpm = 60.0 / (Double(lag) * hopDuration)
            // Gentle perceptual prior centered at ~124 BPM to avoid half/double-time errors
            let logDist = log2(bpm / 124.0)
            let prior = exp(-0.5 * pow(logDist / 0.55, 2.0))
            let score = (sum / Double(max(1, limit))) * (0.65 + 0.35 * prior)

            if score > bestScore {
                bestScore = score
                bestLag = lag
            }
        }

        var estimatedBPM = 60.0 / (Double(bestLag) * hopDuration)
        // Round gently to nearest 0.5 BPM for clean grid editing
        estimatedBPM = (estimatedBPM * 2.0).rounded() / 2.0
        estimatedBPM = min(195.0, max(72.0, estimatedBPM))

        // Estimate beat phase offset by scoring candidate phase bins across one beat
        let beatDuration = 60.0 / estimatedBPM
        let phaseSteps = 40
        var bestOffset = 0.0
        var bestPhaseScore: Double = -1.0

        for step in 0..<phaseSteps {
            let candidateOffset = (Double(step) / Double(phaseSteps)) * beatDuration
            var phaseScore: Double = 0
            var beatTime = candidateOffset
            let maxCheckTime = min(45.0, Double(maxFrames) * hopDuration)
            while beatTime < maxCheckTime {
                let idx = Int(beatTime / hopDuration)
                if idx >= 1 && idx < maxFrames - 1 {
                    phaseScore += Double(onset[idx] + 0.5 * (onset[idx - 1] + onset[idx + 1]))
                }
                beatTime += beatDuration
            }
            if phaseScore > bestPhaseScore {
                bestPhaseScore = phaseScore
                bestOffset = candidateOffset
            }
        }

        return (estimatedBPM, bestOffset)
    }

    // MARK: - Chart Generation

    private static func generateChart(
        for difficulty: Difficulty,
        frames: [SpectralFrame],
        bpm: Double,
        beatOffset: Double,
        duration: Double,
        sensitivity: Double
    ) -> SongChart {
        guard frames.count > 16 else {
            return SongChart(difficulty: difficulty, notes: [])
        }

        let clampedSensitivity = min(1.8, max(0.35, sensitivity))
        let hopDuration = frames.count > 1 ? max(0.005, frames[1].time - frames[0].time) : (512.0 / 44100.0)
        let windowHalf = max(4, Int(0.22 / hopDuration))
        let beatDuration = 60.0 / max(60.0, bpm)
        let subStep = beatDuration / difficulty.gridSubdivision

        // 1. Adaptive local mean + std threshold for onset peak picking
        let n = frames.count
        var prefixSum = [Float](repeating: 0, count: n + 1)
        var prefixSq = [Float](repeating: 0, count: n + 1)
        var globalMaxRMS: Float = 0.001

        for i in 0..<n {
            let f = frames[i].totalFlux
            prefixSum[i + 1] = prefixSum[i] + f
            prefixSq[i + 1] = prefixSq[i] + f * f
            if frames[i].rms > globalMaxRMS { globalMaxRMS = frames[i].rms }
        }

        let effectiveMult = difficulty.thresholdMultiplier / Float(clampedSensitivity)
        let silenceGate = globalMaxRMS * 0.065

        struct CandidateOnset {
            let frameIdx: Int
            let time: Double
            let strength: Float
            let ratioAboveThreshold: Float
            let dominantBand: Int
            let secondBand: Int?
            let centroid: Float
        }

        var candidates: [CandidateOnset] = []
        let minGap = difficulty.minNoteInterval / Double(max(0.75, min(1.35, clampedSensitivity)))
        var lastOnsetTime: Double = -10.0

        for i in 2..<(n - 2) {
            let frame = frames[i]
            // Leave tiny margins at start/end so players have time to react
            if frame.time < 0.45 || frame.time > duration - 0.35 { continue }
            if frame.rms < silenceGate { continue }

            // Local peak check
            let f = frame.totalFlux
            guard f > frames[i - 1].totalFlux && f >= frames[i + 1].totalFlux else { continue }
            guard f > frames[i - 2].totalFlux * 0.92 else { continue }

            let lo = max(0, i - windowHalf)
            let hi = min(n, i + windowHalf + 1)
            let count = Float(max(1, hi - lo))
            let mean = (prefixSum[hi] - prefixSum[lo]) / count
            let variance = max(0, (prefixSq[hi] - prefixSq[lo]) / count - mean * mean)
            let stdDev = sqrt(variance)
            let threshold = mean + stdDev * effectiveMult + 0.02

            guard f > threshold else { continue }

            // Soft grid quantization: snap if within 34ms of a beat subdivision
            var noteTime = frame.time
            let beatsFromOffset = (noteTime - beatOffset) / subStep
            let snappedTime = beatOffset + beatsFromOffset.rounded() * subStep
            if abs(snappedTime - noteTime) <= 0.034 && snappedTime >= 0.35 && snappedTime < duration - 0.25 {
                noteTime = snappedTime
            }

            if noteTime - lastOnsetTime < minGap {
                // If this peak is substantially stronger than the previous one and very close, ignore
                continue
            }

            // Pick top 2 active frequency bands
            let sortedBands = (0..<5).sorted { a, b in
                let scoreA = frame.bandFlux[a] * 1.4 + frame.bandEnergy[a] * 0.35
                let scoreB = frame.bandFlux[b] * 1.4 + frame.bandEnergy[b] * 0.35
                return scoreA > scoreB
            }
            let primaryBand = sortedBands[0]
            let secondaryBand: Int?
            if sortedBands.count > 1 && frame.bandFlux[sortedBands[1]] > frame.bandFlux[primaryBand] * 0.62 {
                secondaryBand = sortedBands[1]
            } else {
                secondaryBand = nil
            }

            candidates.append(CandidateOnset(
                frameIdx: i,
                time: noteTime,
                strength: f,
                ratioAboveThreshold: f / max(0.01, threshold),
                dominantBand: primaryBand,
                secondBand: secondaryBand,
                centroid: frame.centroid
            ))
            lastOnsetTime = noteTime
        }

        // 2. Convert candidates into playable 5-lane notes with contour smoothing, chords & sustains
        let activeLanes = difficulty.activeLaneCount
        var notes: [Note] = []
        notes.reserveCapacity(candidates.count)

        var prevLane = activeLanes / 2
        var prevCentroid: Float = 0.5
        var prevTime: Double = -10.0
        var sameLaneStreak = 0

        for idx in 0..<candidates.count {
            let c = candidates[idx]
            let dt = c.time - prevTime

            // Blend frequency-band lane with spectral centroid movement for natural melodic feel
            let bandMapped = min(activeLanes - 1, (c.dominantBand * activeLanes) / 5)
            let centroidMapped = min(activeLanes - 1, max(0, Int((c.centroid * Float(activeLanes)).rounded(.down))))
            var chosenLane = (bandMapped + centroidMapped) / 2

            // Melodic contour steering
            let centroidDelta = c.centroid - prevCentroid
            if abs(centroidDelta) > 0.07 {
                if centroidDelta > 0 && chosenLane <= prevLane {
                    chosenLane = min(activeLanes - 1, prevLane + 1)
                } else if centroidDelta < 0 && chosenLane >= prevLane {
                    chosenLane = max(0, prevLane - 1)
                }
            }

            // Avoid awkward full-fretboard jumps on rapid notes
            if dt < 0.22 && abs(chosenLane - prevLane) > 2 {
                chosenLane = prevLane + (chosenLane > prevLane ? 2 : -2)
            }

            // Avoid monotonous 4+ repeats in the same lane unless rhythm is steady
            if chosenLane == prevLane {
                sameLaneStreak += 1
                if sameLaneStreak >= 3 {
                    let shift = (idx % 2 == 0) ? 1 : -1
                    chosenLane = min(activeLanes - 1, max(0, prevLane + shift))
                    if chosenLane == prevLane {
                        chosenLane = (prevLane + 1) % activeLanes
                    }
                    sameLaneStreak = 0
                }
            } else {
                sameLaneStreak = 0
            }

            // Sustain detection: check if audio stays loud before next note
            let nextTime = (idx + 1 < candidates.count) ? candidates[idx + 1].time : duration
            let availableGap = nextTime - c.time
            var sustainDuration = 0.0

            if availableGap >= 0.42 {
                let onsetRMS = frames[c.frameIdx].rms
                let maxCheckFrames = min(n - 1, c.frameIdx + Int((availableGap - 0.14) / hopDuration))
                var sustainedFrames = 0
                var fIdx = c.frameIdx + 1
                while fIdx <= maxCheckFrames {
                    if frames[fIdx].rms >= onsetRMS * 0.50 {
                        sustainedFrames += 1
                    } else {
                        break
                    }
                    fIdx += 1
                }
                let rawSustain = Double(sustainedFrames) * hopDuration
                if rawSustain >= 0.26 {
                    sustainDuration = min(availableGap - 0.14, min(2.4, rawSustain))
                }
            }

            // Power chord detection on strong accents
            var chordLanes: [Int] = [chosenLane]
            let chordThreshold: Float = (difficulty == .expert) ? 1.55 : (difficulty == .hard ? 1.75 : 2.05)
            if difficulty.allowsChords && c.ratioAboveThreshold >= chordThreshold && dt >= 0.22 {
                let candidateSecond: Int
                if let sec = c.secondBand {
                    candidateSecond = min(activeLanes - 1, (sec * activeLanes) / 5)
                } else {
                    candidateSecond = (chosenLane + 2 < activeLanes) ? chosenLane + 2 : max(0, chosenLane - 2)
                }
                if candidateSecond != chosenLane {
                    chordLanes.append(candidateSecond)
                }
            }

            let isHopo = (difficulty == .hard || difficulty == .expert)
                && chordLanes.count == 1
                && dt > 0.05 && dt <= 0.22
                && chosenLane != prevLane

            for lane in chordLanes.sorted() {
                notes.append(Note(
                    time: c.time,
                    lane: lane,
                    duration: sustainDuration,
                    isStarPower: false,
                    isHopo: isHopo
                ))
            }

            prevLane = chosenLane
            prevCentroid = c.centroid
            prevTime = c.time
        }

        // 3. Assign Overdrive / Star Power phrases (~2-measure glowing runs spaced evenly)
        if notes.count >= 16 {
            let phraseLengthSeconds = max(3.0, beatDuration * 8.0)
            let phraseSpacing = max(14.0, duration / 4.2)
            var cursor = max(6.0, beatOffset + beatDuration * 16.0)
            while cursor < duration - 6.0 {
                let phraseEnd = cursor + phraseLengthSeconds
                for i in 0..<notes.count {
                    if notes[i].time >= cursor && notes[i].time <= phraseEnd {
                        notes[i].isStarPower = true
                    }
                }
                cursor += phraseSpacing
            }
        }

        return SongChart(difficulty: difficulty, notes: notes, isCustomEdited: false)
    }
}
