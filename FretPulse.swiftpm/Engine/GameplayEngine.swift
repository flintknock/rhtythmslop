import Foundation
import SwiftUI
import QuartzCore

enum RuntimeNoteState: Equatable {
    case upcoming
    case holding
    case hit
    case missed
}

/// Real-time 120Hz-ready rhythm gameplay state machine supporting Tap Mode, Strum Mode (with HOPO),
/// sustain note scoring, Overdrive/Star Power, Rock Meter, and Pause/Practice speed.
@MainActor
final class GameplayEngine: ObservableObject {
    let song: SongItem
    let difficulty: Difficulty
    let chart: SongChart
    let audioURL: URL
    let startOffsetSeconds: Double

    @Published var settings: PlaySettings
    @Published private(set) var songTime: Double = -2.0
    @Published private(set) var isPlaying: Bool = false
    @Published private(set) var isPaused: Bool = false
    @Published private(set) var isFinished: Bool = false

    // Score & Performance
    @Published private(set) var score: Int = 0
    @Published private(set) var combo: Int = 0
    @Published private(set) var maxCombo: Int = 0
    @Published private(set) var rockMeter: Double = 0.65       // 0.0 (fail) .. 1.0 (rocking!)
    @Published private(set) var overdriveMeter: Double = 0.0   // 0.0 .. 1.0 (activatable at >= 0.5)
    @Published private(set) var isOverdriveActive: Bool = false

    // Judgement counts & live feedback
    @Published private(set) var perfectCount: Int = 0
    @Published private(set) var greatCount: Int = 0
    @Published private(set) var goodCount: Int = 0
    @Published private(set) var missCount: Int = 0

    @Published private(set) var lastJudgement: HitJudgement? = nil
    @Published private(set) var lastJudgementTimestamp: Double = -10.0
    @Published private(set) var hitBursts: [HitBurstEvent] = []
    @Published private(set) var laneHeld: [Bool] = Array(repeating: false, count: LanePalette.laneCount)
    @Published private(set) var activeSustainLanes: [Bool] = Array(repeating: false, count: LanePalette.laneCount)

    @Published private(set) var noteStates: [RuntimeNoteState] = []
    @Published private(set) var results: GameResults? = nil
    @Published private(set) var loadError: String? = nil

    let audioEngine = AudioPlaybackEngine()

    // Hit windows (in seconds)
    private let perfectWindow: Double = 0.048
    private let greatWindow: Double = 0.092
    private let goodWindow: Double = 0.138
    private let missCutoff: Double = 0.158

    private var scanCursor: Int = 0
    private var lastFrameSongTime: Double = -2.0
    private var lastHitWallTime: Double = 0.0
    private var sustainScoreRemainder: Double = 0.0
    private var starPowerNotesHitInRun: Int = 0

    init(
        song: SongItem,
        difficulty: Difficulty,
        audioURL: URL,
        settings: PlaySettings,
        startAtSeconds: Double? = nil
    ) {
        self.song = song
        self.difficulty = difficulty
        self.chart = song.chart(for: difficulty)
        self.audioURL = audioURL
        self.settings = settings
        self.startOffsetSeconds = startAtSeconds ?? -2.0
        self.noteStates = Array(repeating: .upcoming, count: self.chart.notes.count)
    }

    var baseMultiplier: Int {
        min(4, 1 + (combo / 10))
    }

    var activeMultiplier: Int {
        baseMultiplier * (isOverdriveActive ? 2 : 1)
    }

    var canActivateOverdrive: Bool {
        !isOverdriveActive && overdriveMeter >= 0.50
    }

    var accuracy: Double {
        let judged = perfectCount + greatCount + goodCount + missCount
        guard judged > 0 else { return 1.0 }
        let weighted = Double(perfectCount) * HitJudgement.perfect.accuracyWeight
            + Double(greatCount) * HitJudgement.great.accuracyWeight
            + Double(goodCount) * HitJudgement.good.accuracyWeight
        return weighted / Double(judged)
    }

    var progress: Double {
        guard song.duration > 0 else { return 0 }
        return min(1.0, max(0.0, songTime / song.duration))
    }

    var notes: [Note] {
        chart.notes
    }

    // MARK: - Lifecycle

