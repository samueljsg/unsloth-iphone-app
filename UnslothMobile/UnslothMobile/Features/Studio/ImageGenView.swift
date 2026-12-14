import SwiftUI
import UIKit

struct ImageGenView: View {
    @Bindable var appState: AppState

    @State private var prompt: String = ""
    @State private var negativePrompt: String = ""
    @State private var width: Int = 1024
    @State private var height: Int = 1024
    @State private var steps: Int = 20
    @State private var guidance: Double = 3.5

    @State private var gallery: [GeneratedImageItem] = []
    @State private var isGenerating: Bool = false
    @State private var errorMessage: String?
    @State private var inspectingImage: GeneratedImageItem?
    @State private var saveToast: String?

    private let aspectPresets: [(String, Int, Int)] = [
        ("1:1", 1024, 1024),
        ("16:9", 1344, 768),
        ("9:16", 768, 1344),
        ("4:3", 1152, 896)
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                SectionCard("Image Generation (FLUX / Diffusion)", icon: "photo.artframe") {
                    TextField("Describe the image to generate…", text: $prompt, axis: .vertical)
                        .lineLimit(2...5)
                        .padding(10)
                        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))

                    TextField("Negative prompt (optional)", text: $negativePrompt)
                        .font(.caption)
                        .padding(8)
                        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(aspectPresets, id: \.0) { preset in
                                Button("\(preset.0) (\(preset.1)×\(preset.2))") {
                                    width = preset.1
                                    height = preset.2
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .tint(width == preset.1 && height == preset.2 ? UnslothTheme.emerald : .secondary)
                            }
                        }
                    }

                    HStack {
                        Stepper("Steps: \(steps)", value: $steps, in: 1...60)
                            .font(.caption)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text("Guidance Scale").font(.caption)
                            Spacer()
                            Text(String(format: "%.1f", guidance)).font(.caption.monospacedDigit())
                        }
                        Slider(value: $guidance, in: 1.0...15.0, step: 0.5)
                    }

                    if let errorMessage {
                        Text(errorMessage).font(.caption).foregroundStyle(.red)
                    }

                    Button {
                        Task { await generateImage() }
                    } label: {
                        HStack {
                            Spacer()
                            if isGenerating {
                                ProgressView().tint(.white)
                                Text("Generating on GPU…").padding(.leading, 8)
                            } else {
                                Label("Generate Image", systemImage: "sparkles")
                                    .fontWeight(.semibold)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 10)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isGenerating || prompt.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                // Gallery Grid
                SectionCard("Image Gallery (\(gallery.count))", icon: "photo.on.rectangle.angled") {
                    if gallery.isEmpty {
                        Text("Generated images from your Unsloth Studio server appear here.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if let client = appState.apiClient {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                            ForEach(gallery) { item in
                                Button {
                                    inspectingImage = item
                                } label: {
                                    AuthenticatedImageView(
                                        client: client,
                                        path: "/api/inference/images/gallery/\(item.id)/file"
                                    )
                                    .frame(height: 165)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(14)
        }
        .background(UnslothTheme.background)
        .refreshable { await loadGallery() }
        .task { await loadGallery() }
        .sheet(item: $inspectingImage) { item in
            NavigationStack {
                VStack(spacing: 12) {
                    if let client = appState.apiClient {
                        AuthenticatedImageView(
                            client: client,
                            path: "/api/inference/images/gallery/\(item.id)/file",
                            contentMode: .fit
                        )
                        .frame(maxHeight: 420)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    if let p = item.prompt {
                        Text(p)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal)
                    }
                    if let saveToast {
                        Text(saveToast).font(.caption).foregroundStyle(UnslothTheme.emerald)
                    }
                    HStack(spacing: 12) {
                        Button {
                            Task { await saveToPhotos(item) }
                        } label: {
                            Label("Save to Photos", systemImage: "square.and.arrow.down")
                        }
                        .buttonStyle(.borderedProminent)

                        Button(role: .destructive) {
                            Task { await deleteImage(item) }
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        .buttonStyle(.bordered)
                    }
                    Spacer()
                }
                .padding()
                .navigationTitle("Generated Image")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { inspectingImage = nil }
                    }
                }
            }
        }
    }

    private func loadGallery() async {
        guard let client = appState.apiClient else { return }
        if let resp = try? await client.request(ImageGalleryResponse.self, path: "/api/inference/images/gallery") {
            gallery = resp.allImages
        }
    }

    private func generateImage() async {
        guard let client = appState.apiClient else { return }
        isGenerating = true
        errorMessage = nil
        defer { isGenerating = false }

        let req = ImageGenerateRequest(
            prompt: prompt.trimmingCharacters(in: .whitespacesAndNewlines),
            negative_prompt: negativePrompt.isEmpty ? nil : negativePrompt,
            width: width,
            height: height,
            num_inference_steps: steps,
            guidance_scale: guidance
        )
        do {
            _ = try await client.request(
                ImageGenerateResponse.self,
                path: "/api/inference/images/generate",
                method: "POST",
                body: req,
                timeout: 600
            )
            await loadGallery()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func saveToPhotos(_ item: GeneratedImageItem) async {
        guard let client = appState.apiClient else { return }
        do {
            let data = try await client.fetchBinary(path: "/api/inference/images/gallery/\(item.id)/file")
            if let img = UIImage(data: data) {
                UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil)
                saveToast = "Saved to iPhone Photos!"
            }
        } catch {
            saveToast = "Save failed: \(error.localizedDescription)"
        }
    }

    private func deleteImage(_ item: GeneratedImageItem) async {
        guard let client = appState.apiClient else { return }
        try? await client.requestVoid(path: "/api/inference/images/gallery/\(item.id)", method: "DELETE")
        gallery.removeAll { $0.id == item.id }
        inspectingImage = nil
    }
}
