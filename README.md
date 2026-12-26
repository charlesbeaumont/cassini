<p align="center"><img src="Resources/AppIcon-1024.png" width="160" alt="Cassini icon: an indigo star printed on white washi"></p>

# Cassini

Develop X100VI photos one at a time with the C1–C7 recipes already saved on your camera. The camera's own
processor does the rendering, through [FujiKit](https://github.com/maam00/fujikit).

Named after Giovanni Cassini, who found the gap in Saturn's rings.

The icon is a star printed in Ai 藍 (indigo, as in aizome cloth) on Shironeri 白練 (silk-white) washi, two
traditional Japanese colours.

Unofficial: not made by, affiliated with or endorsed by FUJIFILM.

<p align="center"><img src="docs/screenshot.png" width="1000" alt="Cassini: a photo of the Matterhorn at sunset, with the camera's recipes on the right and the day's photos below"></p>
<p align="center"><sub>Sample photos (public domain, CC0) with approximate colors. In real use, the camera renders them.</sub></p>

## Install

Download `Cassini-x.y.z.zip` from [Releases](https://github.com/charlesbeaumont/cassini/releases), unzip it and
move **Cassini.app** to Applications. Needs macOS 26 or later on Apple Silicon. The app is ad-hoc signed, not
notarised: the first time, right-click › Open (or System Settings › Privacy & Security › Open Anyway).

What changed in each version: [CHANGELOG.md](CHANGELOG.md). How releases are made: [RELEASING.md](RELEASING.md).

## Build

Needs macOS 26+ and Swift 6.2 (the Command Line Tools are enough; Xcode isn't required).

```sh
make open        # build build/Cassini.app and launch it
make install     # build and copy it to /Applications (quit Cassini first)
make app         # just build the app bundle
make dist        # build/Cassini-<version>.zip + .sha256, as attached to a release
make run         # debug build from the terminal
make selftest    # demo photos + simulator + scripted key presses, snapshots in ./selftest-out
make test        # the tests (no camera needed)
make icon        # redraw the icon from Scripts/icon-star.swift
```

## License

[MIT](LICENSE). Uses [FujiKit](https://github.com/maam00/fujikit) (MIT).

## How it works

1. **Import** (camera on **CONNECTION MODE › USB CARD READER**): **Import from Camera** (⌘I) asks what to copy into
   `~/Pictures/Cassini/<YYYY-MM-DD>/` — photos **new since the last import** (the default; an import that was cut
   short is continued), photos **taken after** a date and time you pick, or **everything** not imported yet.
   Photos are recognised by their RAF: its name and when it was taken. One that was imported before is never
   downloaded again, so a photo you edited can't be overwritten or duplicated. The card is only
   read. If the camera is in another mode, Cassini waits and starts as soon as you switch it. Capture times come from
   the camera's clock: keep its date, time and time zone right.
2. **Process** (switch the camera to **USB RAW CONV./BACKUP RESTORE**; Cassini notices by itself): pick a day in
   the sidebar and go through its photos. For each one choose a recipe (As shot, C1–C7 or one of your own), exposure and any fine
   settings — all remembered per photo — then **Keep** (⏎) or **Reject** (X). A kept photo with a recipe is rendered
   full size on the camera in the background, and the result replaces the camera's JPEG in the day's folder (that
   one moves to the Trash). Go back to As shot and the camera's JPEG is put back.
3. **Send to Photos**: when every photo of the day is decided, **Send to Photos** adds each kept photo to Photos as
   one RAW+JPEG item — your final JPEG, named exactly like its RAF, with the RAF alongside — then moves rejected
   photos to the Trash. The day gets a check in the sidebar.
4. **All Photos** (top of the sidebar) shows every day in one strip. Its **Send to Photos** sends everything that's
   decided and leaves undecided photos for later.

**All · To Decide · Kept · Rejected** under the strip shows only those photos, for example to go through what you're keeping
once more before you send it. In Kept, `⏎` goes to the next kept photo and `X` takes one out. Another day starts with All again.
Photos already in Photos are only under All.

**Recipes** (in the sidebar): choose C1–C7 on the camera or one of your own, and change any setting from its menu: film
simulation, grain, color chrome, smooth skin, tones, white balance, tint, detail and the name. **+** (`⌘N`) makes a new one,
**Copy to My Recipes** and **Duplicate** start from an existing one. Changes stay marked **Edited** until you save or upload (`⌘S`) or
revert them. Photos keep the version they were given. In a photo's Adjust tab, **Save As** keeps your changes as a recipe of
your own or as changes to the slot; exposure stays with the photo.

The settings are in the order recipe sites use, so you can go down the page while copying one over. Links to three of those
sites are under the list. Your own recipes can also note the exposure compensation and ISO they're meant for: reminders shown
with the photo, not applied, and not stored in a camera slot. For a recipe with DR Auto, pick a fixed dynamic range.

**Preview** (right side of the Recipes page): the recipe you're editing, on three random photos from your library. Every change
is rendered by the camera, about 1.5 seconds for the first photo and a few more for the others. **Shuffle** picks other photos;
choosing another recipe shows that one on the same photos. Nothing is saved to the photos. Rejected photos and photos without
a RAF aren't used. The button at the top right hides it.

**Uploading to the camera**: with the camera in RAW CONV. mode, change one of C1–C7 and click **Upload**, or put one of your
own in a slot with **Upload to**. A small window asks once, and it's done. Cassini tells you if the camera took a
setting differently. **Undo** puts back what the slot held, until you go on to something else. Only the X100VI with firmware
1.10 or 1.31 is written to. A slot set to DR Auto or D Range Priority Auto can't be edited in Cassini.

Tested on an X100VI with firmware 1.31: import of 23 files at about 27 MB/s.

View › Appearance switches between Dark (the default), Light and Match System.

## Keys

| Key | Does |
|---|---|
| `0`–`7` | Recipe: as shot, or C1–C7 from the camera |
| `←` `→` | Exposure −/+ ⅓ EV (−2…+3) |
| hold `Space` | Compare with the camera's version |
| `⏎` | Keep |
| `X` | Reject (moved to the Trash only when the day is sent) |
| `U` | Undo: right after a decision, back to that photo as it was; otherwise this photo is undecided again |
| `R` | Reset exposure and fine settings to the recipe |
| `↑` `↓` | Previous / next photo |
| `⌘1`–`⌘4` | Show all, to decide, kept, rejected |

Right-click a photo in the strip and choose **Show in Finder** to get to its files.

## Files

```
~/Pictures/Cassini/2026-12-02/DSCF2041.RAF      as imported
~/Pictures/Cassini/2026-12-02/DSCF2041.JPG      the camera's JPEG; your final JPEG once you keep it with a recipe

~/Library/Application Support/Cassini/
  Days/2026-12-02.json                          per photo: recipe, settings, decision, import, sent to Photos
  Recipes.json                                  My Recipes
  Imports.json                                  how far the last complete import got, and photos you removed
```

The records clean up after themselves. When a photo's files are gone, its settings are kept for 30 days, so putting it
back from the Trash brings them back. After that only its name and capture time stay, so it isn't imported again, until
it's no longer on the camera's card.

## Developer switches

The UI only ever talks to the camera. For working on the app without one:

```sh
CASSINI_SIMULATOR=1 .build/debug/Cassini        # Core Image stand-ins instead of the camera (not Fuji colour)
CASSINI_DEMO=1 .build/debug/Cassini             # generated demo photos + the simulator
CASSINI_FOLDER=/tmp/lib .build/debug/Cassini    # a different library folder
```

## Camera status

Cassini watches the camera all the time, so you never have to press Reconnect: plug it in, switch it off and on, or
change its mode, and the row at the bottom of the sidebar says what it is now and what to do next. Unplug it during a
render and the photo is finished when it's back.

## Camera mode

Set **MENU → NETWORK/USB SETTING → CONNECTION MODE → USB RAW CONV./BACKUP RESTORE** and connect a USB-C data cable.

Tested on an X100VI with firmware 1.31 (2 Dec 2026), 83 MB RAF:

| Step | Time | Output |
|---|---|---|
| Send the RAF to the camera (once per photo) | 2.1 s | |
| Preview of a recipe or exposure | 1.5 s | 3888×2592 |
| Final render of a kept photo | 2.0 s | 7728×5152 (full size) |

If a render hangs, the app tells you to switch the camera off and on. Your decisions are already saved.

Shoot **FINE+RAW**: a JPEG-only photo can only be kept or rejected.

## Not built yet

Editing recipes on the camera.
