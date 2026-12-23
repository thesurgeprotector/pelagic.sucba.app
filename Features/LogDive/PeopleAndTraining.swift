import SwiftUI
import PelagicKit

// MARK: - People

struct PeopleFields: View {
    @Binding var people: DivePeople
    let past: PastPeople
    /// Where the dive was, so map results for the center start nearby.
    var near: Coordinate? = nil
    @Environment(AppEnvironment.self) private var env
    @State private var pickingCenter = false

    var body: some View {
        NameMenuRow(
            title: "Buddies",
            choices: past.buddies,
            selection: $people.buddies,
            multiple: true,
            addTitle: "Add New Buddy…",
            placeholder: "Buddy's name",
            emptyText: "Buddies you dive with show up here. Friends join this list once you add them."
        )
        if past.guides.isEmpty {
            TextField("Guide or instructor", text: guideName)
        } else {
            NameMenuRow(
                title: "Guide or instructor",
                choices: past.guides.map(\.name),
                selection: Binding(
                    get: { people.guide.isEmpty ? [] : [people.guide] },
                    set: { guideName.wrappedValue = $0.last ?? "" }
                ),
                multiple: false,
                addTitle: "Other…",
                placeholder: "Guide or instructor's name",
                emptyText: ""
            )
        }
        if !people.guide.trimmingCharacters(in: .whitespaces).isEmpty {
            Picker("Role", selection: role) {
                Text("Guide").tag(DivePeople.GuideRole.guide)
                Text("Instructor").tag(DivePeople.GuideRole.instructor)
            }
            .pickerStyle(.segmented)
            if people.guideRole == .instructor {
                certificationRow
            }
            // Picked from My Shops and Dive Centers first, else the map,
            // else as typed (Serge, 2026-12-23).
            HStack(spacing: 10) {
                Button {
                    pickingCenter = true
                } label: {
                    LabeledContent("Dive center") {
                        Text(people.guideCenter ?? String(localized: "Choose"))
                            .foregroundStyle(people.guideCenter == nil ? .secondary : .primary)
                            .lineLimit(1)
                    }
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.primary)
                if people.guideCenter != nil {
                    Button("Clear", systemImage: "xmark.circle.fill") { people.guideCenter = nil }
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.secondary)
                        .buttonStyle(.borderless)
                }
            }
            .sheet(isPresented: $pickingCenter) {
                ShopSearchSheet(savedShops: env.diver.profile.shops, title: "Dive Center",
                                prompt: "Search your dive centers or the map", near: near) {
                    people.guideCenter = $0.name
                }
            }
            Picker("Agency", selection: $people.guideAgency) {
                Text("None").tag(TrainingAgency?.none)
                ForEach(TrainingAgency.allCases, id: \.self) { agency in
                    Text(agency == .other ? String(localized: "Other") : agency.shortName).tag(Optional(agency))
                }
            }
            // Labelled, so a filled-in number still says what it is.
            LabeledContent(numberTitle) {
                TextField(numberTitle, text: optional(\.guideNumber), prompt: Text("Number"))
                    .multilineTextAlignment(.trailing)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
            }
        }
    }

    /// Older dives have no role: they count as guided.
    private var role: Binding<DivePeople.GuideRole> {
        Binding(get: { people.guideRole ?? .guide }, set: { people.guideRole = $0 })
    }

    /// The certification in the diver's profile this instructor taught
    /// (Serge, 2026-12-23).
    @ViewBuilder
    private var certificationRow: some View {
        let cards = env.diver.profile.certifications
        if cards.isEmpty {
            LabeledContent("Certification") {
                Text("Add one in your profile").foregroundStyle(.secondary)
            }
        } else {
            Picker("Certification", selection: $people.certificationID) {
                Text("None").tag(UUID?.none)
                ForEach(cards) { card in
                    Text(card.course.displayName).tag(Optional(card.id))
                }
            }
        }
    }

    private var numberTitle: LocalizedStringKey {
        if let agency = people.guideAgency, agency != .other {
            return "\(agency.shortName) instructor number"
        }
        return "Instructor number"
    }

    /// Typing or picking a guide fills their center, agency and number from past dives.
    private var guideName: Binding<String> {
        Binding(get: { people.guide }, set: { people.setGuide($0, from: past) })
    }

    private func optional(_ keyPath: WritableKeyPath<DivePeople, String?>) -> Binding<String> {
        Binding(
            get: { people[keyPath: keyPath] ?? "" },
            set: { people[keyPath: keyPath] = $0.isEmpty ? nil : $0 }
        )
    }
}

