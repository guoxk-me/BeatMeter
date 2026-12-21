import AVFoundation
import Combine
import UIKit

// AI modified: let the audio player loop a complete bar even when iOS suspends UI timers.
@MainActor
final class Metronome: ObservableObject {
    @Published private(set) var isPlaying = false
    @Published private(set) var isImporting = false
    @Published private(set) var beat = 0
    @Published private(set) var isPausedForMusic = false
    @Published var shouldPauseForMusic: Bool {
        didSet {
            guard oldValue != shouldPauseForMusic else { return }
            defaults.set(shouldPauseForMusic, forKey: "pauseForMusic")
            guard isPlaying else {
                isPausedForMusic = false
                return
            }
            do {
                _ = try activateAudioSession(changingPolicy: true)
            } catch {
                stop()
                playbackFailed = true
            }
        }
    }
    @Published var playbackFailed = false
    @Published private(set) var customName: String?
    @Published private(set) var bpm: Int
    @Published private(set) var voice: BeatVoice
    @Published var hasHaptics: Bool {
        didSet { defaults.set(hasHaptics, forKey: "haptics") }
    }
    @Published var hasSound: Bool {
        didSet { defaults.set(hasSound, forKey: "sound"); updateVolume() }
    }
    @Published var volume: Double {
        didSet { defaults.set(volume, forKey: "volume"); updateVolume() }
    }

    private let defaults = UserDefaults.standard
    private var player: AVAudioPlayer?
    private var timer: Timer?
    private var tempoUpdate: Task<Void, Never>?
    private var tapTempo = TapTempo()
    private var isForeground = true
    private var voiceSamples: [Int16] = []
    private let downbeatHaptic = UIImpactFeedbackGenerator(style: .medium)
    private let beatHaptic = UIImpactFeedbackGenerator(style: .light)

    private static var customURL: URL {
        get throws {
            try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                        appropriateFor: nil, create: true).appendingPathComponent("beat-sound.wav")
        }
    }

    init() {
        let saved = UserDefaults.standard
        saved.register(defaults: ["tempo": 170, "haptics": true, "sound": true, "volume": 1.0])
        bpm = min(220, max(40, saved.integer(forKey: "tempo")))
        hasHaptics = saved.bool(forKey: "haptics")
        shouldPauseForMusic = saved.bool(forKey: "pauseForMusic")
        hasSound = saved.bool(forKey: "sound")
        volume = min(1, max(0, saved.double(forKey: "volume")))
        let hasCustomFile = (try? Self.customURL).map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        let restoredName = hasCustomFile ? saved.string(forKey: "customName") : nil
        customName = restoredName
        let selected = BeatVoice(rawValue: saved.string(forKey: "voice") ?? "") ?? .click
        voice = selected == .custom && restoredName == nil ? .click : selected
    }

    func changeTempo(to proposed: Int) {
        let tempo = min(220, max(40, proposed))
        guard bpm != tempo else { return }
        bpm = tempo
        defaults.set(tempo, forKey: "tempo")
        // AI modified: keep audio rolling while the slider passes through intermediate tempos.
        tempoUpdate?.cancel()
        guard isPlaying else { return }
        tempoUpdate = Task {
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard !Task.isCancelled, isPlaying else { return }
            play()
        }
    }

    func tap() {
        if let tempo = tapTempo.tap(at: ProcessInfo.processInfo.systemUptime) { changeTempo(to: tempo) }
    }

    func select(_ next: BeatVoice) {
        guard next != .custom || customName != nil else { return }
        voiceSamples = []
        voice = next
        defaults.set(next.rawValue, forKey: "voice")
        if isPlaying { play() }
    }

    func importWav(from url: URL) async throws {
        guard !isImporting else { throw CocoaError(.userCancelled) }
        isImporting = true
        defer { isImporting = false }
        let destination = try Self.customURL
        try await Task.detached(priority: .userInitiated) {
            let hasAccess = url.startAccessingSecurityScopedResource()
            defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
            let samples = try BeatAudio.readWav(at: url)
            // AI modified: replace the stored sound only after the new file decodes successfully.
            try BeatAudio.wav(samples: samples).write(to: destination, options: .atomic)
        }.value
        customName = url.lastPathComponent
        defaults.set(customName, forKey: "customName")
        select(.custom)
    }

    private func activateAudioSession(changingPolicy: Bool = false) throws -> Bool {
        let session = AVAudioSession.sharedInstance()
        if shouldPauseForMusic {
            if session.isOtherAudioPlaying || session.secondaryAudioShouldBeSilencedHint {
                pauseForOtherAudio()
                return false
            }
            #if targetEnvironment(simulator)
            // Simulator cannot reliably report competing sessions. Yield on the explicit switch.
            if changingPolicy {
                pauseForOtherAudio()
                return false
            }
            #endif
        }
        try session.setCategory(.playback, mode: .default, options: shouldPauseForMusic ? [] : .mixWithOthers)
        try session.setActive(true)
        return true
    }

    func play() {
        tempoUpdate?.cancel()
        do {
            guard try activateAudioSession() else { return }
            if voiceSamples.isEmpty {
                voiceSamples = voice == .custom ? try BeatAudio.readWav(at: Self.customURL) : voice.samples()
            }
            let next = try AVAudioPlayer(data: BeatAudio.bar(bpm: bpm, sound: voiceSamples))
            next.numberOfLoops = -1
            next.volume = hasSound ? Float(volume) : 0
            next.prepareToPlay()
            player?.stop()
            guard next.play() else { throw CocoaError(.fileReadUnknown) }
            player = next
            isPlaying = true
            isPausedForMusic = false
            playbackFailed = false
            beat = 0
            pulse()
            startVisualClock()
        } catch {
            stop()
            playbackFailed = true
        }
    }

    func pauseForOtherAudio() {
        stop()
        playbackFailed = false
        isPausedForMusic = shouldPauseForMusic
    }

    func stop() {
        isPausedForMusic = false
        tempoUpdate?.cancel()
        timer?.invalidate()
        timer = nil
        player?.stop()
        player = nil
        isPlaying = false
        beat = 0
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func setForeground(_ active: Bool) {
        isForeground = active
        if active && isPlaying {
            refreshBeat()
            if isPlaying { startVisualClock() }
        } else {
            timer?.invalidate()
            timer = nil
        }
    }

    private func updateVolume() {
        player?.volume = hasSound ? Float(volume) : 0
    }

    private func startVisualClock() {
        timer?.invalidate()
        guard isForeground else { return }
        let clock = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshBeat() }
        }
        timer = clock
        RunLoop.main.add(clock, forMode: .common)
    }

    private func refreshBeat() {
        guard let player, player.isPlaying, player.duration > 0 else { stop(); return }
        // AI modified: read the audible bar position so foregrounding never replays missed beats.
        let current = Int(player.currentTime / player.duration * Double(BeatAudio.beatsPerBar)) % BeatAudio.beatsPerBar
        guard beat != current else { return }
        beat = current
        pulse()
    }

    private func pulse() {
        guard hasHaptics && isForeground else { return }
        (beat == 0 ? downbeatHaptic : beatHaptic).impactOccurred()
    }
}
