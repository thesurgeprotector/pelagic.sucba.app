import SwiftUI
import PhotosUI
import PelagicKit

/// Name, tagline and photo. A picked photo opens "Move and Scale" first.
struct EditProfileView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var tagline = ""
    /// The photo being moved and scaled; set when one is picked or adjusted.
    @State private var cropping: CropSource?
    @State private var pickerItem: PhotosPickerItem?
    @State private var loadingPhoto = false
    @State private var photoError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        VStack(spacing: 10) {
                            ZStack {
                                DiverAvatar(size: 96)
                                if loadingPhoto { ProgressView().controlSize(.large) }
                            }
                            PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
                                Text(env.diver.profile.hasPhoto ? "Change Photo" : "Add Photo")
                            }
                            if env.diver.profile.hasPhoto {
                                Button("Move and Scale") {
                                    if let data = env.diver.originalPhotoData() { cropping = CropSource(data: data) }
                                }
                                .font(.subheadline)
                                Button("Remove Photo", role: .destructive) { env.diver.removePhoto() }
                                    .font(.subheadline)
                            }
                            if let photoError {
                                Text(photoError).font(.caption).foregroundStyle(.red)
                            }
                        }
                        Spacer()
                    }
                    // Several buttons share this row: without this, a tap
                    // fires all of them (and Remove Photo wins).
                    .buttonStyle(.borderless)
                    .listRowBackground(Color.clear)
                }
                Section("Name") {
                    TextField("Your name", text: $name)
                        .textContentType(.name)
                        .submitLabel(.done)
                }
                Section {
                    TextField("A line about you", text: $tagline)
                        .submitLabel(.done)
                        .onChange(of: tagline) { _, new in
                            if new.count > DiverProfile.taglineLimit || new.contains(where: \.isNewline) {
                                tagline = String(new.replacing("\n", with: " ").prefix(DiverProfile.taglineLimit))
                            }
                        }
                } header: {
                    Text("Tagline")
                } footer: {
                    Text("\(tagline.count)/\(DiverProfile.taglineLimit) · Shown under your name, e.g. \"Cold water, warm heart.\"")
                        .monospacedDigit()
                }
            }
            .navigationTitle("Edit Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        let line = DiverProfile.cleanTagline(tagline)
                        env.diver.update { $0.name = trimmed; $0.tagline = line }
                        dismiss()
                    }
                }
            }
            .onAppear {
                name = env.diver.profile.name
                tagline = env.diver.profile.tagline
            }
            .sheet(item: $cropping) { source in
                AvatarCropView(imageData: source.data) { crop in
                    env.diver.setPhoto(original: source.data, crop: crop)
                    photoError = env.diver.saveError
                }
                .interactiveDismissDisabled()
            }
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                Task { await load(item) }
            }
        }
    }

    private func load(_ item: PhotosPickerItem) async {
        loadingPhoto = true
        defer { loadingPhoto = false; pickerItem = nil }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                photoError = String(localized: "That photo couldn't be loaded.")
                return
            }
            guard let upright = DiverProfileStore.preparedOriginal(data) else {
                photoError = String(localized: "That photo couldn't be loaded.")
                return
            }
            photoError = nil
            cropping = CropSource(data: upright)
        } catch {
            photoError = error.localizedDescription
        }
    }
}

/// A photo waiting in "Move and Scale".
private struct CropSource: Identifiable {
    let id = UUID()
    let data: Data
}

#Preview("Edit profile") {
    EditProfileView().environment(AppEnvironment.preview())
}

#Preview("Edit profile, empty, dark") {
    EditProfileView().environment(AppEnvironment.preview(diver: DiverProfile())).preferredColorScheme(.dark)
}
