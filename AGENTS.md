# Working on Cassini

A macOS app that imports X100VI photos, develops them on the camera and sends them to Photos. Swift 6, SwiftUI, one
dependency (FujiKit).

## Decisions come first

Read [docs/adr/README.md](docs/adr/README.md), and the decisions about the part you're changing. If a request goes against an accepted
one, say so before building it. When a new decision is made, add it in the same commit.

## Rules

- Never write to a real camera, send to someone's Photos library or touch `~/Pictures/Cassini` to test something. Use the
  tests and the simulator.
- Never put personal data in code, tests, commits or issues: names, email addresses, serial numbers, home folder paths, real
  photo names or real photos.
- Don't start, quit or replace a Cassini that someone is using.
- Anything a user would notice gets a line under `[Unreleased]` in CHANGELOG.md. Keys and visible behaviour also go in README.md.
- Plans, tasks and audits go in `.context/`, which git ignores. Start with `.context/plan.md` if it's there.

## Commands

```sh
swift test       # all tests, no camera needed, a few seconds
make selftest    # demo photos and scripted keys, window captures in ./selftest-out
make app         # build/Cassini.app
```

More in [CONTRIBUTING.md](CONTRIBUTING.md) and [RELEASING.md](RELEASING.md).

## Where things are

- `Sources/Cassini/Engine`: the camera. `SlotEditing.swift` is the only code that changes camera settings.
- `Sources/Cassini/Model`: photos, recipes and what's saved on disk.
- `Sources/Cassini/Session`: what the app does. `DevelopSession` holds the state, the controllers one task each.
- `Sources/Cassini/Views`: SwiftUI. No decisions here that a test should cover.
- `Tests/CassiniTests/Support.swift`: a scratch library and a stand-in camera.
