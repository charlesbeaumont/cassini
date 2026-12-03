# Changelog

All notable changes to Cassini. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and
versions follow [Semantic Versioning](https://semver.org/). The release workflow publishes the section for a version as
that GitHub release's notes, so write each entry for someone reading the release page.

## [Unreleased]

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

[Unreleased]: https://github.com/charlesbeaumont/cassini/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/charlesbeaumont/cassini/releases/tag/v0.1.0
