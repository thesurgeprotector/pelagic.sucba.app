import SwiftUI
import PelagicKit

/// "Submit to public dive sites": the toggle, how the diver is credited
/// (their name or "a <app> user"), and where the review stands. The team
/// reviews every site before it is published (Serge, 2026-12-12).
struct PublicSubmissionSection: View {
    @Binding var site: DiverSite
    let registry: DiveSiteRegistry
    @Environment(AppEnvironment.self) private var env

    private var profileName: String { env.diver.profile.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Section {
            Toggle(isOn: submitted) {
                Label("Submit to public dive sites", systemImage: "globe")
            }
            .disabled(site.isPublished)

            if let submission = site.submission {
                status(submission)
                if site.isPublished {
                    LabeledContent("Credit", value: submission.credit.byline(appName: Brand.appName))
                } else {
                    Picker("Credit", selection: credit) {
                        Text(profileName.isEmpty ? String(localized: "My name") : profileName)
                            .tag(CreditChoice.name)
                            .selectionDisabled(profileName.isEmpty)
                        Text("\(SiteCredit.article(before: Brand.appName)) \(Brand.appName) user").tag(CreditChoice.anonymous)
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    Text("Shows as \u{201C}\(submission.credit.byline(appName: Brand.appName))\u{201D}")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if profileName.isEmpty {
                        Text("Add your name in Profile to be credited by name.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach(site.submissionProblems, id: \.self) { problem in
                    Label(problem.message, systemImage: "exclamationmark.circle")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
                let duplicates = site.isPublished ? [] : site.possibleDuplicates(in: registry)
                if !duplicates.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Label("Already listed nearby?", systemImage: "info.circle").font(.footnote.weight(.semibold))
                        ForEach(duplicates.prefix(3)) { listed in
                            Text("\(listed.name), \(listed.placeDescription())").font(.footnote)
                        }
                        Text("If it's the same site, you can choose it when you log a dive instead.")
                            .font(.footnote)
                    }
                    .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Public dive sites")
        } footer: {
            Text(footer)
        }
    }

    @ViewBuilder
    private func status(_ submission: SiteSubmission) -> some View {
        HStack {
            Text("Status")
            Spacer()
            SubmissionBadge(submission: submission, needsInfo: !site.canSubmit)
        }
        switch submission.status {
        case .pending:
            Text("The \(Brand.appName) team reviews every site before it's published. You can keep editing it until then.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        case .approved:
            Text("Published. Every diver can find this site. Changes you make here stay on your copy.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        case .rejected:
            if let note = submission.review?.note, !note.isEmpty {
                Text("Note from the team: \(note)").font(.footnote)
            }
            Button("Resubmit with My Changes") { site.resubmit() }
                .disabled(!site.canSubmit)
        }
    }

    private var footer: String {
        if site.submission == nil {
            String(localized: "Off: only you see this site. On: the \(Brand.appName) team reviews it, then adds it to the public list with your name or as \(SiteCredit.article(before: Brand.appName)) \(Brand.appName) user, as you choose. You'll need a pin, the state or area, the kind of dive, how to get there and a short description.")
        } else {
            String(localized: "Your pin, place, kind of dive, details, photos and videos are sent. Your dives are not.")
        }
    }

    // MARK: Bindings

    private enum CreditChoice: Hashable { case name, anonymous }

    private var chosenCredit: SiteCredit {
        switch site.submission?.credit {
        case .anonymous: .anonymous
        case .name: profileName.isEmpty ? .anonymous : .name(profileName)
        case nil: profileName.isEmpty ? .anonymous : .name(profileName)
        }
    }

    private var submitted: Binding<Bool> {
        Binding(
            get: { site.submission != nil },
            set: { site.setSubmitted($0, credit: chosenCredit) }
        )
    }

    private var credit: Binding<CreditChoice> {
        Binding(
            get: {
                if case .name = site.submission?.credit { return .name }
                return .anonymous
            },
            set: { choice in
                site.setSubmitted(true, credit: choice == .name && !profileName.isEmpty ? .name(profileName) : .anonymous)
            }
        )
    }
}
