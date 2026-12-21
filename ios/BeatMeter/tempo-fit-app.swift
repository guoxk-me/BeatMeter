import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

private let tempoAccent = Color(red: 0.20, green: 0.78, blue: 0.48)

@main
@MainActor
struct BeatMeterApp: App {
    @StateObject private var metronome = Metronome()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("language") private var language = "system"
    @State private var sheet: ToolSheet?

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                MetronomeScreen(metronome: metronome)
                    .navigationTitle("BeatMeter")
                    .toolbar {
                        Button { sheet = .settings } label: { Label("Settings", systemImage: "gearshape") }
                        Button { sheet = .about } label: { Label("About", systemImage: "info.circle") }
                    }
            }
            .sheet(item: $sheet) { selected in
                NavigationStack {
                    Group {
                        if selected == .settings {
                            SoundSettings(metronome: metronome, language: $language)
                        } else {
                            List {
                                Text("Set a tempo or tap along to find the beat.")
                                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                                Link("feedback@tempofit.app", destination: URL(string: "mailto:feedback@tempofit.app")!)
                            }.navigationTitle("About BeatMeter")
                        }
                    }.toolbar { Button("Done") { sheet = nil } }
                }
            }
            .environment(\.locale, language == "system" ? .autoupdatingCurrent : Locale(identifier: language))
            .preferredColorScheme(.dark)
            .tint(tempoAccent)
            .onChange(of: scenePhase) { phase in metronome.setForeground(phase == .active) }
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification).receive(on: RunLoop.main)) { note in
                if note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue,
                   metronome.isPlaying { metronome.pauseForOtherAudio() }
            }
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: RunLoop.main)) { note in
                if note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue,
                   metronome.isPlaying { metronome.stop() }
            }
        }
    }

    private enum ToolSheet: Int, Identifiable {
        case settings, about
        var id: Int { rawValue }
    }
}

struct MetronomeScreen: View {
    @ObservedObject var metronome: Metronome
    private let tempoPresets = [110, 160, 170, 180]
    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 24) {
                    Spacer(minLength: 0)
                    VStack(spacing: 6) {
                        Text(verbatim: "\(metronome.bpm)")
                            .font(.system(size: 88, weight: .bold, design: .rounded)).monospacedDigit()
                        // One beat cues one footfall, so the saved tempo is also the target cadence.
                        Text("steps/min · one beat per step").font(.headline).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 14) {
                        ForEach(0..<BeatAudio.beatsPerBar, id: \.self) { beat in
                            let active = metronome.isPlaying && metronome.beat == beat
                            Capsule().fill(active ? tempoAccent : Color.secondary.opacity(0.35))
                                .frame(width: active ? 34 : 16, height: 12)
                        }
                    }.accessibilityHidden(true)
                    Button("Tap with each step (3 or more)") { metronome.tap() }
                        .buttonStyle(.bordered).controlSize(.large)
                    VStack(spacing: 12) {
                        HStack {
                            Text("Target cadence").font(.headline)
                            Spacer()
                            Stepper("Target cadence", value: Binding(get: { metronome.bpm }, set: metronome.changeTempo(to:)),
                                    in: BeatAudio.tempoRange).labelsHidden()
                        }
                        Slider(value: Binding(get: { Double(metronome.bpm) },
                                              set: { metronome.changeTempo(to: Int($0)) }),
                               in: 40...220, step: 1) { Text("Target cadence") }
                    }
                    HStack(spacing: 6) {
                        ForEach(tempoPresets, id: \.self) { bpm in
                            Button { metronome.changeTempo(to: bpm) } label: {
                                Text(verbatim: "\(bpm)")
                                    .font(.subheadline.monospacedDigit())
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .tint(bpm == metronome.bpm ? tempoAccent : .secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    HStack {
                        Button {
                            if metronome.isPlaying { metronome.stop() } else { metronome.play() }
                        } label: {
                            Label(metronome.isPlaying ? "Pause" : "Start run", systemImage: metronome.isPlaying ? "pause.fill" : "play.fill")
                                .frame(maxWidth: .infinity)
                        }.buttonStyle(.borderedProminent)
                        Button { metronome.stop() } label: { Label("Stop", systemImage: "stop.fill") }
                            .buttonStyle(.bordered).disabled(!metronome.isPlaying)
                    }.controlSize(.large)
                    (metronome.voice == .custom ? Text(verbatim: metronome.customName ?? "WAV") : Text(LocalizedStringKey(metronome.voice.rawValue)))
                        .font(.footnote).foregroundStyle(.secondary)
                    if metronome.isPausedForMusic {
                        Text("Paused for other audio. Tap Start run to resume.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if metronome.playbackFailed {
                        Text("Playback failed. Check the audio output or select another sound.")
                            .font(.footnote).foregroundStyle(.red)
                    }
                }
                .padding(20)
                .frame(maxWidth: 560)
                .frame(minHeight: geometry.size.height)
                .frame(maxWidth: .infinity)
            }
        }
    }
}

struct SoundSettings: View {
    @ObservedObject var metronome: Metronome
    @Binding var language: String
    @State private var isPicking = false
    @State private var importMessage: LocalizedStringKey?

    var body: some View {
        Form {
            Section("Playback") {
                Picker("When other music plays", selection: $metronome.shouldPauseForMusic) {
                    Text("Play together").tag(false)
                    Text("Pause metronome").tag(true)
                }
                Toggle("Beat sound", isOn: $metronome.hasSound)
                Toggle("Haptic feedback", isOn: $metronome.hasHaptics)
                LabeledContent("Volume") { Text(metronome.volume, format: .percent) }
                Slider(value: $metronome.volume, in: 0...1) { Text("Volume") }
            }
            Section("Beat sound") {
                Picker("Current sound", selection: Binding(get: { metronome.voice }, set: metronome.select)) {
                    ForEach(BeatVoice.allCases.filter { $0 != .custom || metronome.customName != nil }, id: \.self) { voice in
                        Text(LocalizedStringKey(voice.rawValue)).tag(voice)
                    }
                }
                if let name = metronome.customName {
                    LabeledContent("Custom WAV", value: name)
                }
                Button("Import WAV") { isPicking = true }.disabled(metronome.isImporting)
                if let importMessage { Text(importMessage).font(.footnote) }
            }
            Picker("Language", selection: $language) {
                Text("Follow system").tag("system")
                Text(verbatim: "简体中文").tag("zh-Hans")
                Text(verbatim: "English").tag("en")
            }
        }
        .navigationTitle("Settings")
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.wav]) { selection in
            do {
                let url = try selection.get()
                Task {
                    do {
                        try await metronome.importWav(from: url)
                        importMessage = "Custom sound selected."
                    } catch { importMessage = "Unable to import this WAV file." }
                }
            } catch {
                if (error as NSError).code != NSUserCancelledError { importMessage = "Unable to import this WAV file." }
            }
        }
    }
}
