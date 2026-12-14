import SwiftUI
import PelagicKit

/// Certification cards stacked like a wallet: each card shows its top
/// edge; tap one to bring it forward, tap the open card to edit it.
struct CertificationWallet: View {
    let certifications: [Certification]
    let edit: (Certification) -> Void
    @State private var openID: UUID?

    /// How much of each stacked card shows.
    private let peek: CGFloat = 58
    private let cardHeight: CGFloat = 200

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(certifications.enumerated()), id: \.element.id) { index, certification in
                let isOpen = openID == certification.id
                let isLast = index == certifications.count - 1
                CertificationCard(certification: certification)
                    .frame(height: cardHeight)
                    .frame(height: isOpen || isLast ? cardHeight : peek, alignment: .top)
                    .padding(.bottom, isOpen && !isLast ? 10 : 0)
                    .zIndex(Double(index))
                    .onTapGesture {
                        if isOpen || (isLast && openID == nil) {
                            edit(certification)
                        } else {
                            withAnimation(.snappy) { openID = isOpen ? nil : certification.id }
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint(Text(isOpen ? "Opens the card to edit" : "Shows the whole card"))
            }
        }
        .animation(.snappy, value: openID)
    }
}

/// One card: agency badge, certification name, number and date.
struct CertificationCard: View {
    let certification: Certification

    private var agencyLabel: String {
        certification.course.agency == .other ? (certification.course.agencyName ?? "") : certification.course.agency.shortName
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                AgencyBadge(name: agencyLabel)
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    if let date = certification.issuedOn {
                        Text(date.formatted(.dateTime.month(.abbreviated).year()))
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    if let expires = certification.expiresOn {
                        ExpiryPill(date: expires, state: CertificationExpiry.state(of: certification) ?? .ok)
                    }
                }
            }
            Spacer(minLength: 12)
            Text(certification.course.name)
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)
                .lineLimit(2)
            VStack(alignment: .leading, spacing: 2) {
                Text("Certification number").font(.caption2).foregroundStyle(.white.opacity(0.7))
                Text(certification.number.isEmpty ? "–" : certification.number)
                    .font(.system(.body, design: .monospaced).weight(.semibold))
                    .foregroundStyle(.white)
            }
            .padding(.top, 8)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(AgencyBadge.color(for: agencyLabel).gradient, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.15)))
        .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
    }
}

/// "Expires Mar 2027" on a card; orange when soon, red once expired.
private struct ExpiryPill: View {
    let date: Date
    let state: GearMaintenance.State

    var body: some View {
        let month = date.formatted(.dateTime.month(.abbreviated).year())
        Text(state == .due ? String(localized: "Expired \(month)") : String(localized: "Expires \(month)"))
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(.white)
            .background(background, in: Capsule())
    }

    private var background: Color {
        switch state {
        case .ok: .white.opacity(0.22)
        case .dueSoon: .orange
        case .due: .red
        }
    }
}

/// The issuing agency's mark. A lettered placeholder until the agencies'
/// own logos are licensed.
struct AgencyBadge: View {
    let name: String
    var size: CGFloat = 44

    static func color(for name: String) -> Color {
        let palette: [Color] = [.blue, .indigo, .teal, .cyan, .purple, .mint]
        let sum = name.uppercased().unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return palette[sum % palette.count]
    }

    var body: some View {
        Text(name.isEmpty ? "?" : name)
            .font(.system(size: size * 0.32, weight: .heavy, design: .rounded))
            .minimumScaleFactor(0.5)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .foregroundStyle(Self.color(for: name))
            .frame(minWidth: size, minHeight: size)
            .background(.white, in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
            .accessibilityLabel(Text(name))
    }
}

#Preview("Wallet") {
    ScrollView {
        CertificationWallet(certifications: SampleDives.diver.sortedCertifications) { _ in }
            .padding()
    }
}

#Preview("Wallet, dark") {
    ScrollView {
        CertificationWallet(certifications: SampleDives.diver.sortedCertifications) { _ in }
            .padding()
    }
    .preferredColorScheme(.dark)
}