    func start() {
        do {
            try audioEngine.load(url: audioURL)
        } catch {
            loadError = error.localizedDescription
            return
        }
        resetState()

        // Pre-mark any notes earlier than startOffsetSeconds (when playtesting mid-song from Chart Editor)
        if startOffsetSeconds > 0 {
            for i in 0..<chart.notes.count {
                if chart.notes[i].time < startOffsetSeconds - 0.05 {
                    noteStates[i] = .hit
                    scanCursor = i + 1
                } else {
                    break
                }
            }
        }

        let initialTime = startOffsetSeconds > 0 ? max(0, startOffsetSeconds - 1.5) : startOffsetSeconds
        songTime = initialTime
        lastFrameSongTime = initialTime
        isPlaying = true
        isPaused = false
        isFinished = false

        audioEngine.play(
            from: initialTime,
            rate: settings.practiceSpeed,
            musicVolume: settings.musicVolume,
            sfxVolume: settings.sfxVolume
        )
    }

    func restart() {
        stop()
        start()
    }

    func pause() {
        guard isPlaying, !isPaused, !isFinished else { return }
        audioEngine.pause()
        isPaused = true
        isPlaying = false
    }

    func resume() {
        guard isPaused, !isFinished else { return }
        isPaused = false
        isPlaying = true
        audioEngine.resume(
            rate: settings.practiceSpeed,
            musicVolume: settings.musicVolume,
            sfxVolume: settings.sfxVolume
        )
    }

    func stop() {
        audioEngine.stop()
        isPlaying = false
        isPaused = false
    }

    func applyUpdatedSettings(_ newSettings: PlaySettings) {
        let speedChanged = abs(newSettings.practiceSpeed - settings.practiceSpeed) > 0.001
        settings = newSettings
        audioEngine.setVolumes(music: settings.musicVolume, sfx: settings.sfxVolume)
        if speedChanged && isPlaying {
            let t = currentCalibratedSongTime()
            audioEngine.play(
                from: t,
                rate: settings.practiceSpeed,
                musicVolume: settings.musicVolume,
                sfxVolume: settings.sfxVolume
            )
        }
    }

    private func resetState() {
        score = 0
        combo = 0
        maxCombo = 0
        rockMeter = 0.65
        overdriveMeter = 0.0
        isOverdriveActive = false
        perfectCount = 0
        greatCount = 0
        goodCount = 0
        missCount = 0
        lastJudgement = nil
        lastJudgementTimestamp = -10.0
        hitBursts = []
        laneHeld = Array(repeating: false, count: LanePalette.laneCount)
        activeSustainLanes = Array(repeating: false, count: LanePalette.laneCount)
        noteStates = Array(repeating: .upcoming, count: chart.notes.count)
        scanCursor = 0
        results = nil
        loadError = nil
        sustainScoreRemainder = 0
        starPowerNotesHitInRun = 0
    }

    private func currentCalibratedSongTime() -> Double {
        audioEngine.currentTime() - (settings.audioOffsetMs / 1000.0)
    }

    // MARK: - Frame Update (called at 60–120Hz via TimelineView)

    func updateFrame() {
        guard isPlaying, !isPaused, !isFinished else { return }

        let nowSongTime = currentCalibratedSongTime()
        let dt = max(0, min(0.1, nowSongTime - lastFrameSongTime))
        lastFrameSongTime = nowSongTime
        songTime = nowSongTime

        // 1. Drain Overdrive if active
        if isOverdriveActive {
            overdriveMeter = max(0.0, overdriveMeter - (dt / 8.5))
            if overdriveMeter <= 0.001 {
                overdriveMeter = 0.0
                isOverdriveActive = false
            }
        }

        // 2. Advance scanCursor past settled notes & check for missed notes / sustain holds
        let total = chart.notes.count
        var newActiveSustains = Array(repeating: false, count: LanePalette.laneCount)

        var idx = scanCursor
        while idx < total {
            let note = chart.notes[idx]
            let state = noteStates[idx]

            // Stop scanning far into the future
            if note.time > nowSongTime + 0.5 && state == .upcoming {
                break
            }

            switch state {
            case .upcoming:
                if nowSongTime - note.time > missCutoff {
                    noteStates[idx] = .missed
                    registerMiss(lane: note.lane, playBuzz: false)
                }

            case .holding:
                if nowSongTime >= note.endTime - 0.03 {
                    noteStates[idx] = .hit
                } else if laneHeld[note.lane] {
                    newActiveSustains[note.lane] = true
                    sustainScoreRemainder += dt * 130.0 * Double(activeMultiplier)
                    if sustainScoreRemainder >= 1.0 {
                        let pts = Int(sustainScoreRemainder)
                        score += pts
                        sustainScoreRemainder -= Double(pts)
                    }
                    if note.isStarPower && !isOverdriveActive {
                        overdriveMeter = min(1.0, overdriveMeter + dt * 0.09)
                    }
                } else {
                    // Released sustain early — stop scoring tail without penalizing combo
                    noteStates[idx] = .hit
                }

            case .hit, .missed:
                if idx == scanCursor && note.endTime < nowSongTime - 0.3 {
                    scanCursor = idx + 1
                }
            }

            idx += 1
        }

        activeSustainLanes = newActiveSustains

        // 3. Prune expired hit bursts (> 0.42s old)
        if !hitBursts.isEmpty {
            let cutoff = nowSongTime - 0.42
            hitBursts.removeAll { $0.createdAt < cutoff }
        }

        // 4. Check fail condition
        if !settings.noFailMode && rockMeter <= 0.0 {
            finishSession(failed: true)
            return
        }

        // 5. Check end of song
        let lastNoteEnd = chart.notes.last?.endTime ?? 0
        let songEnd = max(song.duration + 0.4, lastNoteEnd + 1.2)
        if nowSongTime >= songEnd {
            finishSession(failed: false)
        }
    }

