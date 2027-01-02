import SwiftUI

/// A rounded card on the grouped background, with a header row and an
/// optional trailing action (usually Edit). Used by the dive page.
struct Card<Content: View>: View {
    let title: LocalizedStringKey
    let systemImage: String
    var actionTitle: LocalizedStringKey? = nil
    var action: (() -> Void)? = nil
    /// Extra control in the title row, such as a menu.
    var accessory: AnyView? = nil
    /// Color of the title's icon, e.g. orange for a warning.
    var iconColor: Color? = nil
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(title, systemImage: systemImage)
                    .font(.headline)
                    .labelStyle(CardTitleLabelStyle(iconColor: iconColor))
                Spacer()
                if let accessory { accessory }
                if let actionTitle, let action {
                    Button(actionTitle, action: action)
                        .font(.subheadline.weight(.medium))
                }
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

private struct CardTitleLabelStyle: LabelStyle {
    let iconColor: Color?

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.icon.foregroundStyle(iconColor.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.tint)).imageScale(.medium)
            configuration.title
        }
    }
}

/// A label/value line inside a card. Hides itself when there is no value.
struct CardRow: View {
    let label: LocalizedStringKey
    let value: String?

    init(_ label: LocalizedStringKey, _ value: String?) {
        self.label = label
        self.value = value.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
    }

    var body: some View {
        if let value {
            HStack(alignment: .firstTextBaseline) {
                Text(label).foregroundStyle(.secondary)
                Spacer(minLength: 16)
                Text(value).multilineTextAlignment(.trailing)
            }
            .font(.subheadline)
        }
    }
}

/// A big number with a caption, for stat grids.
struct StatCard: View {
    let label: LocalizedStringKey
    let value: String
    let systemImage: String
    var detail: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(label, systemImage: systemImage)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title2.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            // Always take the detail line, so cards side by side match.
            Text(detail ?? " ").font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// A rounded tag, e.g. a piece of gear or a dive type.
struct Chip: View {
    let text: String
    var icon: Image? = nil

    init(text: String, systemImage: String? = nil) {
        self.text = text
        self.icon = systemImage.map { Image(systemName: $0) }
    }

    /// A chip with a drawn icon from the asset catalog (template image).
    init(text: String, icon: Image) {
        self.text = text
        self.icon = icon
    }

    var body: some View {
        HStack(spacing: 5) {
            if let icon {
                icon.resizable().scaledToFit().frame(width: 16, height: 16)
            }
            Text(text)
        }
        .font(.subheadline)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Color(.tertiarySystemFill), in: Capsule())
    }
}

/// Lays children out left to right, wrapping onto new lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(width: bounds.width, subviews: subviews)
        for row in rows {
            var x = bounds.minX
            for index in row.indices {
                let size = size(of: subviews[index], in: bounds.width)
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    private struct Row { var indices: [Int] = []; var y: CGFloat = 0; var width: CGFloat = 0; var height: CGFloat = 0 }

    /// Its natural size, or wrapped to the full width when it's wider than
    /// that (long names at large text sizes).
    private func size(of subview: Subviews.Element, in width: CGFloat) -> CGSize {
        let natural = subview.sizeThatFits(.unspecified)
        return natural.width > width ? subview.sizeThatFits(ProposedViewSize(width: width, height: nil)) : natural
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = size(of: subviews[index], in: width)
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if needed > width, !current.indices.isEmpty {
                rows.append(current)
                current = Row(y: current.y + current.height + spacing)
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}

/// A round avatar with initials, colored from the name so the same buddy
/// always gets the same color.
struct InitialsAvatar: View {
    let name: String
    var size: CGFloat = 44

    private var initials: String {
        let words = name.split(whereSeparator: { $0 == " " || $0 == "-" }).filter { $0.first?.isLetter == true }
        let letters = words.prefix(2).compactMap(\.first)
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }

    private var color: Color {
        let palette: [Color] = [.teal, .blue, .indigo, .cyan, .mint, .orange, .pink, .purple]
        let sum = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return palette[sum % palette.count]
    }

    var body: some View {
        Text(initials)
            .font(.system(size: size * 0.38, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color.gradient, in: Circle())
            .accessibilityHidden(true)
    }
}

/// One color per tank, shared by the gas card's pressure bars and the
/// profile chart's pressure lines, so tank 2 is the same color in both.
enum TankColors {
    static let palette: [Color] = [.blue, .orange, .purple, .pink]
    static func color(_ index: Int) -> Color { palette[index % palette.count] }
}

/// A small "part of Pro" line with a lock.
struct ProBadge: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "lock.fill")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }
}

#Preview("Cards") {
    ScrollView {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                StatCard(label: "Max depth", value: "24.3 m", systemImage: "arrow.down.to.line")
                StatCard(label: "Duration", value: "52 min", systemImage: "clock", detail: "Bottom 44 min")
            }
            Card(title: "Gear", systemImage: "backpack", actionTitle: "Edit", action: {}) {
                FlowLayout {
                    Chip(text: "3 mm wetsuit")
                    Chip(text: "Sample BCD")
                    Chip(text: "Sample Regulator")
                    Chip(text: "4 kg", systemImage: "scalemass")
                }
            }
            Card(title: "Buddies", systemImage: "person.2") {
                HStack { InitialsAvatar(name: "Alex Sample"); InitialsAvatar(name: "Jo") }
            }
            ProBadge(text: "Photos are part of Pro.")
        }
        .padding()
    }
    .background(Color(.systemGroupedBackground))
}

#Preview("Cards, dark") {
    VStack(spacing: 12) {
        StatCard(label: "Water", value: "26 °C", systemImage: "thermometer.medium")
        Card(title: "Notes", systemImage: "note.text") { Text("Placeholder notes.") }
    }
    .padding()
    .background(Color(.systemGroupedBackground))
    .preferredColorScheme(.dark)
}
