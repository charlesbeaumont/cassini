// Uploading a recipe to C1–C7 from the Recipes page: choose, confirm in a small window, done. Undo puts back what was there.
import FujiKit
import Foundation
import Observation

@MainActor
@Observable
final class SlotController {
    enum Phase: Equatable {
        case idle
        case confirming(Int)
        case uploading(Int)
        /// `problems` is what the camera did differently, if anything.
        case done(Int, problems: [String])
        case undone(Int, problems: [String])
        case failed(String)
    }

    private(set) var phase = Phase.idle
    /// The slot as it was before the last upload, and what replaced it. Kept until the next upload or until Cassini quits.
    private var last: (before: SlotSnapshot, content: CameraRecipe)?

    var isBusy: Bool { if case .uploading = phase { true } else { false } }
    var canUndo: Bool {
        switch phase {
        case .done, .failed: last != nil
        default: false
        }
    }

    func ask(_ slot: Int) { if !isBusy { phase = .confirming(slot) } }

    /// You moved on: the question or the message goes away.
    func dismiss() { if !isBusy { phase = .idle; last = nil } }

    /// The click that writes the recipe shown on the page.
    @discardableResult
    func confirm(session: DevelopSession) -> Task<Void, Never>? {
        guard case .confirming(let slot) = phase, let content = session.recipeEditor.content else { return nil }
        phase = .uploading(slot)
        return Task { @MainActor in
            switch await session.withSlots({ try await $0.put(.recipe(content), in: slot) }) {
            case .success(let r):
                last = (r.before, content)
                session.slotRead(r.after)
                // Changes made to this slot on the page are on the camera now.
                if content == session.recipeEditor.draft(slot: slot) { session.recipeEditor.forget("C\(slot)") }
                phase = .done(slot, problems: r.problems)
            case .failure(let e as SlotInterrupted):
                last = (e.before, content)
                phase = .failed("\(describe(e.cause)) C\(slot) may be half written. Connect the camera and upload again, or undo.")
            case .failure(let e):
                last = nil
                phase = .failed("Nothing was uploaded. \(describe(e))")
            }
        }
    }

    @discardableResult
    func undo(session: DevelopSession) -> Task<Void, Never>? {
        guard canUndo, let (before, content) = last else { return nil }
        let slot = before.slot
        phase = .uploading(slot)
        return Task { @MainActor in
            switch await session.withSlots({ try await $0.put(.saved(before), in: slot) }) {
            case .success(let r):
                last = nil
                session.slotRead(r.after)
                // Your changes to the slot are back on the page, unsaved as before.
                if session.recipeEditor.slot == slot { session.recipeEditor.keep(content, slot: slot) }
                phase = .undone(slot, problems: r.problems)
            case .failure(let e):
                phase = .failed("C\(slot) wasn't put back. \(describe((e as? SlotInterrupted)?.cause ?? e))")
            }
        }
    }
}
