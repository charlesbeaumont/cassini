<p align="center"><img src="Resources/AppIcon-1024.png" width="160" alt="Cassini icon: an indigo star printed on white washi"></p>

# Cassini

Develop X100VI photos one at a time with the C1–C7 recipes already saved on your camera. The camera's own
processor does the rendering, through [FujiKit](https://github.com/maam00/fujikit).

Named after Giovanni Cassini, who found the gap in Saturn's rings.

The icon is a star printed in Ai 藍 (indigo, as in aizome cloth) on Shironeri 白練 (silk-white) washi, two
traditional Japanese colours.

## Build

Needs macOS 15+ and Swift 6 (the Command Line Tools are enough; Xcode isn't required).

```sh
make open        # build build/Cassini.app and launch it
make app         # just build the app bundle
make zip         # build/Cassini-0.1.0.zip to share
make run         # debug build from the terminal
make selftest    # demo photos + simulator + scripted key presses, snapshots in ./selftest-out
make icon        # redraw the icon from Scripts/icon-star.swift
```

The app is ad-hoc signed, not notarised. On another Mac, right-click › Open the first time.

## Use

On first launch, pick a folder of `.RAF` + `.JPG` files, or **Try with demo photos**. The ⋯ menu at the bottom of the sidebar
switches between **Camera (USB)** and **Simulator**. The simulator's looks are rough Core Image stand-ins and are not Fuji colour; it
exists so you can try the workflow without the camera.

## Import

With the camera in **CONNECTION MODE › USB CARD READER**, choose **Import from Camera** (⌘I). Cassini:
1. copies every new RAF+JPG into `~/Pictures/Dial In/<day>/` (or the open library). Nothing is copied twice, and
   the card is never changed;
2. asks you to switch the camera to **USB RAW CONV./BACKUP RESTORE**, notices when you have, reads C1–C7, and
   opens **To Do** on the first new RAW photo.

Tested on an X100VI with firmware 1.31: 23 files, about 27 MB/s.

## Keys

| Key | Does |
|---|---|
| `0`–`7` | Look: as shot, or C1–C7 from the camera |
| `←` `→` | Exposure −/+ ⅓ EV (−2…+3) |
| hold `Space` | Compare with the camera JPEG |
| `⏎` | Approve: renders full-size in the background, then moves to the next photo |
| `A` | Keep the camera JPEG as is |
| `X` | Reject (nothing is deleted) |
| `U` | Undo the decision |
| `R` | Reset exposure and overrides |
| `↑` `↓` | Previous / next photo |

The last look you picked carries over to the next photo; exposure resets.

## Files

```
<folder>/review.json                    every decision: look, recipe snapshot, exposure, output, engine
<folder>/developed/DSCF2041__C3+0.7.jpg approved renders
<folder>/developed/DSCF2042.JPG         kept camera JPEGs (copied)
```

Originals are never modified. `developed/` is your finished set; drag it into Photos.

## Camera mode

Set **MENU → NETWORK/USB SETTING → CONNECTION MODE → USB RAW CONV./BACKUP RESTORE**, connect a USB-C data cable,
and choose **Camera (USB)**.

Tested on an X100VI with firmware 1.31 (2 Dec 2026), 83 MB RAF:

| Step | Time | Output |
|---|---|---|
| Send the RAF to the camera (once per photo) | 2.1 s | |
| Preview of a look or exposure | 1.5 s | 3888×2592 |
| Approved render | 2.0 s | 7728×5152 (full size) |

If a render hangs, the app tells you to switch the camera off and on. Your decisions are already saved.

Shoot **FINE+RAW**: a JPEG-only photo can only be kept or rejected.

## Not built yet

Adding to Apple Photos, editing recipes on the camera.
