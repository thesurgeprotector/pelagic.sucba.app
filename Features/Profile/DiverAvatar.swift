import SwiftUI
import PelagicKit

/// The diver's photo, or their initials when there is none.
struct DiverAvatar: View {
    @Environment(AppEnvironment.self) private var env
    var size: CGFloat = 64

    var body: some View {
        let profile = env.diver.profile
        Group {
            if profile.hasPhoto, let image = UIImage(contentsOfFile: env.diver.photoURL.path) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(Circle())
            } else if !profile.name.isEmpty {
                InitialsAvatar(name: profile.name, size: size)
            } else {
                Image(systemName: "person.crop.circle.fill")
                    .resizable()
                    .frame(width: size, height: size)
                    .foregroundStyle(.tint)
            }
        }
        .id(env.diver.photoRevision)
        .accessibilityHidden(true)
    }
}
