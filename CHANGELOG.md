# Changelog

All notable changes to Cassini. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and
versions follow [Semantic Versioning](https://semver.org/). `make publish` uses the section for a version as that
GitHub release's notes, so write each entry for someone reading the release page.

## [Unreleased]

## [0.5.0] - 2027-01-02

### Changed
- **Show more than one kind of photo.** To Decide, Kept and Rejected under the photos now go on and off separately, so you can see
  what you're keeping next to what's still to decide. All shows everything again.

## [0.4.0] - 2026-12-29

### Added
- **Before and after.** Press Space to switch between the photo as shot and your version, or hold it for a quick look. It
  works for kept photos too, without the camera.
- **Copy settings to other photos.** Press C to copy a photo's recipe, changes and exposure, and V to use them on another photo.
  The same buttons are in the settings panel.

### Changed
- Before a recipe is uploaded, Cassini checks that the camera is really on the slot you picked. If it isn't, nothing is written.
- Updated to FujiKit 0.9.0.
- Cassini is signed and checked by Apple, so macOS opens it without a warning. After this update it asks for the camera and
  Photos once more, and the window and panels start in their standard position. Your photos and recipes stay as they are.

## [0.3.0] - 2026-12-26

See a recipe on your own photos while you design it, and go through what you're keeping once more before you send it.

### Added
- **Preview a recipe while you design it.** The Recipes page shows it on three random photos from your library, rendered by the
  camera after every change. Shuffle picks other photos.
- **Auto White Priority** white balance, in recipes and for a single photo. A camera recipe that uses it can now be edited, previewed and
  used on photos.
- **Show only the photos to decide, kept or rejected**, under the film strip or with ⌘1–⌘4. While you go through the kept ones, ⏎ goes to
  the next kept photo and X takes one out. When nothing is left to decide, Review Kept takes you there.

### Changed
- U right after Keep or Reject goes back to that photo and takes the decision back. Before, you had to go to the photo first.

## [0.2.0] - 2026-12-26

Edit your recipes on the Mac and upload them to C1–C7, in a new design. **Needs macOS 26 or later.**

### Added
- Right-click a photo in the strip › **Show in Finder**.
- Import shows time left, and says so when it was cut short or a file didn't arrive, with **Continue Import**. Photos on
  the card from before the last import that aren't in Cassini are counted and offered.
- **Cassini watches the camera.** Plugging in, switching on or off and changing mode are noticed by themselves, at any
  time. The sidebar shows the camera's mode and what to do next: no camera, card reader, RAW conversion, not responding.
- Import can be started in any mode: Cassini asks for USB CARD READER and starts by itself once you've switched.
- The settings panel can be hidden and resized.
- **Recipes page** in the sidebar. Change every setting of C1–C7 or of your own recipes from menus, make new ones (⌘N), and
  save a photo's recipe with your changes as a new one. Use your own on any photo like C1–C7. The page follows the order
  of recipe sites, links to three of them, and can note a recipe's exposure compensation and ISO.
- **Upload recipes to C1–C7.** Click Upload on the Recipes page, confirm, done. Cassini says if the camera took a setting
  differently, and Undo puts the slot back.
- Smooth Skin, D Range Priority and black-and-white tint of a slot are used when you pick it for a photo.

### Changed
- **Needs macOS 26.** The window uses its Liquid Glass design: a real toolbar, and import and send as standard sheets.
- **New settings panel** with two tabs, Recipes and Adjust, instead of a long list under More Settings. Adjust counts what
  you changed and marks those rows. When the controls are off, the reason is right above them.
- Reject and Keep are under the photo. Click a decision again to undo it.
- A photo's recipe stays visible without the camera, and Cassini says so if that slot on the camera has changed since.
- Keeping a photo with a recipe replaces the camera's JPEG in the day's folder with the final one right away. The
  `developed` folder is gone. The camera's JPEG moves to the Trash, and is put back when you return to As shot.
- `manifest.json` and `review.json` moved out of your photo folders to `~/Library/Application Support/Cassini`. Existing
  ones are taken over the first time you open this version (don't go back to 0.1.0 afterwards: it won't see them).
  Records of removed photos are cleaned up after 30 days.
- Import recognises photos by their RAF and capture time instead of file name alone, so photos still arrive after the
  camera's counter starts over. Counts are photos, not files.
- Import no longer has the camera describe every photo on the card when only the newest are new.
- Waiting for RAW CONV. mode after an import no longer stops after five minutes.

### Fixed
- Changing a photo while its final JPEG was rendering could send the outdated version to Photos.
- Pressing R without a camera connected lost the photo's recipe.
- A kept photo rendered later now uses the recipe you picked, even if that slot on the camera has changed since.
- An import that was cut short could leave older photos on the card without telling you.
- A photo could be added to Photos twice if Cassini stopped right after adding it. Quitting now waits for a send.
- Reconnecting or importing no longer overlaps with a render in progress, which could make the camera stop answering.
- An unplugged camera kept showing as connected. A photo whose render was cut off is now finished when it's back.
- Changes that can't be saved are reported, and a damaged record is set aside instead of overwritten.

## [0.1.0] - 2026-12-03

The first version: import Fujifilm X100VI photos over USB and process them one by one with the C1–C7 recipes on the
camera, rendered by the camera's own processor through [FujiKit](https://github.com/maam00/fujikit).

### Added
- **Import from Camera** (camera in USB CARD READER mode) into `~/Pictures/Cassini/<day>/`. Choose new since the last
  import, taken after a date and time, or everything not imported yet. A file name already in the library is never
  downloaded again, so edited photos can't be overwritten.
- Automatic hand-off to USB RAW CONV. mode after an import: Cassini notices the switch and reads C1–C7.
- Process each photo: As shot or C1–C7, exposure in ⅓ EV steps, and every setting of the camera's RAW conversion
  (film, tone, color, detail). Settings are remembered per photo. Keep (⏎) or Reject (X).
- Full-size (40 MP) final renders on the camera, named exactly like the RAF.
- **Send to Photos**: each kept photo becomes one RAW+JPEG item in Photos; rejected photos and replaced camera JPEGs
  move to the Trash. Per day once it's fully decided, or from **All Photos** for everything decided.
- Sidebar with All Photos and one row per import day; one filmstrip with kept / rejected / sent marks.
- Dark appearance by default; View › Appearance switches to Light or Match System.
- App icon: an Ai (indigo) star printed on Shironeri washi.

### Known limitations
- Tested on an X100VI with firmware 1.31 only.
- Apple Silicon only; ad-hoc signed, not notarised: the first launch needs right-click › Open.
- The camera's two USB modes can't be switched from the Mac: change CONNECTION MODE on the camera.

[Unreleased]: https://github.com/charlesbeaumont/cassini/compare/v0.5.0...HEAD
[0.5.0]: https://github.com/charlesbeaumont/cassini/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/charlesbeaumont/cassini/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/charlesbeaumont/cassini/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/charlesbeaumont/cassini/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/charlesbeaumont/cassini/releases/tag/v0.1.0
