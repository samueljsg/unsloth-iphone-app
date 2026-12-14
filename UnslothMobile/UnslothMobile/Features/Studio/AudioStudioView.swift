import AVFoundation
import Observation
import SwiftUI
import UIKit

@Observable
@MainActor
final class AudioPlaybackController: NSObject, AVAudioPlayerDelegate {
    var activeClipID: String?
    var activeTitle: String = ""
    var isPlaying: Bool = false
    var currentTime: TimeInterval = 0
    var duration: TimeInterval = 0

    private var player: AVAudioPlayer?
    private var timer: Timer?

    var hasLoadedAudio: Bool { player != nil }

    func play(data: Data, clipID: String, title: String) throws {
        stop()
        try AVAudioSession.sharedInstance().setCategory(.playback)
        try AVAudioSession.sharedInstance().setActive(true)
        let newPlayer = try AVAudioPlayer(data: data)
        newPlayer.delegate = self
        newPlayer.prepareToPlay()
        newPlayer.play()

        player = newPlayer
        activeClipID = clipID
        activeTitle = title
        duration = newPlayer.duration
        currentTime = 0
        isPlaying = true
        startTimer()
    }

    func togglePlayPause() {
        guard let player else { return }
        if player.isPlaying {
            player.pause()
            isPlaying = false
            stopTimer()
        } else {
            player.play()
            isPlaying = true
            startTimer()
        }
    }

    func seek(to time: TimeInterval) {
        guard let player else { return }
        let clamped = min(max(0, time), duration)
        player.currentTime = clamped
        currentTime = clamped
    }

    func stop() {
        stopTimer()
        player?.stop()
        player = nil
        isPlaying = false
        currentTime = 0
        duration = 0
        activeClipID = nil
        activeTitle = ""
    }

    private func startTimer() {
        stopTimer()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let player = self.player else { return }
                self.currentTime = player.currentTime
                self.isPlaying = player.isPlaying
            }
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            self?.isPlaying = false
            self?.currentTime = 0
            self?.stopTimer()
        }
    }
}

struct AudioStudioView: View {
    @Bindable var appState: AppState

    @State private var audioMode: Int = 0 // 0 = Speak, 1 = Music / Songs, 2 = Transcribe
    @State private var playback = AudioPlaybackController()

    // Text-to-Speech
    @State private var ttsText: String = ""
    @State private var voices: [AudioVoiceItem] = []
    @State private var selectedVoiceID: String = ""
    @State private var isSynthesizing: Bool = false

    // Music / Song Generation
    @State private var musicMode: String = "song" // "song" | "sfx"
    @State private var musicPrompt: String = ""
    @State private var musicLyrics: String = ""
    @State private var musicInstrumental: Bool = false
    @State private var musicDuration: Double = 30
    @State private var isGeneratingMusic: Bool = false
    @State private var activeMusicCancelID: String?

    // Audio / TTS / Music & STT Model Loaders
    @State private var gallery: [AudioGalleryItem] = []
    @State private var ttsModels: [String] = []
    @State private var sttModels: [String] = []
    @State private var sttStatus: SttStatusResponse?
    @State private var loadingTTSModelID: String?
    @State private var loadingSTTModelID: String?
    @State private var isUnloadingSTT: Bool = false
    @State private var hubSearchCategory: HubModelCategory?

    // Live Mic -> Whisper STT
    @State private var isRecording: Bool = false
    @State private var isTranscribing: Bool = false
    @State private var transcriptText: String = ""
    @State private var recorder: AVAudioRecorder?
    @State private var recordURL: URL?
    @State private var errorMessage: String?

    private var isAudioModelLoaded: Bool {
        appState.inferenceStatus?.is_audio == true
    }

    private var isSTTLoaded: Bool {
        sttStatus?.loaded == true || !(sttStatus?.resolvedModelName ?? "").isEmpty
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                // Sub-mode switcher: Speak | Music / Songs | Transcribe
                Picker("Audio Mode", selection: $audioMode) {
                    Text("Speak (TTS)").tag(0)
                    Text("Songs / Music").tag(1)
                    Text("Transcribe").tag(2)
                }
                .pickerStyle(.segmented)

                // Now Playing Bar (Play / Pause / Stop / Scrub)
                if playback.hasLoadedAudio {
                    SectionCard("Now Playing", icon: "speaker.wave.2.fill") {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(playback.activeTitle)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)

                            if playback.duration > 0 {
                                Slider(
                                    value: Binding(
                                        get: { playback.currentTime },
                                        set: { playback.seek(to: $0) }
                                    ),
                                    in: 0...max(0.1, playback.duration)
                                )
                                .tint(UnslothTheme.emerald)

                                HStack {
                                    Text(formatTime(playback.currentTime))
                                    Spacer()
                                    Text(formatTime(playback.duration))
                                }
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                            }

                            HStack(spacing: 12) {
                                Button {
                                    playback.togglePlayPause()
                                } label: {
                                    Label(playback.isPlaying ? "Pause" : "Play", systemImage: playback.isPlaying ? "pause.fill" : "play.fill")
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)

                                Button(role: .destructive) {
                                    playback.stop()
                                } label: {
                                    Label("Stop", systemImage: "stop.fill")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                Spacer()
                            }
                        }
                    }
                }

