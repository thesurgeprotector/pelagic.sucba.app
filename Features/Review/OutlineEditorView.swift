import SwiftUI
import MapKit
import PelagicKit

/// One dive site's outline on satellite: approve it, drag its points, tap
/// out a new one or draw it by hand. Shapes and undo are in PelagicKit
/// (`OutlineShape`, `OutlineEdit`).
struct OutlineEditorView: View {
    let site: RegistrySite
    /// "3 of 55".
    let position: String
    let previous: (() -> Void)?
    let next: (() -> Void)?
    let close: () -> Void

    enum Tool: Hashable { case adjust, tap, draw }

    @Environment(AppEnvironment.self) private var env
    @State private var edit = OutlineEdit(original: OutlineShape())
    @State private var note = ""
    @State private var savedNote = ""
    @State private var start: OutlineShape?
    @State private var tool = Tool.adjust
    /// Corners tapped so far for a new shape.
    @State private var tapped: [Coordinate] = []
    @State private var selected: OutlineShape.PointID?
    /// A new shape joins the others instead of replacing them.
    @State private var keepsOthers = false
    @State private var satellite = true
    @State private var problems: [OutlineShape.Problem] = []
    @State private var editingNote = false
    /// Where to go once unsaved changes are dealt with.
    @State private var leaving: Way?

    private enum Way { case back, previous, next }

    private var isUnsaved: Bool { (start != nil && !edit.shape.matches(start!)) || note != savedNote || !tapped.isEmpty }
    /// One or two corners tapped: not a shape yet, so there is nothing to save.
    private var isHalfTapped: Bool { !tapped.isEmpty && !canClose }
    private var canClose: Bool { OutlineShape.canClose(tapped) }

    var body: some View {
        VStack(spacing: 0) {
            OutlineCanvas(site: site, edit: $edit, tool: tool, tapped: $tapped, selected: $selected, satellite: satellite, finishedStroke: finish)
                .overlay(alignment: .top) { hint }
                .overlay(alignment: .topTrailing) {
                    Button(satellite ? "Map" : "Satellite", systemImage: satellite ? "map" : "globe.americas") { satellite.toggle() }
                        .labelStyle(.iconOnly)
                        .font(.title3)
                        .buttonStyle(.plain)
                        .frame(width: 44, height: 44)
                        .glassPill()
                        .padding(12)
                        .padding(.top, 44)
                }
            panel
        }
            .navigationTitle(site.name)
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden()
            // The site's name stays readable over dark water in light mode.
            .toolbarColorScheme(satellite ? .dark : nil, for: .navigationBar)
            .toolbar { bar }
            .onAppear(perform: load)
            .onChange(of: tool) { selected = nil; tapped = [] }
            .onChange(of: edit.shape) { _, shape in
                if let selected, shape[selected] == nil { self.selected = nil }
            }
            // Checked when the finger lifts, not on every move of a drag.
            .task(id: edit.shape) {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                problems = edit.isChanged ? edit.shape.problems : []
            }
            .confirmationDialog(isHalfTapped ? "A shape needs at least three points. Leave without it?" : "Save your changes to \(site.name)?", isPresented: Binding { leaving != nil } set: { if !$0 { leaving = nil } }, titleVisibility: .visible, presenting: leaving) { way in
                if !isHalfTapped { Button("Save") { if save() { go(way) } } }
                Button(isHalfTapped ? "Leave" : "Don't Save", role: .destructive) { go(way) }
            }
            .alert("Note", isPresented: $editingNote) {
                TextField("Anything to know about this outline", text: $note)
                Button("Done") {}
            } message: {
                Text("Sent along with the outline.")
            }
    }

    // MARK: Bars