/// A row that opens a pop-up list of names, with a way to add a new one.
struct NameMenuRow: View {
    let title: LocalizedStringKey
    let choices: [String]
    @Binding var selection: [String]
    let multiple: Bool
    let addTitle: LocalizedStringKey
    let placeholder: LocalizedStringKey
    let emptyText: LocalizedStringKey
    @State private var open = false

    var body: some View {
        Button {
            open = true
        } label: {
            LabeledContent(title) {
                Text(summary)
                    .foregroundStyle(selection.isEmpty ? .secondary : .primary)
                    .lineLimit(1)
            }
        }
        .foregroundStyle(.primary)
        .sheet(isPresented: $open) {
            NameListSheet(title: title, choices: choices, selection: $selection, multiple: multiple, addTitle: addTitle, placeholder: placeholder, emptyText: emptyText)
                .presentationDetents([.medium, .large])
        }
    }

    private var summary: String {
        switch selection.count {
        case 0: multiple ? String(localized: "Add") : String(localized: "None")
        case 1, 2: selection.joined(separator: ", ")
        default: String(localized: "\(selection.count) people")
        }
    }
}

struct NameListSheet: View {
    let title: LocalizedStringKey
    let choices: [String]
    @Binding var selection: [String]
    let multiple: Bool
    let addTitle: LocalizedStringKey
    let placeholder: LocalizedStringKey
    let emptyText: LocalizedStringKey
    @Environment(\.dismiss) private var dismiss
    @State private var adding = false
    @State private var typed = ""
    @FocusState private var typing: Bool