                // Audio / TTS / Music Model Quick Loader (shown on Speak & Music tabs)
                if audioMode == 0 || audioMode == 1 {
                    SectionCard(audioMode == 1 ? "Music / Audio Model" : "TTS Audio Model", icon: "cpu") {
                        HStack {
                            StatusPill(
                                text: isAudioModelLoaded ? "Loaded: \(appState.activeModelName)" : "No Audio Model Loaded",
                                color: isAudioModelLoaded ? UnslothTheme.emerald : .orange
                            )
                            Spacer()
                            Button {
                                UIApplication.dismissKeyboard()
                                hubSearchCategory = .audio
                            } label: {
                                Label("Search HF", systemImage: "magnifyingglass")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }

                        if !isAudioModelLoaded && !ttsModels.isEmpty {
                            VStack(spacing: 8) {
                                ForEach(ttsModels, id: \.self) { modelID in
                                    HStack {
                                        Text(modelID)
                                            .font(.caption.monospaced())
                                            .lineLimit(1)
                                        Spacer()
                                        if loadingTTSModelID == modelID {
                                            ProgressView().controlSize(.small)
                                        } else {
                                            Button("Load") {
                                                UIApplication.dismissKeyboard()
                                                Task { await loadTTSModel(modelID) }
                                            }
                                            .buttonStyle(.borderedProminent)
                                            .controlSize(.mini)
                                            .disabled(loadingTTSModelID != nil)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Mode 0: Text-to-Speech
                if audioMode == 0 {
                    SectionCard("Text-to-Speech (TTS & Voice Cloning)", icon: "waveform") {
                        TextField("Enter text for Unsloth to speak…", text: $ttsText, axis: .vertical)
                            .lineLimit(2...5)
                            .padding(10)
                            .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))

                        if !voices.isEmpty {
                            Picker("Voice", selection: $selectedVoiceID) {
                                Text("Default Voice").tag("")
                                ForEach(voices) { v in
                                    Text(v.name).tag(v.id)
                                }
                            }
                            .pickerStyle(.menu)
                        }

                        Button {
                            UIApplication.dismissKeyboard()
                            Task { await synthesizeSpeech() }
                        } label: {
                            HStack {
                                Spacer()
                                if isSynthesizing {
                                    ProgressView().tint(.white)
                                    Text("Generating Speech…").padding(.leading, 8)
                                } else {
                                    Label("Generate Speech", systemImage: "speaker.wave.3.fill")
                                        .fontWeight(.semibold)
                                }
                                Spacer()
                            }
                            .padding(.vertical, 8)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isSynthesizing || ttsText.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }

                // Mode 1: Songs & Music Generation
                if audioMode == 1 {
                    SectionCard("Song & Music Generation", icon: "music.quarternote.3") {
                        Picker("Type", selection: $musicMode) {
                            Text("Song").tag("song")
                            Text("Sound FX").tag("sfx")
                        }
                        .pickerStyle(.segmented)

                        TextField(
                            musicMode == "song"
                                ? "Style / genre / mood (e.g. upbeat indie pop, acoustic guitar, warm vocals)…"
                                : "Describe the sound effect (e.g. rain on a tin roof with distant thunder)…",
                            text: $musicPrompt,
                            axis: .vertical
                        )
                        .lineLimit(2...4)
                        .padding(10)
                        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))

                        if musicMode == "song" {
                            Toggle("Instrumental (no vocals)", isOn: $musicInstrumental)
                                .font(.subheadline)

                            if !musicInstrumental {
                                TextField("Optional lyrics ([verse], [chorus]…)", text: $musicLyrics, axis: .vertical)
                                    .lineLimit(3...8)
                                    .font(.caption)
                                    .padding(10)
                                    .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                            }
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text("Duration").font(.caption)
                                Spacer()
                                Text("\(Int(musicDuration))s").font(.caption.monospacedDigit())
                            }
                            Slider(value: $musicDuration, in: 5...180, step: 5)
                                .tint(UnslothTheme.emerald)
                        }

                        HStack(spacing: 10) {
                            Button {
                                UIApplication.dismissKeyboard()
                                Task { await generateMusic() }
                            } label: {
                                HStack {
                                    Spacer()
                                    if isGeneratingMusic {
                                        ProgressView().tint(.white)
                                        Text("Composing on GPU…").padding(.leading, 8)
                                    } else {
                                        Label(musicMode == "song" ? "Generate Song" : "Generate Sound FX", systemImage: "music.note")
                                            .fontWeight(.semibold)
                                    }
                                    Spacer()
                                }
                                .padding(.vertical, 8)
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(isGeneratingMusic || (musicPrompt.trimmingCharacters(in: .whitespaces).isEmpty && musicLyrics.trimmingCharacters(in: .whitespaces).isEmpty))

                            if isGeneratingMusic {
                                Button("Cancel", role: .destructive) {
                                    Task { await cancelMusicGeneration() }
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                }

                // Mode 2: Whisper / ASR Speech-to-Text
                if audioMode == 2 {
                    SectionCard("Speech-to-Text (Whisper / ASR)", icon: "mic.fill") {
                        HStack {
                            StatusPill(
                                text: isSTTLoaded ? "STT: \(sttStatus?.resolvedModelName ?? "Loaded")" : "No STT Model Loaded",
                                color: isSTTLoaded ? UnslothTheme.emerald : .orange
                            )
                            Spacer()
                            Button {
                                UIApplication.dismissKeyboard()
                                hubSearchCategory = .stt
                            } label: {
                                Label("Search HF", systemImage: "magnifyingglass")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)

                            if isSTTLoaded {
                                Button(isUnloadingSTT ? "Unloading…" : "Unload", role: .destructive) {
                                    Task { await unloadSTTModel() }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                                .disabled(isUnloadingSTT)
                            }
                        }

                        if !isSTTLoaded && !sttModels.isEmpty {
                            VStack(spacing: 8) {
                                ForEach(sttModels, id: \.self) { modelID in
                                    HStack {
                                        Text(modelID)
                                            .font(.caption.monospaced())
                                            .lineLimit(1)
                                        Spacer()
                                        if loadingSTTModelID == modelID {
                                            ProgressView().controlSize(.small)
                                        } else {
                                            Button("Load") {
                                                UIApplication.dismissKeyboard()
                                                Task { await loadSTTModel(modelID) }
                                            }
                                            .buttonStyle(.borderedProminent)
                                            .controlSize(.mini)
                                            .disabled(loadingSTTModelID != nil)
                                        }
                                    }
                                }
                            }
                        }

                        Button {
                            Task { await toggleRecording() }
                        } label: {
                            HStack {
                                Spacer()
                                if isTranscribing {
                                    ProgressView().tint(.white)
                                    Text("Transcribing on Server…").padding(.leading, 8)
                                } else {
                                    Label(
                                        isRecording ? "Stop & Transcribe" : "Record Voice Note",
                                        systemImage: isRecording ? "stop.circle.fill" : "mic.circle.fill"
                                    )
                                    .fontWeight(.semibold)
                                }
                                Spacer()
                            }
                            .padding(.vertical, 8)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(isRecording ? .red : UnslothTheme.emerald)

                        if !transcriptText.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(transcriptText)
                                    .font(.subheadline)
                                    .textSelection(.enabled)
                                Button {
                                    UIPasteboard.general.string = transcriptText
                                } label: {
                                    Label("Copy Transcript", systemImage: "doc.on.doc")
                                        .font(.caption)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                        }
                    }
                }

                if let errorMessage {
                    Text(errorMessage).font(.caption).foregroundStyle(.red)
                }

                // Audio History Gallery (TTS + Generated Songs)
                SectionCard("Audio Clips & Songs (\(gallery.count))", icon: "music.note.list") {
                    if gallery.isEmpty {
                        Text("Generated songs and TTS clips will appear here.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(gallery) { clip in
                            let isThisClip = playback.activeClipID == clip.id
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(clip.text ?? clip.prompt ?? clip.id)
                                        .font(.subheadline)
                                        .lineLimit(2)
                                    HStack(spacing: 6) {
                                        if let voice = clip.voice { Text(voice) }
                                        if let m = clip.model { Text(m.split(separator: "/").last.map(String.init) ?? m) }
                                        if let dur = clip.duration_seconds { Text(formatTime(dur)) }
                                    }
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if isThisClip {
                                    Button {
                                        playback.togglePlayPause()
                                    } label: {
                                        Image(systemName: playback.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                            .font(.title2)
                                            .foregroundStyle(UnslothTheme.emerald)
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        playback.stop()
                                    } label: {
                                        Image(systemName: "stop.circle.fill")
                                            .font(.title2)
                                            .foregroundStyle(.red)
                                    }
                                    .buttonStyle(.plain)
                                } else {
                                    Button {
                                        Task { await playClip(clip) }
                                    } label: {
                                        Image(systemName: "play.circle.fill")
                                            .font(.title2)
                                            .foregroundStyle(UnslothTheme.emerald)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }
            }
            .padding(14)
        }
        .background(UnslothTheme.background)
        .onTapGesture { UIApplication.dismissKeyboard() }
        .refreshable { await loadAll() }
        .task { await loadAll() }
        .onDisappear { playback.stop() }
        .sheet(item: $hubSearchCategory) { cat in
            HubModelSearchSheet(appState: appState, initialCategory: cat) {
                Task { await loadAll() }
            }
        }
    }

    private func formatTime(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let m = total / 60
        let s = total % 60
        return String(format: "%d:%02d", m, s)
    }

    private func loadAll() async {
        guard let client = appState.apiClient else { return }
        await appState.refreshGlobalStatus()
        async let vTask: AudioVoicesResponse? = try? client.request(AudioVoicesResponse.self, path: "/api/inference/audio/voices")
        async let gTask: AudioGalleryResponse? = try? client.request(AudioGalleryResponse.self, path: "/api/inference/audio/gallery")
        async let sttTask: SttStatusResponse? = try? client.request(SttStatusResponse.self, path: "/api/inference/audio/stt/status")

        let (v, g, stt) = await (vTask, gTask, sttTask)
        if let v { voices = v.voices ?? [] }
        if let g { gallery = g.allItems }
        if let stt { sttStatus = stt }
        await loadAvailableAudioModels()
    }

    private func loadAvailableAudioModels() async {
        guard let client = appState.apiClient else { return }
        var ttsList: [String] = []
        var sttList: [String] = []

        if let catalog = try? await client.request(AudioCatalogResponse.self, path: "/api/inference/audio/catalog"),
           let models = catalog.models {
            for m in models where m.downloaded == true {
                let t = (m.task ?? "").lowercased()
                let lower = m.repo_id.lowercased()
                if t.contains("stt") || t.contains("asr") || t.contains("speech-recognition") || lower.contains("whisper") || lower.contains("asr") {
                    if !sttList.contains(m.repo_id) { sttList.append(m.repo_id) }
                } else {
                    if !ttsList.contains(m.repo_id) { ttsList.append(m.repo_id) }
                }
            }
        }

        if let cached = try? await client.request(CachedModelsResponse.self, path: "/api/models/cached-models") {
            for repo in cached.cached {
                let lower = repo.repo_id.lowercased()
                let id = repo.load_id ?? repo.repo_id
                if lower.contains("whisper") || lower.contains("asr") {
                    if !sttList.contains(id) { sttList.append(id) }
                } else if lower.contains("tts") || lower.contains("orpheus") || lower.contains("kokoro") || lower.contains("chatterbox") || lower.contains("sesame") || lower.contains("ace-step") || lower.contains("music") || lower.contains("heartmula") || lower.contains("yue") || (repo.audio_type != nil) {
                    if !ttsList.contains(id) { ttsList.append(id) }
                }
            }
        }

        ttsModels = ttsList
        sttModels = sttList
    }

    private func loadTTSModel(_ modelID: String) async {
        guard let client = appState.apiClient else { return }
        loadingTTSModelID = modelID
        errorMessage = nil
        defer { loadingTTSModelID = nil }
        do {
            _ = try await client.request(
                LoadModelResponse.self,
                path: "/api/inference/load",
                method: "POST",
                body: LoadModelRequest(model_path: modelID),
                timeout: 600
            )
            await appState.refreshGlobalStatus()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadSTTModel(_ modelID: String) async {
        guard let client = appState.apiClient else { return }
        loadingSTTModelID = modelID
        errorMessage = nil
        defer { loadingSTTModelID = nil }
        do {
            _ = try await client.request(
                SttStatusResponse.self,
                path: "/api/inference/audio/stt/load",
                method: "POST",
                body: SttLoadRequest(model: modelID),
                timeout: 300
            )
            sttStatus = try? await client.request(SttStatusResponse.self, path: "/api/inference/audio/stt/status")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func unloadSTTModel() async {
        guard let client = appState.apiClient else { return }
        isUnloadingSTT = true
        errorMessage = nil
        defer { isUnloadingSTT = false }
        do {
            try await client.requestVoid(path: "/api/inference/audio/stt/unload", method: "POST")
            sttStatus = try? await client.request(SttStatusResponse.self, path: "/api/inference/audio/stt/status")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func synthesizeSpeech() async {
        guard let client = appState.apiClient else { return }
        isSynthesizing = true
        errorMessage = nil
        defer { isSynthesizing = false }

        let req = AudioSpeakRequest(
            model: appState.inferenceStatus?.active_model ?? "default",
            messages: [ChatCompletionMessagePayload(role: "user", content: .string(ttsText))],
            voice: nil,
            voice_id: selectedVoiceID.isEmpty ? nil : selectedVoiceID,
            persist: true,
            stream: false
        )
        do {
            let body = try JSONEncoder().encode(req)
            let data = try await client.rawData(path: "/api/inference/audio/generate", method: "POST", body: body)
            try playback.play(data: data, clipID: "live-tts", title: String(ttsText.prefix(48)))
            await loadAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func generateMusic() async {
        guard let client = appState.apiClient else { return }
        isGeneratingMusic = true
        errorMessage = nil
        let cancelID = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        activeMusicCancelID = cancelID
        defer {
            isGeneratingMusic = false
            activeMusicCancelID = nil
        }

        let trimmedPrompt = musicPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedLyrics = musicLyrics.trimmingCharacters(in: .whitespacesAndNewlines)

        let req = AudioRunRequest(
            workflow: "music",
            model: nil,
            text: trimmedPrompt.isEmpty ? nil : trimmedPrompt,
            instructions: trimmedPrompt.isEmpty ? nil : trimmedPrompt,
            mode: musicMode,
            lyrics: (musicMode == "song" && !musicInstrumental && !trimmedLyrics.isEmpty) ? trimmedLyrics : nil,
            instrumental: musicMode == "song" ? musicInstrumental : true,
            duration_s: musicDuration,
            variations: 1,
            cancel_id: cancelID
        )

        do {
            let resp = try await client.request(
                AudioRunResponse.self,
                path: "/api/inference/audio/run",
                method: "POST",
                body: req,
                timeout: 600
            )
            await loadAll()
            if let clipID = resp.clips?.first?.resolvedID {
                let data = try await client.fetchBinary(path: "/api/inference/audio/gallery/\(clipID)/file")
                try playback.play(
                    data: data,
                    clipID: clipID,
                    title: trimmedPrompt.isEmpty ? "Generated Song" : String(trimmedPrompt.prefix(48))
                )
            } else if let b64 = resp.audio?.base64 ?? resp.audio?.data,
                      let data = Data(base64Encoded: b64) {
                try playback.play(
                    data: data,
                    clipID: "live-music",
                    title: trimmedPrompt.isEmpty ? "Generated Song" : String(trimmedPrompt.prefix(48))
                )
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func cancelMusicGeneration() async {
        guard let client = appState.apiClient, let cid = activeMusicCancelID else { return }
        try? await client.requestVoid(
            path: "/api/inference/audio/cancel",
            method: "POST",
            body: AudioCancelRequest(cancel_id: cid)
        )
    }

    private func playClip(_ clip: AudioGalleryItem) async {
        guard let client = appState.apiClient else { return }
        do {
            let data = try await client.fetchBinary(path: "/api/inference/audio/gallery/\(clip.id)/file")
            try playback.play(
                data: data,
                clipID: clip.id,
                title: clip.text ?? clip.prompt ?? clip.id
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func toggleRecording() async {
        if isRecording {
            recorder?.stop()
            isRecording = false
            guard let url = recordURL,
                  let data = try? Data(contentsOf: url),
                  let client = appState.apiClient else { return }
            isTranscribing = true
            defer { isTranscribing = false }
            do {
                let resp = try await client.uploadMultipart(
                    TranscriptionResponse.self,
                    path: "/api/inference/audio/transcribe",
                    fileName: "recording.m4a",
                    mimeType: "audio/m4a",
                    fileData: data
                )
                transcriptText = resp.text ?? ""
            } catch {
                errorMessage = error.localizedDescription
            }
        } else {
            do {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
                try session.setActive(true)
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("stt-\(UUID().uuidString).m4a")
                let rec = try AVAudioRecorder(url: url, settings: [
                    AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                    AVSampleRateKey: 16000,
                    AVNumberOfChannelsKey: 1
                ])
                rec.record()
                recorder = rec
                recordURL = url
                isRecording = true
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
