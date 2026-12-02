#if os(iOS) && !targetEnvironment(macCatalyst)
import SwiftUI

struct PadExportOptions: View {
    @Binding var recipe: ExportRecipe
    let sampleName: String
    @Environment(ExportRecipeStore.self) private var store
    @State private var naming: NameAction?
    @State private var name = ""
    private enum NameAction { case create, rename }

    var body: some View {
        Form {
            Section(L("Recipe")) {
                Picker(L("Recipe"), selection: Binding(get: { store.saved(as: recipe)?.id }, set: { id in
                    if let id, let saved = store.recipe(id) { recipe = ExportRecipe.opening(saved) }
                })) {
                    if store.saved(as: recipe) == nil { Text(L("Custom")).tag(Optional<ExportRecipe.ID>.none) }
                    ForEach(store.recipes) { saved in Text(saved.name).tag(Optional(saved.id)) }
                }.pickerStyle(.menu)
                Menu(L("Manage recipes")) {
                    Button(L("New Recipe")) { name = ""; naming = .create }
                    if let saved = store.recipe(recipe.id) {
                        Button(L("Rename Recipe")) { name = saved.title ?? ""; naming = .rename }
                        Button(L("Save changes")) { store.update(saved.id, with: recipe) }.disabled(saved.sameSettings(as: recipe))
                        Button(L("Delete"), role: .destructive) {
                            if store.remove(saved.id), let next = store.recipes.first { recipe = ExportRecipe.opening(next) }
                        }.disabled(!store.canRemove)
                    }
                }
                if let issue = store.problem { Text(issue).font(.footnote).foregroundStyle(Theme.danger) }
            }
            Section(L("Naming")) {
                ForEach(recipe.naming.order) { token in
                    Toggle(token.title, isOn: Binding(get: { recipe.naming.isOn(token) }, set: { on in
                        if on != recipe.naming.isOn(token) { recipe.naming.toggle(token) }
                    }))
                    .disabled(recipe.naming.isOn(token) && recipe.naming.chosen.count == 1)
                    .accessibilityIdentifier("export.naming.\(token.rawValue)")
                }
                .onMove { offsets, target in
                    guard let from = offsets.first else { return }
                    let token = recipe.naming.order[from]
                    let index = target > from ? target - 1 : target
                    recipe.naming.shift(token, by: index - from)
                }
                Picker(L("Separator"), selection: $recipe.naming.separator) {
                    ForEach(ExportRecipe.Naming.separators, id: \.self) { separator in
                        Text(separator == " " ? L("Space") : separator).tag(separator)
                    }
                }.pickerStyle(.segmented)
            }
            Section(L("File name")) { Text(sampleName).textSelection(.enabled).accessibilityIdentifier("export.naming.sample") }
        }
        .formStyle(.grouped).scrollContentBackground(.hidden).background(Theme.panel)
        .navigationTitle(L("More export options")).navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { EditButton() } }
        .alert(naming == .create ? L("New Recipe") : L("Rename Recipe"), isPresented: Binding(
            get: { naming != nil }, set: { if !$0 { naming = nil } }
        )) {
            TextField(L("Name"), text: $name)
            Button(L("Cancel"), role: .cancel) {}
            Button(L("Save")) {
                if naming == .create { recipe = store.add(recipe, named: name) }
                else { store.rename(recipe.id, to: name); recipe.title = store.recipe(recipe.id)?.title }
            }
        }
    }
}
#endif