    // MARK: - Player Input Handling

    /// Called when a lane is pressed via controller or keyboard.
    func handleLaneDown(_ lane: Int, fromTouch: Bool = false) {
        guard lane >= 0 && lane < LanePalette.laneCount else { return }
        laneHeld[lane] = true
        guard isPlaying, !isPaused, !isFinished else { return }

        if settings.strumMode && !fromTouch {
            // In Strum Mode: pressing a fret alone can still hit HOPO notes if combo > 0!
            if combo > 0 {
                attemptSingleLaneHit(lane: lane, requireHopo: true)
            }
        } else {
            // Tap Mode (or Touch input): direct hit on press!
            attemptSingleLaneHit(lane: lane, requireHopo: false)
        }
    }

    func handleLaneUp(_ lane: Int) {
        guard lane >= 0 && lane < LanePalette.laneCount else { return }
        laneHeld[lane] = false
    }

    /// Called when player strums (D-pad Up/Down or Right Stick) in Strum Mode.
    func handleStrum() {
        guard isPlaying, !isPaused, !isFinished else { return }
        guard settings.strumMode else { return }

        let now = songTime
        let heldSet = Set((0..<LanePalette.laneCount).filter { laneHeld[$0] })
        guard !heldSet.isEmpty else {
            registerOverstrumPenalty()
            return
        }

        // Gather all upcoming notes inside the hit window grouped near the earliest candidate
        let candidates = upcomingNotesInWindow(around: now)
        guard let earliest = candidates.first else {
            registerOverstrumPenalty()
            return
        }

        // Collect all notes belonging to the same chord (within 35ms of earliest)
        let chordGroup = candidates.filter { abs(chart.notes[$0].time - chart.notes[earliest].time) <= 0.035 }
        let requiredLanes = Set(chordGroup.map { chart.notes[$0].lane })

        // Classic Guitar Hero fret rule:
        // - For chords (2+ notes): held lanes must match required lanes
        // - For single notes: highest held lane must match the note's lane!
        let matches: Bool
        if requiredLanes.count > 1 {
            matches = (heldSet == requiredLanes)
        } else if let targetLane = requiredLanes.first {
            matches = (heldSet.max() == targetLane)
        } else {
            matches = false
        }

        if matches {
            for noteIdx in chordGroup {
                let note = chart.notes[noteIdx]
                let delta = abs(now - note.time)
                let judgement = judgementFor(delta: delta)
                registerHit(noteIndex: noteIdx, judgement: judgement)
            }
        } else {
            registerOverstrumPenalty()
        }
    }

    func activateOverdrive() {
        guard isPlaying, !isPaused, !isFinished else { return }
        guard canActivateOverdrive else { return }
        isOverdriveActive = true
        rockMeter = min(1.0, rockMeter + 0.12)
        if settings.hitSoundsEnabled {
            audioEngine.playOverdriveSound()
        }
    }

    // MARK: - Hit Matching Internals

    private func upcomingNotesInWindow(around now: Double) -> [Int] {
        var result: [Int] = []
        let total = chart.notes.count
        var i = scanCursor
        while i < total {
            let note = chart.notes[i]
            if note.time > now + goodWindow { break }
            if noteStates[i] == .upcoming && abs(now - note.time) <= goodWindow {
                result.append(i)
            }
            i += 1
        }
        return result
    }

