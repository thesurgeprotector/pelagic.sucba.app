import SwiftUI

/// Tags as pills: each tag removable with its ×, a field to add more, and
/// the diver's most used tags as one-tap pills.
struct TagEditor: View {
    @Binding var tags: [String]
    /// Most used first.
    var suggestions: [String] = []
    @State private var newTag = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Tags")
            if !tags.isEmpty {
                FlowLayout {
                    ForEach(tags, id: \.self) { tag in
                        TagPill(text: tag) { tags.removeAll { $0 == tag } }
                    }
                }
            }
            TextField("Add tag", text: $newTag)
                .onSubmit(add)
                .submitLabel(.done)
                .textInputAutocapitalization(.never)
            let unused = suggestions.filter { suggestion in !tags.contains { $0.caseInsensitiveCompare(suggestion) == .orderedSame } }
            if !unused.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Most used").font(.caption).foregroundStyle(.secondary)
                    FlowLayout {
                        ForEach(unused, id: \.self) { tag in
                            Button { tags.append(tag) } label: {
                                Label(tag, systemImage: "plus")
                                    .font(.subheadline)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .overlay(Capsule().strokeBorder(.tint.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.tint)
                            .accessibilityLabel(Text("Add tag \(tag)"))
                        }
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func add() {
        let trimmed = newTag.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        newTag = ""
        guard !trimmed.isEmpty, !tags.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) else { return }
        tags.append(trimmed)
    }
}

/// One tag. With `remove`, shows an × that deletes it.
struct TagPill: View {
    let text: String
    var remove: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 6) {
            Text("#\(text)")
            if let remove {
                Button(action: remove) {
                    Image(systemName: "xmark").font(.caption2.weight(.bold))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Remove tag \(text)"))
            }
        }
        .font(.subheadline.weight(.medium))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .foregroundStyle(.tint)
        .background(.tint.opacity(0.14), in: Capsule())
    }
}

#Preview("Tags") {
    @Previewable @State var tags = ["turtle", "drift"]
    Form { TagEditor(tags: $tags, suggestions: ["night", "turtle", "wreck", "macro"]) }
}

#Preview("Tags, empty, dark") {
    @Previewable @State var tags: [String] = []
    Form { TagEditor(tags: $tags, suggestions: []) }.preferredColorScheme(.dark)
}
