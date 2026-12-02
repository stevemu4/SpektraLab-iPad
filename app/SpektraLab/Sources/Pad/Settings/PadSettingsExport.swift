#if os(iOS) && !targetEnvironment(macCatalyst)
import SwiftUI

struct PadSettingsExport: View {
    @Environment(ExportRecipeStore.self) private var recipes
    @Environment(AppSettings.self) private var settings
    @State private var editing: ExportRecipe?

    var body: some View {
        Form { rows }
            .sheet(item: $editing) { recipe in
                PadRecipeEditor(original: recipe)
                    .appColorScheme()
            }
    }

    @ViewBuilder private var rows: some View {
        Section {
            Picker(L("Default recipe"), selection: Binding(
                get: { recipes.saved(as: settings.recipe)?.id },
                set: { id in if let id, let recipe = recipes.recipe(id) { settings.recipe = recipe } }
            )) {
                if recipes.saved(as: settings.recipe) == nil { Text(L("Custom")).tag(nil as UUID?) }
                ForEach(recipes.recipes) { Text(verbatim: $0.name).tag(Optional($0.id)) }
            }
        }
        Section(L("Recipes")) {
            ForEach(recipes.recipes) { recipe in
                Button { editing = recipe } label: {
                    LabeledContent {
                        Image(systemName: "chevron.forward").font(.footnote).foregroundStyle(.secondary)
                    } label: {
                        Text(verbatim: recipe.name)
                        Text(RecipeWords.makes(recipe))
                    }
                }
                .tint(.primary)
            }
            Button(L("New Recipe")) { editing = recipes.add(settings.recipe, named: "") }
                .padSettingsPrimary()
        }
    }
}

private struct PadRecipeEditor: View {
    let original: ExportRecipe
    @Environment(ExportRecipeStore.self) private var recipes
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var edge: String
    @State private var confirmingDelete = false
    @FocusState private var edgeFocused: Bool

    init(original: ExportRecipe) {
        self.original = original
        _name = State(initialValue: original.title ?? "")
        _edge = State(initialValue: String(Self.edge(of: original.size)))
    }

    private var draft: Binding<ExportRecipe> {
        Binding(get: { recipes.recipe(original.id) ?? original }, set: {
            recipes.update(original.id, with: $0)
            followDefault()
        })
    }

    private func followDefault() {
        if settings.recipe.id == original.id, let saved = recipes.recipe(original.id) { settings.recipe = saved }
    }

    private static func edge(of size: ExportRecipe.Size) -> Int {
        switch size {
        case .longEdge(let n), .shortEdge(let n): n
        default: 2048
        }
    }

    private func commitEdge() {
        guard let n = Int(edge) else { edge = String(Self.edge(of: draft.wrappedValue.size)); return }
        let length = max(ExportSizePage.smallestEdge, n)
        switch draft.wrappedValue.size {
        case .longEdge: draft.size.wrappedValue = .longEdge(length)
        case .shortEdge: draft.size.wrappedValue = .shortEdge(length)
        default: return
        }
        edge = String(length)
    }

    var body: some View {
        let r = draft.wrappedValue
        NavigationStack {
            Form {
                Section {
                    TextField(L("Recipe name"), text: $name, prompt: Text(r.builtName))
                    Picker(L("Format"), selection: draft.format) {
                        ForEach(ExportRecipe.Format.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    size(r)
                    Picker(L("Colour"), selection: draft.colour) {
                        ForEach(ExportRecipe.Colour.allCases, id: \.self) { Text(verbatim: $0.fullName).tag($0) }
                    }
                    if r.format.takesQuality {
                        Stepper(value: draft.quality, in: 1...100) {
                            LabeledContent(L("Quality"), value: String(r.quality))
                        }
                    } else {
                        LabeledContent(L("Quality"), value: L("\(r.format.bitDepth)-bit, lossless"))
                    }
                    Picker(L("Save to"), selection: draft.destination) {
                        ForEach(ExportRecipe.Destination.allCases, id: \.self) { Text($0.shownTitle).tag($0) }
                    }
                } footer: {
                    if r.mayBand { Text(L("In 8 bits ProPhoto can band in smooth tones")) }
                }
                Section(L("Naming")) {
                    ForEach(r.naming.order) { token in
                        Toggle(token.title, isOn: Binding(get: { draft.wrappedValue.naming.isOn(token) }, set: { value in
                            if draft.wrappedValue.naming.isOn(token) != value { draft.wrappedValue.naming.toggle(token) }
                        }))
                    }
                    Picker(L("Separator"), selection: draft.naming.separator) {
                        ForEach(ExportRecipe.Naming.separators, id: \.self) { Text($0 == " " ? L("Space") : $0).tag($0) }
                    }
                    Text(r.fileName(MacSettingsRecipes.sampleContext)).font(.footnote).foregroundStyle(.secondary)
                }
                if let problem = recipes.problem { Text(problem).foregroundStyle(.red) }
                Section {
                    Button(L("Delete Recipe"), role: .destructive) { confirmingDelete = true }
                        .disabled(!recipes.canRemove)
                }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden)
            .background { AuroraBackground().ignoresSafeArea() }
            .navigationTitle(L("Recipe"))
            .toolbar { ToolbarItem(placement: .confirmationAction) { PadSettingsDone { dismiss() } } }
        }
        .onChange(of: edgeFocused) { _, focused in if !focused { commitEdge() } }
        .onDisappear {
            guard recipes.recipe(original.id) != nil else { return }
            commitEdge()
            recipes.rename(original.id, to: name)
            followDefault()
        }
        .confirmationDialog(L("Delete Recipe"), isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button(L("Delete"), role: .destructive) {
                guard recipes.remove(original.id) else { return }
                if settings.recipe.id == original.id, let first = recipes.recipes.first { settings.recipe = first }
                dismiss()
            }
        } message: { Text(L("Frames already exported keep their files.")) }
    }

    @ViewBuilder private func size(_ r: ExportRecipe) -> some View {
        let n = Int(edge).map { max(ExportSizePage.smallestEdge, $0) } ?? Self.edge(of: r.size)
        let isEdge = r.size == .longEdge(Self.edge(of: r.size)) || r.size == .shortEdge(Self.edge(of: r.size))
        Picker(L("Size"), selection: draft.size) {
            Text(L("Full size")).tag(ExportRecipe.Size.full)
            if r.size == .preview { Text(L("Preview")).tag(ExportRecipe.Size.preview) }
            if case .megapixels(let mp) = r.size, mp != ExportRecipe.twelveMegapixels {
                Text(r.size.shownTitle).tag(r.size)
            }
            Text("12 MP").tag(ExportRecipe.Size.megapixels(ExportRecipe.twelveMegapixels))
            Text(L("Long edge")).tag(ExportRecipe.Size.longEdge(isEdge ? Self.edge(of: r.size) : n))
            Text(L("Short edge")).tag(ExportRecipe.Size.shortEdge(isEdge ? Self.edge(of: r.size) : n))
        }
        if isEdge {
            LabeledContent(L("Pixels")) {
                TextField(L("Pixels"), text: $edge)
                    .keyboardType(.numberPad).multilineTextAlignment(.trailing).focused($edgeFocused)
                    .onSubmit { commitEdge() }
            }
        }
    }
}
#endif