    private var allNames: [String] {
        var names = choices
        for name in selection where !names.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
            names.append(name)
        }
        return names
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if !multiple {
                        row(Text("None"), selected: selection.isEmpty) {
                            selection = []
                            dismiss()
                        }
                    }
                    if allNames.isEmpty {
                        Text(emptyText).foregroundStyle(.secondary)
                    }
                    ForEach(allNames, id: \.self) { name in
                        let selected = selection.contains(name)
                        row(Text(verbatim: name), selected: selected) {
                            if multiple {
                                if selected { selection.removeAll { $0 == name } } else { selection.append(name) }
                            } else {
                                selection = selected ? [] : [name]
                                dismiss()
                            }
                        }
                    }
                    Button {
                        adding = true
                        typing = true
                    } label: {
                        Label(addTitle, systemImage: "plus.circle")
                    }
                }
                if adding {
                    Section {
                        TextField(placeholder, text: $typed)
                            .focused($typing)
                            .textInputAutocapitalization(.words)
                            .submitLabel(.done)
                            .onSubmit(add)
                        Button("Add", action: add)
                            .disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private func row(_ label: Text, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                label.foregroundStyle(.primary)
                Spacer()
                if selected { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func add() {
        let trimmed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let existing = allNames.first { $0.caseInsensitiveCompare(trimmed) == .orderedSame } ?? trimmed
        if multiple {
            if !selection.contains(existing) { selection.append(existing) }
        } else {
            selection = [existing]
        }
        typed = ""
        adding = false
        if !multiple { dismiss() }
    }
}

// MARK: - Training course

/// Shown when the dive type includes Training: the agency, then the course.
struct CoursePicker: View {
    @Binding var course: TrainingCourse?
    @State private var open = false

    var body: some View {
        Button {
            open = true
        } label: {
            LabeledContent("Course") {
                Text(course?.displayName ?? String(localized: "Choose"))
                    .foregroundStyle(course == nil ? .secondary : .primary)
                    .lineLimit(1)
            }
        }
        .foregroundStyle(.primary)
        .sheet(isPresented: $open) {
            CourseListSheet(course: $course)
        }
    }
}

struct CourseListSheet: View {
    @Binding var course: TrainingCourse?
    @Environment(\.dismiss) private var dismiss
    @State private var agency: TrainingAgency = .padi
    @State private var agencyName = ""
    @State private var typing = false
    @State private var typed = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Agency", selection: $agency) {
                        ForEach(TrainingAgency.allCases, id: \.self) { agency in
                            Text(agency == .other ? String(localized: "Other") : agency.shortName).tag(agency)
                        }
                    }
                    .pickerStyle(.segmented)
                    if agency == .other {
                        TextField("Agency name (NAUI, SDI, BSAC…)", text: $agencyName)
                    }
                }
                ForEach(CourseCatalog.groups(for: agency), id: \.title) { group in
                    Section(group.title) {
                        ForEach(group.courses, id: \.self) { name in
                            let selected = course?.agency == agency && course?.name == name
                            Button {
                                choose(name)
                            } label: {
                                HStack {
                                    Text(name).foregroundStyle(.primary)
                                    Spacer()
                                    if selected { Image(systemName: "checkmark").foregroundStyle(.tint) }
                                }
                            }
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                }
                Section {
                    Button {
                        typing = true
                        focused = true
                    } label: {
                        Label("Other course…", systemImage: "plus.circle")
                    }
                    if typing || agency == .other {
                        TextField("Course name", text: $typed)
                            .focused($focused)
                            .submitLabel(.done)
                            .onSubmit { choose(typed) }
                        Button("Use This Course") { choose(typed) }
                            .disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .navigationTitle("Training Course")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                if course != nil {
                    ToolbarItem(placement: .destructiveAction) {
                        Button("Clear") {
                            course = nil
                            dismiss()
                        }
                    }
                }
            }
            .onAppear {
                if let course {
                    agency = course.agency
                    agencyName = course.agencyName ?? ""
                    if !CourseCatalog.courses(for: course.agency).contains(course.name) {
                        typed = course.name
                        typing = true
                    }
                }
            }
        }
    }

    private func choose(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let typedAgency = agencyName.trimmingCharacters(in: .whitespacesAndNewlines)
        course = TrainingCourse(agency: agency, agencyName: agency == .other && !typedAgency.isEmpty ? typedAgency : nil, name: trimmed)
        dismiss()
    }
}

// MARK: - Previews

#Preview("People") {
    @Previewable @State var people = SampleDives.morningReef.people
    Form { PeopleFields(people: $people, past: PastPeople(dives: SampleDives.all)) }
        .environment(AppEnvironment.preview())
}

#Preview("People, first dive, dark") {
    @Previewable @State var people = DivePeople()
    Form { PeopleFields(people: $people, past: PastPeople(dives: [])) }
        .environment(AppEnvironment.preview())
        .preferredColorScheme(.dark)
}

#Preview("Buddy list") {
    @Previewable @State var buddies = ["Alex (sample)"]
    NameListSheet(title: "Buddies", choices: ["Alex (sample)", "Jo (sample)"], selection: $buddies, multiple: true, addTitle: "Add New Buddy…", placeholder: "Buddy's name", emptyText: "")
}

#Preview("Course") {
    @Previewable @State var course: TrainingCourse? = TrainingCourse(agency: .padi, name: "Deep Diver")
    Form { CoursePicker(course: $course) }
}

#Preview("Course list, dark") {
    @Previewable @State var course: TrainingCourse? = nil
    CourseListSheet(course: $course)
        .preferredColorScheme(.dark)
}
