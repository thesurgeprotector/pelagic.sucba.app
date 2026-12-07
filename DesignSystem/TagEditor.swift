import SwiftUI

/// Tags as pills, each removable with its ×, then one small "+ Tag" pill
/// that opens a drop-down: a field for a new tag and the diver's most used
/// tags.
struct TagEditor: View {
    @Binding var tags: [String]
    /// Most used first.
    var suggestions: [String] = []
    @State private var adding = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Tags")
            FlowLayout {
                ForEach(tags, id: \.self) { tag in
                    TagPill(text: tag) { tags.removeAll { $0 == tag } }
                }
                Button { adding = true } label: {
                    Label("Tag", systemImage: "plus")
                        .font(.subheadline.weight(.medium))
                        .imageScale(.small)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .overlay(Capsule().strokeBorder(.tint.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                        .fixedSize()
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
                .accessibilityLabel(Text("Add tag"))
                .popover(isPresented: $adding, arrowEdge: .top) {
                    TagDropDown(tags: $tags, suggestions: suggestions) { adding = false }
                        .presentationCompactAdaptation(.popover)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// The "+ Tag" drop-down: type a new tag, or tap a common one.
private struct TagDropDown: View {
    @Binding var tags: [String]
    let suggestions: [String]
    let close: () -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    private var unused: [String] {
        suggestions.filter { suggestion in !tags.contains { $0.caseInsensitiveCompare(suggestion) == .orderedSame } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Image(systemName: "number").foregroundStyle(.secondary)
                TextField("New tag", text: $text)
                    .focused($focused)
                    .textInputAutocapitalization(.never)
                    .submitLabel(.done)
                    .onSubmit { add(text) }
            }
            .padding(12)
            if !unused.isEmpty {
                Divider()
                Text("Common tags")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(unused, id: \.self) { tag in
                            Button { add(tag) } label: {
                                Text("#\(tag)")
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 9)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 220)
            }
        }
        .frame(width: 240)
        .onAppear { focused = unused.isEmpty }
    }

    private func add(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        text = ""
        guard !trimmed.isEmpty else { close(); return }
        if !tags.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) { tags.append(trimmed) }
        close()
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
