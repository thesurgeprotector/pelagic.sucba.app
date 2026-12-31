import SwiftUI
import PelagicKit

/// The dive site search floating across the top of the map (Serge,
/// 2026-12-30: it was buried in Map Settings). Opens with the keyboard up;
/// matches drop down under the bar as the diver types.
struct SiteSearchBar: View {
    let registry: DiveSiteRegistry
    let pick: (RegistrySite) -> Void
    let close: () -> Void
    @State var query = ""
    @FocusState private var focused: Bool
    /// Keeps the results clear of the keyboard on the smallest iPhone.
    private static let resultsHeight: CGFloat = 280

    private var isBlank: Bool { query.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        VStack(spacing: 10) {
            bar
            if registry.sites.isEmpty {
                card { ContentUnavailableView("Couldn't load dive sites", systemImage: "exclamationmark.triangle", description: Text("The dive site list that comes with the app could not be read. Reinstalling the app should fix it.")) }
            } else if !isBlank {
                card { results(registry.searchSites(query)) }
            }
        }
        .onAppear { focused = true }
    }

    private var bar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            // The placeholder is its own text: the field's prompt keeps the
            // light-mode grey when the glass turns dark over the globe.
            TextField("", text: $query)
                .accessibilityLabel(Text("Site, island or country"))
                .overlay(alignment: .leading) {
                    if query.isEmpty {
                        Text("Site, island or country")
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .focused($focused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
            Button("Close Search", systemImage: "xmark", action: close)
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .frame(width: 44, height: 48)
                .contentShape(Rectangle())
        }
        .font(.body)
        .padding(.leading, 16)
        .padding(.trailing, 4)
        .frame(minHeight: 48)
        .glassPill()
        .accessibilityAction(.escape, close)
    }

    @ViewBuilder
    private func results(_ matches: [RegistrySite]) -> some View {
        if matches.isEmpty {
            ContentUnavailableView.search(text: query)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(matches) { site in
                        Button { pick(site) } label: {
                            RegistrySiteRow(site: site)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Divider().padding(.leading, 16)
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private func card(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .frame(maxWidth: .infinity)
            .frame(height: Self.resultsHeight)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

#Preview("Search, results") {
    SiteSearchBar(registry: .bundled, pick: { _ in }, close: {}, query: "reef").padding()
}

#Preview("Search, results, dark") {
    SiteSearchBar(registry: .bundled, pick: { _ in }, close: {}, query: "reef").padding()
        .preferredColorScheme(.dark)
}

#Preview("Search, no match") {
    SiteSearchBar(registry: .bundled, pick: { _ in }, close: {}, query: "zzzz").padding()
}

#Preview("Search, couldn't load") {
    SiteSearchBar(registry: DiveSiteRegistry(sites: []), pick: { _ in }, close: {}).padding()
}
