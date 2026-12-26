// The Recipes page: choose a recipe on the camera or one of your own, change its settings, save it. Changes stay with
// each recipe until you save or revert them, so looking at another one in between loses nothing.
import FujiKit
import Foundation
import Observation

@MainActor
@Observable
final class RecipeEditor {
    /// The page is open instead of the photos.
    var isShown = false
    /// The chosen recipe (`Look.id`).
    var selection: String? { didSet { if selection != oldValue { session.slots.dismiss() } } }
    /// Changed and not saved yet, by `Look.id`.
    private var drafts: [String: CameraRecipe] = [:]
    /// New recipes that haven't been saved once.
    private(set) var unsavedNew: [UUID] = []
    /// What the photo had that a recipe can't hold, for a recipe made from one.
    private(set) var leftOut: [String: [String]] = [:]

    @ObservationIgnored private unowned let session: DevelopSession
    init(_ session: DevelopSession) { self.session = session }

    // MARK: What's listed

    var onCamera: [Look] { session.cameraSlots.map(edited) }
    var mine: [Look] {
        session.savedRecipes.map { edited($0.look) }
            + unsavedNew.compactMap { id in drafts["R:\(id.uuidString)"].map { SavedRecipe(id: id, content: $0).look } }
    }

    private func edited(_ l: Look) -> Look {
        guard let d = drafts[l.id] else { return l }
        return Look(source: l.source, name: d.name, recipe: d.recipe, extras: d.extras)
    }

    // MARK: The chosen one

    var slot: Int? { if case .slot(let n) = Look.source(of: selection) { n } else { nil } }
    private var savedID: UUID? { if case .saved(let u) = Look.source(of: selection) { u } else { nil } }

    private func stored(_ id: String) -> CameraRecipe? {
        session.savedRecipes.first { $0.look.id == id }?.content ?? session.cameraSlots.first { $0.id == id }?.content
    }

    /// The chosen recipe with your changes. Nil when nothing is chosen, or the slot uses something Cassini can't read.
    var content: CameraRecipe? {
        get { selection.flatMap { drafts[$0] ?? stored($0) } }
        set {
            guard let selection, let newValue else { return }
            session.slots.dismiss()
            drafts[selection] = newValue == stored(selection) ? nil : newValue
        }
    }

    func draft(slot: Int) -> CameraRecipe? { drafts["C\(slot)"] }
    func isChanged(_ id: String) -> Bool { drafts[id].map { $0 != stored(id) } ?? false }
    var isChanged: Bool { selection.map(isChanged) ?? false }
    var hasUnsaved: Bool { drafts.keys.contains(where: isChanged) }
    func isNew(_ id: String) -> Bool { unsavedNew.contains { "R:\($0.uuidString)" == id } }
    var isNew: Bool { selection.map(isNew) ?? false }

    var canSave: Bool {
        guard isChanged, let content else { return false }
        return slot == nil && !content.name.trimmingCharacters(in: .whitespaces).isEmpty
    }

    // MARK: Steps

    /// Opens the page, at the photo's recipe the first time.
    func show() {
        let all = (onCamera + mine).map(\.id)
        if selection.map(all.contains) != true { selection = all.first { $0 == session.currentLook.id } ?? all.first }
        isShown = true
    }

    /// Opens the page at a photo's recipe.
    func show(_ look: Look) {
        if (onCamera + mine).contains(where: { $0.id == look.id }) { selection = look.id }
        show()
    }

    func new() { add(CameraRecipe(recipe: Recipe(name: "New Recipe", filmSim: .provia))) }

    /// A copy of the chosen recipe among your own.
    func duplicate() {
        guard var c = content else { return }
        if slot == nil { c.name += " 2" }
        add(c)
    }

    /// A new recipe from a photo's recipe and the changes made to it.
    func from(_ look: Look, _ adjustments: Adjustments) {
        guard var made = look.asRecipe(adjustments) else { return }
        if adjustments.hasOverrides { made.content.name += " 2" }
        add(made.content, leftOut: made.leftOut)
    }

    private func add(_ c: CameraRecipe, leftOut out: [String] = []) {
        let id = UUID(), key = "R:\(id.uuidString)"
        drafts[key] = c
        unsavedNew.append(id)
        if !out.isEmpty { leftOut[key] = out }
        selection = key
        isShown = true
    }

    /// Keeps one of your own recipes. C1–C7 are uploaded instead (SlotController).
    func save() {
        guard canSave, var c = content, let selection, let savedID else { return }
        c.name = c.name.trimmingCharacters(in: .whitespaces)
        guard session.store.save(SavedRecipe(id: savedID, content: c)) else { return }
        session.touched()
        forget(selection)
    }

    /// Opens a slot with a photo's changes to it, ready to upload.
    func update(slot: Int, from look: Look, _ adjustments: Adjustments) {
        guard let made = look.asRecipe(adjustments) else { return }
        selection = "C\(slot)"
        content = made.content
        leftOut["C\(slot)"] = made.leftOut.isEmpty ? nil : made.leftOut
        isShown = true
    }

    func keep(_ c: CameraRecipe, slot: Int) { drafts["C\(slot)"] = c }

    /// Back to what's saved; a new recipe goes away.
    func revert() {
        guard let selection else { return }
        let wasNew = isNew
        forget(selection)
        if wasNew { self.selection = nil; show() }
    }

    func delete() {
        guard let savedID, let selection else { return }
        if !isNew { session.deleteRecipe(savedID) }
        forget(selection)
        self.selection = nil
        show()
    }

    /// Nothing left to save for this one.
    func forget(_ id: String) {
        drafts[id] = nil
        leftOut[id] = nil
        unsavedNew.removeAll { "R:\($0.uuidString)" == id }
    }
}