    private func attemptSingleLaneHit(lane: Int, requireHopo: Bool) {
        let now = songTime
        let total = chart.notes.count

        var bestIdx: Int? = nil
        var bestDelta = Double.greatestFiniteMagnitude

        var i = scanCursor
        while i < total {
            let note = chart.notes[i]
            if note.time > now + goodWindow { break }
            if noteStates[i] == .upcoming && note.lane == lane {
                if !requireHopo || note.isHopo {
                    let delta = abs(now - note.time)
                    if delta <= goodWindow && delta < bestDelta {
                        bestDelta = delta
                        bestIdx = i
                    }
                }
            }
            i += 1
        }

        if let hitIdx = bestIdx {
            let judgement = judgementFor(delta: bestDelta)
            registerHit(noteIndex: hitIdx, judgement: judgement)
        } else if !requireHopo {
            registerOverstrumPenalty()
        }
    }

    private func judgementFor(delta: Double) -> HitJudgement {
        if delta <= perfectWindow { return .perfect }
        if delta <= greatWindow { return .great }
        return .good
    }

    private func registerHit(noteIndex: Int, judgement: HitJudgement) {
        let note = chart.notes[noteIndex]
        noteStates[noteIndex] = note.isSustain ? .holding : .hit

        combo += 1
        if combo > maxCombo { maxCombo = combo }

        switch judgement {
        case .perfect: perfectCount += 1
        case .great: greatCount += 1
        case .good: goodCount += 1
        case .miss: missCount += 1
        }

        score += judgement.baseScore * activeMultiplier

        let meterBoost = judgement.rockMeterDelta * (isOverdriveActive ? 1.5 : 1.0)
        rockMeter = min(1.0, max(0.0, rockMeter + meterBoost))

        // Charge Overdrive on Star Power notes (and subtly on long streaks)
        if !isOverdriveActive {
            if note.isStarPower {
                overdriveMeter = min(1.0, overdriveMeter + 0.065)
                starPowerNotesHitInRun += 1
            } else if combo > 0 && combo % 25 == 0 {
                overdriveMeter = min(1.0, overdriveMeter + 0.08)
            }
        }

        lastJudgement = judgement
        lastJudgementTimestamp = songTime
        lastHitWallTime = CACurrentMediaTime()

        hitBursts.append(HitBurstEvent(
            lane: note.lane,
            judgement: judgement,
            createdAt: songTime,
            isStarPower: note.isStarPower || isOverdriveActive
        ))

        if settings.hitSoundsEnabled {
            audioEngine.playHitSound()
        }
    }

    private func registerMiss(lane: Int, playBuzz: Bool) {
        combo = 0
        missCount += 1
        rockMeter = max(0.0, rockMeter + HitJudgement.miss.rockMeterDelta)
        lastJudgement = .miss
        lastJudgementTimestamp = songTime

        hitBursts.append(HitBurstEvent(
            lane: lane,
            judgement: .miss,
            createdAt: songTime,
            isStarPower: false
        ))

        if playBuzz && settings.hitSoundsEnabled {
            audioEngine.playMissSound()
        }
    }

    private func registerOverstrumPenalty() {
        // Tiny 70ms grace right after a hit so simultaneous chord inputs or micro-bounces aren't punished
        if CACurrentMediaTime() - lastHitWallTime < 0.070 {
            return
        }
        // Only penalize during active song (not during lead-in before first note)
        guard songTime >= 0 else { return }
        if combo > 0 {
            combo = 0
            rockMeter = max(0.0, rockMeter - 0.035)
            lastJudgement = .miss
            lastJudgementTimestamp = songTime
            if settings.hitSoundsEnabled {
                audioEngine.playMissSound()
            }
        }
    }

    private func finishSession(failed: Bool) {
        guard !isFinished else { return }
        isFinished = true
        isPlaying = false
        audioEngine.stop()

        let totalNotes = chart.notes.count
        let acc = accuracy
        let fullCombo = !failed && missCount == 0 && (perfectCount + greatCount + goodCount) == totalNotes && totalNotes > 0
        let grade = GameResults.computeGrade(accuracy: acc, fullCombo: fullCombo, failed: failed)

        results = GameResults(
            songID: song.id,
            songTitle: song.title,
            songArtist: song.artist,
            difficulty: difficulty,
            score: score,
            maxCombo: maxCombo,
            perfectCount: perfectCount,
            greatCount: greatCount,
            goodCount: goodCount,
            missCount: missCount,
            totalNotes: totalNotes,
            accuracy: acc,
            grade: grade,
            fullCombo: fullCombo,
            isNewHighScore: false,
            failed: failed
        )
    }
}
