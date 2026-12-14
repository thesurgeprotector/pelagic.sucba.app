import SwiftUI
import PelagicKit

/// Add or edit one certification card.
struct CertificationEditor: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    let original: Certification?

    @State private var agency: TrainingAgency = .padi
    @State private var agencyName = ""
    @State private var course = ""
    @State private var typingCourse = false
    @State private var number = ""
    @State private var hasDate = false
    @State private var issuedOn = Date.now
    @State private var expires = false
    @State private var expiresOn = Calendar.current.date(byAdding: .year, value: 2, to: .now) ?? .now
    @State private var confirmingDelete = false

    init(editing certification: Certification? = nil) {
        original = certification
    }

    private var courses: [CourseCatalog.Group] { CourseCatalog.groups(for: agency) }
    private var canSave: Bool {
        !course.trimmingCharacters(in: .whitespaces).isEmpty
            && (agency != .other || !agencyName.trimmingCharacters(in: .whitespaces).isEmpty)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Agency") {
                    Picker("Agency", selection: $agency) {
                        ForEach(TrainingAgency.allCases, id: \.self) { agency in
                            Text(agency == .other ? String(localized: "Other…") : agency.shortName).tag(agency)
                        }
                    }
                    .pickerStyle(.segmented)
                    if agency == .other {
                        TextField("Agency name (e.g. NAUI)", text: $agencyName)
                    }
                }
                Section("Certification") {
                    if courses.isEmpty || typingCourse {
                        TextField("Certification name", text: $course)
                        if !courses.isEmpty {
                            Button("Pick from the list") { typingCourse = false; course = "" }
                        }
                    } else {
                        Picker("Certification", selection: $course) {
                            Text("Choose…").tag("")
                            ForEach(courses, id: \.title) { group in
                                Section(group.title) {
                                    ForEach(group.courses, id: \.self) { Text($0).tag($0) }
                                }
                            }
                        }
                        .pickerStyle(.navigationLink)
                        Button("Not listed? Type it") { typingCourse = true }
                    }
                }
                Section("Card") {
                    TextField("Certification number", text: $number)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    Toggle("Issue date", isOn: $hasDate.animation())
                    if hasDate {
                        DatePicker("Issued", selection: $issuedOn, in: ...Date.now, displayedComponents: .date)
                    }
                }
                Section {
                    Toggle("Expires", isOn: $expires.animation())
                    if expires {
                        DatePicker("Expires on", selection: $expiresOn, displayedComponents: .date)
                    }
                } footer: {
                    Text("For cards that need renewing, like first aid, oxygen provider or instructor ratings. You'll get a reminder before it runs out.")
                }
                if original != nil {
                    Section {
                        Button("Delete Certification", role: .destructive) { confirmingDelete = true }
                    }
                }
            }
            .navigationTitle(original == nil ? "Add Certification" : "Edit Certification")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(!canSave) }
            }
            .confirmationDialog("Delete this certification?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let original { env.diver.deleteCertification(id: original.id) }
                    dismiss()
                }
            }
            .onAppear(perform: fill)
            .onChange(of: agency) { _, newAgency in
                if !CourseCatalog.courses(for: newAgency).contains(course) && !typingCourse { course = "" }
            }
        }
    }

    private func fill() {
        guard let original else { return }
        agency = original.course.agency
        agencyName = original.course.agencyName ?? ""
        course = original.course.name
        typingCourse = !CourseCatalog.courses(for: agency).contains(course)
        number = original.number
        hasDate = original.issuedOn != nil
        issuedOn = original.issuedOn ?? .now
        expires = original.expiresOn != nil
        if let date = original.expiresOn { expiresOn = date }
    }

    private func save() {
        let trimmedAgency = agencyName.trimmingCharacters(in: .whitespaces)
        let certification = Certification(
            id: original?.id ?? UUID(),
            course: TrainingCourse(agency: agency, agencyName: agency == .other ? trimmedAgency : nil, name: course.trimmingCharacters(in: .whitespaces)),
            number: number.trimmingCharacters(in: .whitespaces),
            issuedOn: hasDate ? issuedOn : nil,
            expiresOn: expires ? expiresOn : nil
        )
        env.diver.upsert(certification)
        GearReminderScheduler.reschedule(env: env)
        if expires { Task { await GearReminderScheduler.requestPermission() } }
        dismiss()
    }
}

#Preview("Add certification") {
    CertificationEditor().environment(AppEnvironment.preview())
}

#Preview("Edit certification, dark") {
    CertificationEditor(editing: SampleDives.diver.certifications[1]).environment(AppEnvironment.preview()).preferredColorScheme(.dark)
}
