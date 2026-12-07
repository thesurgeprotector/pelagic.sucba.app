import SwiftUI
import PhotosUI
import PelagicKit

/// Name and photo.
struct EditProfileView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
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
                                Button("Remove Photo", role: .destructive) { env.diver.removePhoto() }
                                    .font(.subheadline)
                            }
                            if let photoError {
                                Text(photoError).font(.caption).foregroundStyle(.red)
                            }
                        }
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                }
                Section("Name") {
                    TextField("Your name", text: $name)
                        .textContentType(.name)
                        .submitLabel(.done)
                }
            }
            .navigationTitle("Edit Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        env.diver.update { $0.name = trimmed }
                        dismiss()
                    }
                }
            }
            .onAppear { name = env.diver.profile.name }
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
            env.diver.setPhoto(data)
            photoError = env.diver.saveError
        } catch {
            photoError = error.localizedDescription
        }
    }
}

#Preview("Edit profile") {
    EditProfileView().environment(AppEnvironment.preview())
}

#Preview("Edit profile, empty, dark") {
    EditProfileView().environment(AppEnvironment.preview(diver: DiverProfile())).preferredColorScheme(.dark)
}
