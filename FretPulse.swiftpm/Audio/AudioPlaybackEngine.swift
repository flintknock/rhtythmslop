import Foundation
import AVFoundation
import QuartzCore

/// Sample-accurate audio playback engine using AVAudioEngine with pitch-preserving speed control
/// (for Practice Mode & Chart Editor) and low-latency synthesized sound effects.
@MainActor
final class AudioPlaybackEngine: ObservableObject {
    @Published private(set) var isPlaying: Bool = false
    @Published private(set) var duration: Double = 0.0

    private let engine = AVAudioEngine()
    private let songPlayer = AVAudioPlayerNode()
    private let timePitch = AVAudioUnitTimePitch()
    private let sfxPlayer = AVAudioPlayerNode()

    private var audioFile: AVAudioFile?
    private var loadedURL: URL?

    // Timing state
    private var playbackRate: Double = 1.0
    private var isInLeadIn: Bool = false
    private var leadInAnchorWall: Double = 0.0
    private var leadInStartSongTime: Double = 0.0

    private var segmentStartSongTime: Double = 0.0
    private var segmentAnchorWall: Double = 0.0
    private var pausedSongTime: Double = 0.0
    private var scheduledAudioStarted: Bool = false

    // Synthesized SFX buffers
    private var hitBuffer: AVAudioPCMBuffer?
    private var missBuffer: AVAudioPCMBuffer?
    private var overdriveBuffer: AVAudioPCMBuffer?
    private var metroAccentBuffer: AVAudioPCMBuffer?
    private var metroTickBuffer: AVAudioPCMBuffer?
    private var sfxFormat: AVAudioFormat?

    private var isEngineConfigured = false

    init() {
        configureEngineIfNeeded()
        prepareSFXBuffers()
    }

    private func configureEngineIfNeeded() {
        guard !isEngineConfigured else { return }

        engine.attach(songPlayer)
        engine.attach(timePitch)
        engine.attach(sfxPlayer)

        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)
        sfxFormat = format

        engine.connect(songPlayer, to: timePitch, format: nil)
        engine.connect(timePitch, to: engine.mainMixerNode, format: nil)
        engine.connect(sfxPlayer, to: engine.mainMixerNode, format: format)