    @ToolbarContentBuilder
    private var bar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("Back", systemImage: "chevron.left") { leave(.back) }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button("Previous Site", systemImage: "chevron.up") { leave(.previous) }.disabled(previous == nil)
            Button("Next Site", systemImage: "chevron.down") { leave(.next) }.disabled(next == nil)
        }
    }

    private var hint: some View {
        Text(hintText)
            .font(.footnote.weight(.medium))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(8)
            .allowsHitTesting(false)
    }

    private var hintText: LocalizedStringKey {
        switch tool {
        case .adjust where edit.shape.isEmpty: "This site is a pin. If it's right, go on; or add an outline with Tap Points or Draw."
        case .adjust: "Drag a point to move it, or a small dot to add one. Zoom in if you don't see any."
        case .tap where !canClose: "Tap the corners in order, all the way around."
        case .tap: "Keep tapping corners, then choose Close Shape."
        case .draw: "Draw around the site in one stroke. To move the map, switch to Adjust."
        }
    }

    private var panel: some View {
        VStack(spacing: 12) {
            if problems.contains(.tooFewPoints) {
                Label("A shape needs three separate points. Drag them apart, or undo.", systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            } else if problems.contains(.crossesItself) {
                Label("The line crosses itself. Undo, or drag the points apart.", systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
            if let error = env.outlines.saveError {
                Label(error, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange)
            }
            Picker("Tool", selection: $tool) {
                Text("Adjust").tag(Tool.adjust)
                Text("Tap Points").tag(Tool.tap)
                Text("Draw").tag(Tool.draw)
            }
            .pickerStyle(.segmented)
            HStack(spacing: 20) {
                Button("Undo", systemImage: "arrow.uturn.backward", action: undo).disabled(!edit.canUndo && tapped.isEmpty)
                Button("Redo", systemImage: "arrow.uturn.forward") { edit.redo() }.disabled(!edit.canRedo || !tapped.isEmpty)
                if let selected {
                    Button("Delete Point", systemImage: "trash", role: .destructive) { edit.change { $0.remove(selected) } }.tint(.red)
                }
                Spacer()
                if canClose {
                    Button("Close Shape", action: closeTapped).font(.subheadline.weight(.semibold))
                } else {
                    Text(position).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                }
                more
            }
            .labelStyle(.iconOnly)
            .font(.title3)
            mainButton
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.bar)
    }

    private var more: some View {
        Menu("More", systemImage: "ellipsis.circle") {
            Button(note.isEmpty ? "Add a Note" : "Edit Note", systemImage: "note.text") { editingNote = true }
            if !edit.shape.isEmpty {
                Toggle("Keep Other Shapes When Drawing", systemImage: "square.on.square.dashed", isOn: $keepsOthers)
            }
            if let selected, edit.shape.rings.count > 1 {
                Button("Delete This Shape", systemImage: "trash", role: .destructive) { edit.change { $0.removeRing(selected.ring) } }
            }
            if edit.isChanged {
                Button("Back to the Current Outline", systemImage: "arrow.counterclockwise") { edit.change { $0 = edit.original } }
            }
            if !edit.shape.isEmpty {
                Button("Remove the Outline", systemImage: "circle.slash", role: .destructive) { edit.change { $0 = OutlineShape() } }
            }
        }
    }

    private var mainButton: some View {
        Button {
            if save() { go(next == nil ? .back : .next) }
        } label: {
            Text(mainTitle).font(.headline).frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(isHalfTapped)
    }

    private var mainTitle: LocalizedStringKey {
        let last = next == nil
        if edit.isChanged || canClose {
            return edit.shape.isEmpty && !canClose ? (last ? "Save Without an Outline" : "Save Without an Outline & Next") : (last ? "Save" : "Save & Next")
        }
        return last ? "Looks Right" : "Looks Right, Next"
    }

    // MARK: Actions

    private func load() {
        guard start == nil else { return }
        edit = env.outlines.edit(for: site)
        start = edit.shape
        if env.outlines.status(of: site).isChecked { note = env.outlines.decisions[site.id]?.note ?? "" }
        savedNote = note
    }

    private func undo() {
        if tapped.isEmpty { edit.undo() } else { tapped.removeLast() }
    }

    private func closeTapped() {
        edit.change { $0.add(tapped, keepingOthers: keepsOthers) }
        tapped = []
        tool = .adjust
    }

    private func finish(stroke: [Coordinate], toleranceMeters: Double) {
        guard let ring = OutlineShape.ring(fromStroke: stroke, toleranceMeters: toleranceMeters) else { return }
        edit.change { $0.add(ring, keepingOthers: keepsOthers) }
        tool = .adjust
    }

    private func save() -> Bool {
        if canClose { closeTapped() }
        guard !edit.shape.problems.contains(.tooFewPoints) else {
            problems = edit.shape.problems
            return false
        }
        env.outlines.save(OutlineDecision(site: site, shape: edit.shape, note: note))
        return env.outlines.saveError == nil
    }

    private func leave(_ way: Way) {
        if isUnsaved { leaving = way } else { go(way) }
    }

    private func go(_ way: Way) {
        switch way {
        case .back: close()
        case .previous: previous?()
        case .next: next?()
        }
    }
}

#Preview("Outline") {
    let site = DiveSiteRegistry.bundled.sites.first { $0.name == "Lama Shoals" }!
    NavigationStack { OutlineEditorView(site: site, position: "3 of 55", previous: {}, next: {}, close: {}) }
        .environment(AppEnvironment.preview())
}

#Preview("No outline, dark") {
    let site = DiveSiteRegistry.bundled.sites.first { $0.outline == nil }!
    NavigationStack { OutlineEditorView(site: site, position: "1 of 140", previous: nil, next: {}, close: {}) }
        .environment(AppEnvironment.preview())
        .preferredColorScheme(.dark)
}
