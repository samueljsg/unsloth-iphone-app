import AVFoundation
import SwiftUI
import UIKit

struct AudioStudioView: View {
    @Bindable var appState: AppState

    @State private var ttsText: String = ""
    @State private var voices: [AudioVoiceItem] = []
    @State private var selectedVoiceID: String = ""
    @State private var gallery: [AudioGalleryItem] = []
    @State private var isSynthesizing: Bool = false

    // Live Mic -> Whisper STT
    @State private var isRecording: Bool = false
    @State private var isTranscribing: Bool = false
    @State private var transcriptText: String = ""
    @State private var recorder: AVAudioRecorder?
    @State private var recordURL: URL?
    @State private var player: AVAudioPlayer?
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                // Text-to-Speech Section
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
                        Task { await synthesizeSpeech() }
                    } label: {
                        HStack {
                            Spacer()
                            if isSynthesizing {
                                ProgressView().tint(.white)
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

                // Whisper Speech-to-Text Section
                SectionCard("Speech-to-Text (Whisper STT)", icon: "mic.fill") {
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

                if let errorMessage {
                    Text(errorMessage).font(.caption).foregroundStyle(.red)
                }

                // Audio History Gallery
                SectionCard("Audio Clips (\(gallery.count))", icon: "music.note.list") {
                    if gallery.isEmpty {
                        Text("Generated TTS clips will appear here.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(gallery) { clip in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(clip.text ?? clip.prompt ?? clip.id)
                                        .font(.subheadline)
                                        .lineLimit(2)
                                    if let voice = clip.voice {
                                        Text(voice).font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Button {
                                    Task { await playClip(clip) }
                                } label: {
                                    Image(systemName: "play.circle.fill")
                                        .font(.title2)
                                        .foregroundStyle(UnslothTheme.emerald)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }
            }
            .padding(14)
        }
        .background(UnslothTheme.background)
        .refreshable { await loadAll() }
        .task { await loadAll() }
    }

    private func loadAll() async {
        guard let client = appState.apiClient else { return }
        async let vTask: AudioVoicesResponse? = try? client.request(AudioVoicesResponse.self, path: "/api/inference/audio/voices")
        async let gTask: AudioGalleryResponse? = try? client.request(AudioGalleryResponse.self, path: "/api/inference/audio/gallery")

        let (v, g) = await (vTask, gTask)
        if let v { voices = v.voices ?? [] }
        if let g { gallery = g.allItems }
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
            try playAudioData(data)
            await loadAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func playClip(_ clip: AudioGalleryItem) async {
        guard let client = appState.apiClient else { return }
        do {
            let data = try await client.fetchBinary(path: "/api/inference/audio/gallery/\(clip.id)/file")
            try playAudioData(data)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func playAudioData(_ data: Data) throws {
        try AVAudioSession.sharedInstance().setCategory(.playback)
        try AVAudioSession.sharedInstance().setActive(true)
        let audioPlayer = try AVAudioPlayer(data: data)
        player = audioPlayer
        audioPlayer.play()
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
