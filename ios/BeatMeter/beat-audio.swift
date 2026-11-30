import AVFoundation

enum BeatVoice: String, CaseIterable {
    case click = "Classic Click"
    case beep = "Soft Beep"
    case digital = "Sharp Digital"
    case woodblock = "Woodblock"
    case cowbell = "Cowbell"
    case hiHat = "Hi-Hat"
    case clave = "Clave"
    case custom = "Custom WAV"

    func samples() -> [Int16] {
        let duration: Double
        switch self {
        case .click: duration = 0.09
        case .beep: duration = 0.11
        case .digital: duration = 0.075
        case .woodblock: duration = 0.06
        case .cowbell: duration = 0.15
        case .hiHat: duration = 0.05
        case .clave: duration = 0.04
        case .custom: return []
        }
        let count = Int(BeatAudio.sampleRate * duration)
        return (0..<count).map { frame in
            let phase = 2 * Double.pi * Double(frame) / BeatAudio.sampleRate
            let progress = Double(frame) / Double(count)
            let amplitude: Double
            switch self {
            case .click:
                amplitude = (0.75 * sin(1640 * phase) + 0.4 * sin(2420 * phase)) * exp(-12 * progress)
            case .beep:
                amplitude = (0.72 * sin(880 * phase) + 0.2 * sin(1320 * phase)) * min(1, progress * 18) * exp(-5 * progress)
            case .digital:
                amplitude = (sin(1200 * phase) + sin(2400 * phase) / 3 + sin(3600 * phase) / 5) * exp(-10.5 * progress)
            case .woodblock:
                amplitude = (sin(800 * phase) + 0.3 * sin(1600 * phase)) * exp(-15 * progress)
            case .cowbell:
                amplitude = (0.6 * sin(540 * phase) + 0.4 * sin(800 * phase)) * exp(-6 * progress)
            case .hiHat:
                amplitude = (Double.random(in: -1...1) - 0.5 * sin(5000 * phase)) * exp(-25 * progress)
            case .clave:
                amplitude = (sin(2500 * phase) + 0.25 * sin(5000 * phase)) * exp(-20 * progress)
            case .custom: return 0
            }
            return Int16(clamping: Int(amplitude * 26000))
        }
    }
}

enum BeatAudio {
    static let sampleRate = 22050.0
    static let tempoRange = 40...220
    static let beatsPerBar = 4

    static func readWav(at url: URL) throws -> [Int16] {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let header = try handle.read(upToCount: 12) ?? Data()
        guard header.count == 12, header.prefix(4) == Data("RIFF".utf8),
              header.suffix(4) == Data("WAVE".utf8) else { throw CocoaError(.fileReadCorruptFile) }

        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        let format = file.processingFormat
        guard (1...8).contains(format.channelCount), (1000...384000).contains(format.sampleRate),
              file.length > 0 else { throw CocoaError(.fileReadCorruptFile) }
        // AI modified: only decode the portion that can fit in the slowest beat.
        let frames = AVAudioFrameCount(min(file.length, Int64(format.sampleRate * 60 / Double(tempoRange.lowerBound))))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        try file.read(into: buffer, frameCount: frames)
        guard let channels = buffer.floatChannelData, buffer.frameLength > 0 else { throw CocoaError(.fileReadCorruptFile) }
        let ratio = format.sampleRate / sampleRate
        let count = max(1, Int(Double(buffer.frameLength) / ratio))
        return try (0..<count).map { frame in
            let position = Double(frame) * ratio
            let index = min(Int(buffer.frameLength) - 1, Int(position))
            let next = min(index + 1, Int(buffer.frameLength) - 1)
            let fraction = Float(position - Double(index))
            var mixed: Float = 0
            for channel in 0..<Int(format.channelCount) {
                let first = channels[channel][index]
                mixed += first + (channels[channel][next] - first) * fraction
            }
            guard mixed.isFinite else { throw CocoaError(.fileReadCorruptFile) }
            return Int16(max(-1, min(1, mixed / Float(format.channelCount))) * 32767)
        }
    }

    static func bar(bpm: Int, sound: [Int16]) -> Data {
        let tempo = max(tempoRange.lowerBound, min(tempoRange.upperBound, bpm))
        let beatFrames = Int((sampleRate * 60 / Double(tempo)).rounded())
        var bar = [Int16](repeating: 0, count: beatFrames * beatsPerBar)
        let length = min(sound.count, Int(Double(beatFrames) * 0.82))
        // AI modified: taper each clip so trimming a long WAV does not click at the boundary.
        let attack = max(1, min(length / 4, Int(sampleRate * 0.002)))
        let release = max(1, min(length / 4, Int(sampleRate * 0.015)))
        for beat in 0..<beatsPerBar {
            let gain = beat == 0 ? 1.28 : 0.96
            for frame in 0..<length {
                let envelope = min(1, Double(frame + 1) / Double(attack), Double(length - frame) / Double(release))
                bar[beat * beatFrames + frame] = Int16(clamping: Int(Double(sound[frame]) * gain * envelope))
            }
        }
        return wav(samples: bar)
    }

    static func wav(samples: [Int16]) -> Data {
        let byteCount = UInt32(samples.count * 2)
        var bytes = Data("RIFF".utf8)
        func append<T: FixedWidthInteger>(_ number: T) {
            withUnsafeBytes(of: number.littleEndian) { bytes.append(contentsOf: $0) }
        }
        append(36 + byteCount)
        bytes.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16))
        append(UInt16(1)) // PCM
        append(UInt16(1)) // Mono
        append(UInt32(sampleRate))
        append(UInt32(sampleRate) * 2)
        append(UInt16(2))
        append(UInt16(16))
        bytes.append(contentsOf: "data".utf8)
        append(byteCount)
        samples.withUnsafeBytes { bytes.append(contentsOf: $0) }
        return bytes
    }
}

struct TapTempo {
    private var taps = [TimeInterval]()

    mutating func tap(at time: TimeInterval) -> Int? {
        if let last = taps.last, time - last >= 2 || time <= last { taps.removeAll() }
        taps.removeAll { time - $0 >= 3 }
        taps.append(time)
        guard taps.count >= 3, let first = taps.first else { return nil }
        let bpm = 60 * Double(taps.count - 1) / (time - first)
        return Int(min(220, max(40, bpm.rounded())))
    }
}