        isEngineConfigured = true
    }

    private func activateAudioSession() {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setPreferredIOBufferDuration(0.005)
            try session.setActive(true)
        } catch {
            // Continue gracefully if session is already active
        }
        #endif
    }

    private func ensureEngineRunning() {
        activateAudioSession()
        if !engine.isRunning {
            try? engine.start()
        }
    }

    // MARK: - Loading & Playback

    func load(url: URL) throws {
        stop()
        let file = try AVAudioFile(forReading: url)
        audioFile = file
        loadedURL = url
        let sr = file.processingFormat.sampleRate
        duration = sr > 0 ? Double(file.length) / sr : 0.0

        // Reconnect songPlayer with matching channel format
        if engine.isRunning {
            engine.stop()
        }
        engine.disconnectNodeOutput(songPlayer)
        engine.disconnectNodeOutput(timePitch)
        engine.connect(songPlayer, to: timePitch, format: file.processingFormat)
        engine.connect(timePitch, to: engine.mainMixerNode, format: file.processingFormat)
    }

    func play(
        from startSeconds: Double,
        rate: Double = 1.0,
        musicVolume: Float = 0.95,
        sfxVolume: Float = 0.60
    ) {
        guard audioFile != nil else { return }

        ensureEngineRunning()
        songPlayer.stop()

        playbackRate = max(0.4, min(2.0, rate))
        timePitch.rate = Float(playbackRate)
        songPlayer.volume = musicVolume
        sfxPlayer.volume = sfxVolume

        if startSeconds < 0 {
            isInLeadIn = true
            scheduledAudioStarted = false
            leadInStartSongTime = startSeconds
            leadInAnchorWall = CACurrentMediaTime()
            pausedSongTime = startSeconds
            isPlaying = true
        } else {
            isInLeadIn = false
            scheduleAndStartAudio(from: startSeconds)
            isPlaying = true
        }
    }

    private func scheduleAndStartAudio(from seconds: Double) {
        guard let file = audioFile else { return }
        let sr = file.processingFormat.sampleRate
        let clampedSeconds = max(0.0, min(duration, seconds))
        let startFrame = AVAudioFramePosition(clampedSeconds * sr)
        let totalFrames = file.length

        songPlayer.stop()

        if startFrame < totalFrames {
            let remainingFrames = AVAudioFrameCount(totalFrames - startFrame)
            songPlayer.scheduleSegment(
                file,
                startingFrame: startFrame,
                frameCount: remainingFrames,
                at: nil,
                completionHandler: nil
            )
            songPlayer.play()
            scheduledAudioStarted = true
        } else {
            scheduledAudioStarted = false
        }

        segmentStartSongTime = clampedSeconds
        segmentAnchorWall = CACurrentMediaTime()
    }

    func pause() {
        guard isPlaying else { return }
        pausedSongTime = currentTime()
        songPlayer.stop()
        isPlaying = false
        isInLeadIn = false
        scheduledAudioStarted = false
    }

    func resume(rate: Double? = nil, musicVolume: Float? = nil, sfxVolume: Float? = nil) {
        let r = rate ?? playbackRate
        let mv = musicVolume ?? songPlayer.volume
        let sv = sfxVolume ?? sfxPlayer.volume
        play(from: pausedSongTime, rate: r, musicVolume: mv, sfxVolume: sv)
    }

    func stop() {
        songPlayer.stop()
        isPlaying = false
        isInLeadIn = false
        scheduledAudioStarted = false
        pausedSongTime = 0.0
        segmentStartSongTime = 0.0
    }

    func seek(to seconds: Double) {
        let wasPlaying = isPlaying
        let clamped = max(-2.0, min(duration, seconds))
        pausedSongTime = clamped
        if wasPlaying {
            play(
                from: clamped,
                rate: playbackRate,
                musicVolume: songPlayer.volume,
                sfxVolume: sfxPlayer.volume
            )
        }
    }

    func setVolumes(music: Float, sfx: Float) {
        songPlayer.volume = music
        sfxPlayer.volume = sfx
    }

    /// Returns the live song time in seconds. Call every frame during gameplay/editing.
    func currentTime() -> Double {
        guard isPlaying else { return pausedSongTime }

        let now = CACurrentMediaTime()

        if isInLeadIn {
            let elapsed = (now - leadInAnchorWall) * playbackRate
            let t = leadInStartSongTime + elapsed
            if t >= 0.0 {
                isInLeadIn = false
                scheduleAndStartAudio(from: t)
            }
            return t
        }

        if scheduledAudioStarted,
           let nodeTime = songPlayer.lastRenderTime,
           let playerTime = songPlayer.playerTime(forNodeTime: nodeTime),
           playerTime.sampleRate > 0 {
            let audioElapsed = Double(playerTime.sampleTime) / playerTime.sampleRate
            if audioElapsed >= 0 {
                return segmentStartSongTime + audioElapsed
            }
        }

        // Smooth wall-clock fallback before first render callback arrives
        return segmentStartSongTime + (now - segmentAnchorWall) * playbackRate
    }

    // MARK: - Low-Latency SFX

    func playHitSound() {
        guard let buf = hitBuffer else { return }
        playSFXBuffer(buf)
    }

    func playMissSound() {
        guard let buf = missBuffer else { return }
        playSFXBuffer(buf)
    }

    func playOverdriveSound() {
        guard let buf = overdriveBuffer else { return }
        playSFXBuffer(buf)
    }

    func playMetronomeClick(accent: Bool, volume: Float = 0.75) {
        sfxPlayer.volume = volume
        guard let buf = accent ? metroAccentBuffer : metroTickBuffer else { return }
        playSFXBuffer(buf)
    }

    private func playSFXBuffer(_ buffer: AVAudioPCMBuffer) {
        ensureEngineRunning()
        if !sfxPlayer.isPlaying {
            sfxPlayer.play()
        }
        sfxPlayer.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
    }

    private func prepareSFXBuffers() {
        guard let format = sfxFormat else { return }
        let sr = format.sampleRate

        // 1. Crisp hit percussive tick
        hitBuffer = makeBuffer(format: format, duration: 0.045) { i in
            let t = Double(i) / sr
            let env = Float(exp(-t * 95.0))
            let tone = Float(sin(2.0 * Double.pi * 1350.0 * t)) * 0.55
            let click = Float(sin(2.0 * Double.pi * 2900.0 * t)) * 0.35
            return (tone + click) * env * 0.45
        }

        // 2. Classic muted guitar miss buzz
        missBuffer = makeBuffer(format: format, duration: 0.13) { i in
            let t = Double(i) / sr
            let env = Float(exp(-t * 26.0))
            let buzz1 = Float(sin(2.0 * Double.pi * 118.0 * t))
            let buzz2 = Float(sin(2.0 * Double.pi * 167.0 * t))
            let grit = tanh((buzz1 + buzz2) * 1.8)
            return grit * env * 0.42
        }

        // 3. Overdrive rising shimmer
        overdriveBuffer = makeBuffer(format: format, duration: 0.36) { i in
            let t = Double(i) / sr
            let env = Float(sin(min(1.0, t / 0.36) * Double.pi))
            let freq = 420.0 + 980.0 * (t / 0.36)
            let s1 = Float(sin(2.0 * Double.pi * freq * t))
            let s2 = Float(sin(2.0 * Double.pi * freq * 1.5 * t))
            return (s1 * 0.55 + s2 * 0.35) * env * 0.55
        }

        // 4. Metronome accent & tick
        metroAccentBuffer = makeBuffer(format: format, duration: 0.05) { i in
            let t = Double(i) / sr
            let env = Float(exp(-t * 85.0))
            return Float(sin(2.0 * Double.pi * 1500.0 * t)) * env * 0.65
        }

        metroTickBuffer = makeBuffer(format: format, duration: 0.045) { i in
            let t = Double(i) / sr
            let env = Float(exp(-t * 95.0))
            return Float(sin(2.0 * Double.pi * 980.0 * t)) * env * 0.48
        }
    }

    private func makeBuffer(format: AVAudioFormat, duration: Double, sample: (Int) -> Float) -> AVAudioPCMBuffer? {
        let count = Int(format.sampleRate * duration)
        guard count > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
              let data = buffer.floatChannelData?[0] else {
            return nil
        }
        buffer.frameLength = AVAudioFrameCount(count)
        for i in 0..<count {
            data[i] = sample(i)
        }
        return buffer
    }
}
