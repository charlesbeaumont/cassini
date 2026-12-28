# Decisions

Why Cassini works the way it does. Read the ones about the part you're changing before you change it.

| ID | Decision | Status | Date | Scope |
|---|---|---|---|---|
| [0001](0001-render-on-the-camera.md) | Render on the camera, never imitate its colors | Accepted | 2026-12-02 | Rendering, previews |
| [0002](0002-usb-cable-only.md) | Connect by USB cable only | Accepted | 2026-12-02 | Camera connection, import |
| [0003](0003-one-camera-command-at-a-time.md) | Send the camera one command at a time | Accepted | 2026-12-25 | Camera connection, queue |
| [0004](0004-never-lose-a-photo.md) | Never lose or overwrite a photo | Accepted | 2026-12-25 | Import, files, Trash |
| [0005](0005-files-and-records.md) | Keep photos plain and records apart | Accepted | 2026-12-25 | Library, storage |
| [0006](0006-photos-keep-their-recipe.md) | Give each photo its own copy of the recipe | Accepted | 2026-12-25 | Recipes, records |
| [0007](0007-careful-camera-writes.md) | Write one slot at a time, and only when asked | Accepted | 2026-12-26 | Uploading recipes |
| [0008](0008-native-quiet-interface.md) | Keep the interface native and quiet | Accepted | 2026-12-26 | UI |
| [0009](0009-recipes-from-menus.md) | Edit recipes with menus, and call them recipes | Accepted | 2026-12-26 | Recipes page |
| [0010](0010-one-key-per-decision.md) | Work from the keyboard, compare by switching | Accepted | 2026-12-27 | Photo view |
| [0011](0011-private-by-design.md) | Keep people's photos and data private | Accepted | 2026-12-03 | Privacy, repository |
| [0012](0012-pin-and-read-fujikit.md) | Pin FujiKit and read every update | Accepted | 2026-12-27 | Dependencies, releases |
| [0013](0013-signed-on-one-mac.md) | Sign releases on the maintainer's Mac | Accepted | 2026-12-28 | Releases, repository |

## How this works

- One decision per file, one screen long, named `NNNN-short-title.md`. Start from [template.md](template.md).
- Record a decision when it's hard to undo, when it rules something out, or when someone would otherwise ask why.
  Plans, bugs and small choices don't belong here.
- Add it in the same commit as the change, with a row in the table.
- Don't rewrite an accepted decision into a different one. Write a new one and mark the old one `Superseded by ADR-NNNN`.
- Status is Proposed, Accepted, Superseded by ADR-NNNN, or Deprecated.
