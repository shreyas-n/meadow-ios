//
//  NoteAudioPlayer.swift
//  MeadowHub
//
//  A voice note (Figma "Alicia Keys girl on fire"): the waveform scrolls
//  under a fixed red playhead, drag to scrub, big play button. The audio is
//  downloaded and decrypted with the note content's DEK, like the web.
//

import AVFoundation
import SwiftUI

@Observable
final class NoteAudioModel: NSObject, AVAudioPlayerDelegate {
    enum State: Equatable {
        case loading
        case failed
        case ready
    }

    private(set) var state: State = .loading
    private(set) var isPlaying = false
    /// One loudness value per bar, 0…1.
    private(set) var levels: [Float] = []
    private(set) var duration: TimeInterval = 0
    private(set) var file: URL?
    private var player: AVAudioPlayer?

    /// Bars per second of audio.
    static let barsPerSecond: Double = 8

    var currentTime: TimeInterval { player?.currentTime ?? 0 }

    func load(noteId: String, content: NoteContent?, api: MeadowAPI, vault: MediaVault, preview: Bool = false) async {
        do {
            let data: Data
            #if DEBUG
            if preview {
                data = try Self.sampleRecording()
            } else {
                data = try await vault.download(try await api.noteAudioURL(id: noteId), dek: content?.dek)
            }
            #else
            data = try await vault.download(try await api.noteAudioURL(id: noteId), dek: content?.dek)
            #endif
            var ext = switch content?.contentType {
            case "audio/wav": "wav"
            case "audio/mp3", "audio/mpeg": "mp3"
            default: "m4a"
            }
            if preview { ext = "wav" }
            let file = FileManager.default.temporaryDirectory.appending(path: "note-\(noteId).\(ext)")
            try data.write(to: file, options: [.atomic, .completeFileProtection])

            let player = try AVAudioPlayer(contentsOf: file)
            player.delegate = self
            player.prepareToPlay()
            self.player = player
            self.file = file
            duration = player.duration
            let barsPerSecond = Self.barsPerSecond
            levels = await Task.detached { Self.levels(of: file, barsPerSecond: barsPerSecond) }.value
            state = .ready
        } catch {
            state = .failed
        }
    }

    func togglePlay() {
        guard let player else { return }
        if player.isPlaying {
            player.pause()
            isPlaying = false
        } else {
            try? AVAudioSession.sharedInstance().setCategory(.playback)
            try? AVAudioSession.sharedInstance().setActive(true)
            if player.currentTime >= player.duration - 0.05 { player.currentTime = 0 }
            player.play()
            isPlaying = true
        }
    }

    func seek(to time: TimeInterval) {
        player?.currentTime = min(max(0, time), duration)
    }

    func stop() {
        player?.stop()
        isPlaying = false
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.isPlaying = false
            self.player?.currentTime = 0
        }
    }

    #if DEBUG
    /// 21 seconds of a tone that swells and fades, as WAV bytes, for previews.
    static func sampleRecording() throws -> Data {
        let rate = 16_000.0
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        let frames = AVAudioFrameCount(rate * 21)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        let samples = buffer.floatChannelData![0]
        for i in 0..<Int(frames) {
            let t = Double(i) / rate
            let envelope = max(0, sin(t * 1.3)) * max(0, sin(t * 0.37 + 0.4))
            samples[i] = Float(envelope * sin(2 * .pi * 220 * t))
        }
        let url = FileManager.default.temporaryDirectory.appending(path: "sample-note.wav")
        try? FileManager.default.removeItem(at: url)
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        try file.write(from: buffer)
        // The WAV header (with the length) is only written on close.
        file.close()
        return try Data(contentsOf: url)
    }
    #endif

    /// Peak loudness per bar, scaled so the loudest bar is 1.
    nonisolated static func levels(of url: URL, barsPerSecond: Double) -> [Float] {
        guard let file = try? AVAudioFile(forReading: url) else { return [] }
        let format = file.processingFormat
        let framesPerBar = AVAudioFrameCount(max(1, format.sampleRate / barsPerSecond))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: framesPerBar) else { return [] }

        var levels: [Float] = []
        while file.framePosition < file.length {
            do { try file.read(into: buffer, frameCount: framesPerBar) } catch { break }
            guard let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 else { break }
            var peak: Float = 0
            for i in 0..<Int(buffer.frameLength) { peak = max(peak, abs(channel[i])) }
            levels.append(peak)
        }
        let loudest = levels.max() ?? 0
        guard loudest > 0 else { return levels }
        return levels.map { $0 / loudest }
    }
}

struct NoteAudioPlayer: View {
    let item: NoteItem
    let content: NoteContent?
    let store: NotesStore
    /// The decrypted file, for sharing.
    let onFile: (URL) -> Void

    @State private var model = NoteAudioModel()
    @State private var scrubStart: TimeInterval?
    @State private var scrubTime: TimeInterval?

    private let barWidth: CGFloat = 3
    private let barGap: CGFloat = 2

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            switch model.state {
            case .loading:
                ProgressView().frame(height: 120)
            case .failed:
                Text("Could not load your note content. Please try again.")
                    .meadowFont(.footnote1)
                    .foregroundStyle(Color.Meadow.textSecondary)
                    .frame(height: 120)
            case .ready:
                waveform
            }
            Spacer()
            Button {
                model.togglePlay()
            } label: {
                Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(Color.Meadow.textPrimary)
                    .frame(width: 72, height: 72)
                    .background(Color.Meadow.neutral200, in: .circle)
            }
            .buttonStyle(.plain)
            .disabled(model.state != .ready)
            .accessibilityLabel(model.isPlaying ? "Pause" : "Play")
            .padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity)
        .task {
            #if DEBUG
            await model.load(noteId: item.id, content: content, api: store.api, vault: store.vault, preview: store.isPreview)
            #else
            await model.load(noteId: item.id, content: content, api: store.api, vault: store.vault)
            #endif
            if let file = model.file { onFile(file) }
        }
        .onDisappear { model.stop() }
    }

    private var waveform: some View {
        TimelineView(.animation(paused: !model.isPlaying)) { _ in
            let time = scrubTime ?? model.currentTime
            let step = barWidth + barGap
            GeometryReader { proxy in
                let center = proxy.size.width / 2
                let offset = center - CGFloat(time * NoteAudioModel.barsPerSecond) * step
                Canvas { context, size in
                    let midY = size.height / 2
                    // Dotted baseline before and after the recording.
                    for x in stride(from: CGFloat(0), through: size.width, by: step) {
                        let index = Int(((x - offset) / step).rounded(.down))
                        if index < 0 || index >= model.levels.count {
                            context.fill(Path(CGRect(x: x, y: midY - 3, width: barWidth - 1, height: 6)),
                                         with: .color(Color.Meadow.textPrimary))
                        }
                    }
                    for (index, level) in model.levels.enumerated() {
                        let x = offset + CGFloat(index) * step
                        guard x > -step, x < size.width + step else { continue }
                        let height = max(6, CGFloat(level) * size.height * 0.9)
                        context.fill(Path(roundedRect: CGRect(x: x, y: midY - height / 2, width: barWidth, height: height),
                                          cornerRadius: barWidth / 2),
                                     with: .color(Color.Meadow.textPrimary))
                    }
                }
                .overlay {
                    Rectangle()
                        .fill(Color.Meadow.red)
                        .frame(width: 2)
                        .position(x: center, y: proxy.size.height / 2)
                        .frame(height: proxy.size.height)
                }
                .contentShape(.rect)
                .gesture(
                    DragGesture(minimumDistance: 2)
                        .onChanged { value in
                            let start = scrubStart ?? model.currentTime
                            scrubStart = start
                            let delta = -Double(value.translation.width / step) / NoteAudioModel.barsPerSecond
                            scrubTime = min(max(0, start + delta), model.duration)
                        }
                        .onEnded { _ in
                            if let scrubTime { model.seek(to: scrubTime) }
                            scrubStart = nil
                            scrubTime = nil
                        }
                )
            }
        }
        .frame(height: 120)
        .accessibilityElement()
        .accessibilityLabel("Waveform")
        .accessibilityValue(NoteFormatting.duration(model.currentTime * 1000))
        .accessibilityAdjustableAction { direction in
            let step: TimeInterval = direction == .increment ? 5 : -5
            model.seek(to: model.currentTime + step)
        }
    }
}
