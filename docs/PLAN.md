# Cassini: a one-step import, develop and approve app built on FujiKit

The goal is to replace "Photos → export → folder → switch connection mode → Fuji app → edit → save → Photos" with one
flow: pull new shots off the camera, then step through them one at a time. For each shot you pick a C1–C7 look, nudge
exposure, approve it, and move to the next one.

## 1. What FujiKit already gives us

| Need | FujiKit piece | Status |
|---|---|---|
| Pull photos (RAF + JPG) off the camera | `PhotoImporter` + `PTPCardSource` over Wi‑Fi (`fuji import-wifi`), or `FolderSource` (SD card reader) | Wi‑Fi verified on X100VI 1.10 (JPEG); secure fw 1.30+ written but untested |
| Remember what was imported | `ImportLibrary` + per-day `manifest.json` (dedup by name + size) | Done |
| Read your C1–C7 recipes | `CameraLink` / `FujiCamera` slot reads (`fuji show`) | Verified |
| Recipe → render settings | `RenderSettings(recipe:)` | Done |
| Render with the camera's own processor | `FujiRawConverter`: `loadRaf` once, then `render(settings, thumbnail:)` as many times as you like | Verified on X100VI (FilmKit D185 layout) |
| Exposure push/pull | `RenderSettings.exposure` (−2…+3 EV in ⅓ steps) | In the default layout |
| Never damage the card | `ReadOnlyPTP` wraps every import | Done |

Almost all the hard work already exists. What's missing is a GUI and a review queue.

## 2. The constraint that shapes the design: two modes, cable only

One USB mode can't do both jobs. fujikit verified this on hardware, and Fujifilm's manual and user reports agree:

- In **USB RAW CONV./BACKUP RESTORE**, the card is **not exposed**: listing objects returns zero
  (`docs/FUJIFILM-PROTOCOL.md` §2.1). X RAW Studio users hit the same wall and copy files off first.
- **USB CARD READER** exposes the card (on a Mac it shows up as a camera in Image Capture, not as a disk) but can't
  render.
- Wi‑Fi is ruled out by choice (speed).

**So a session has two phases with one menu switch between them.** That's once per batch instead of once per photo:

1. **Download** (camera on USB CARD READER): the app lists the card through ImageCaptureCore (`ImageCaptureFileSource`,
   the same path as `fuji import-usb`), copies every RAF+JPG not yet imported into the day folder, and records them in
   `manifest.json`. It runs without any input from you, at USB speed, and never deletes anything on the card.
2. The app says **"Switch the camera to USB RAW CONV."**. You change the menu with the cable still in. The app notices
   the camera drop off and reappear in the other mode (`D16E` = 6), then continues by itself.
3. **Develop** (camera on USB RAW CONV.): the one-by-one review loop below.

The app always knows which phase it's in from the mode the camera reports. If you plug in while the camera is in RAW
CONV. and there's nothing new to pull, it goes straight to developing what's pending.

Alternative for phase 1: put the SD card in a card reader. That's the same speed with no menu change, but then you have
to move the card back to the camera before developing.

## 3. The review loop (the core UX)

```
┌──────────────────────────────────────────────────────────────┐
│  DSCF2041   12/14 in inbox        [◀ prev]  [skip]  [next ▶] │
│ ┌──────────────────────────────┐  Look:  SOOC  C1 C2 C3 … C7│
│ │                              │  Exposure  −1 ─────●──── +2│
│ │   preview (thumb render,     │  ▸ More: WB, DR, highlight,│
│ │   ~1–2 s; SOOC JPEG shown    │    shadow, color, grain…   │
│ │   instantly while it runs)   │                             │
│ └──────────────────────────────┘  [ A ] Approve SOOC         │
│  strip: ✓ ✓ ✓ ✗ ● ○ ○ ○           [ ⏎ ] Approve this look    │
└──────────────────────────────────────────────────────────────┘
```

For each photo:

1. Show the camera JPEG right away (it's already on disk, so there's zero wait). In the background, `loadRaf` uploads
   the RAF (~2–4 s).
2. Keys `1`–`7` pick C1–C7: **the recipes already saved on your camera**, read from it when you start developing and
   labelled with their names. `0` means SOOC (straight out of camera). Each choice triggers a **thumbnail render**
   (`thumbnail: true`), which is fast. Cache every render per (photo, settings) so flipping between looks is instant
   after the first time.
3. `←/→` or a slider moves exposure in ⅓ EV steps and re-renders the thumbnail, debounced at about 300 ms.
4. "More" opens the other `RenderSettings` fields, pre-filled from the chosen slot. They're optional overrides.
5. **Approve:**
   - **SOOC approve (`A`)**: keep the camera JPEG as is. No render needed.
   - **Look approve (`⏎`)**: run a full render (`start: .one`, size L) and write it to disk. The app moves to the next
     photo immediately while the full render finishes in a background queue.
   - **Reject (`X`)**: mark it as not wanted. The original stays in the inbox and nothing is deleted.
6. Optional per-session setting: **also add approved JPEGs to Apple Photos** (PhotoKit `PHAssetCreationRequest`, into
   an album like "Fuji"). This removes steps 1 and 7 of your current workflow.

Only one camera command runs at a time (the camera wedges if you push it), so all camera work goes through a single
actor-backed job queue. The order is: current photo's preview > background full renders > prefetch `loadRaf` for the
next photo.

## 4. Tracking state

Extend the existing per-day folder rather than inventing a new store:

```
~/Pictures/Dial In/2026-12-01/
  DSCF2041.RAF  DSCF2041.JPG        originals (from ImportLibrary, untouched)
  manifest.json                     existing: what was imported
  review.json                       new: per file → status, chosen look, settings, output path, addedToPhotos
  developed/DSCF2041__C3+0.7.jpg    approved renders
```

`review.json` entry:
`{ "file": "DSCF2041.RAF", "status": "approved|sooc|rejected|pending", "look": "C3", "slotRecipe": {…snapshot…},
"overrides": {"exposure": 0.67}, "output": "developed/…", "photosAssetId": "…" }`

Snapshot the slot's recipe at approval time, so the record stays correct if you change C3 later. The inbox is every
imported file whose review status is `pending`. "Already imported" stays the manifest's job.

## 5. Tech choice

- **Native macOS SwiftUI app** that depends on FujiKit as a SwiftPM package (`from: "0.2.1"`). FujiKit is Swift 6 with
  no dependencies, and the camera code needs `ImageCaptureCore`, `CoreBluetooth` and `Network` plus the Info.plist
  permissions. A web UI would mean shelling out to the CLI for every render, which is slow and fragile.
- Copy the Info.plist keys from `Sources/fuji/Info.plist` (USB, Bluetooth, Local Network).
- Use `MockCameraLink`, `FakeRawConvCamera` and `FakeFujiWifiCamera` for SwiftUI previews and for building the UI
  without the camera attached.

## 6. Milestones

1. **Spike on the CLI, no app yet (½ day).** Confirm the pieces chain together on your body and firmware:
   camera on USB CARD READER → `fuji import-usb --since <today> --dest <dir>` (check RAF+JPG arrive and the speed) →
   switch the menu to USB RAW CONV. → `fuji show` → `fuji rawconv X.RAF --recipe <slot as json> --thumb`, then a full
   render, and check the timings. Also note how the camera behaves when you switch modes with the cable plugged in.
2. **Develop loop, local files only.** A SwiftUI app that opens a folder of RAF+JPG, connects `FujiRawConverter`,
   reads C1–C7, and offers look picking, exposure, thumbnail preview, render cache and approve/reject, with
   `review.json` and full renders to `developed/`.
3. **Download phase.** When the camera appears in CARD READER mode, import automatically with `PhotoImporter` +
   `ImageCaptureFileSource` (SD-folder fallback), with progress. Then show a "switch to USB RAW CONV." prompt that
   advances by itself when the camera reconnects in the new mode.
4. **Photos integration.** Optional add-to-Photos on approve, into an album.
5. **Polish.** Keyboard-only flow, background full-render queue with retry, wedge handling (FujiKit reports
   `.wedged` → show "power-cycle the camera" and resume where you left off), filmstrip with status badges.
### Later, separate feature: edit the recipes on the camera

Not part of this app's first version. The develop loop only **reads** the camera's existing C1–C7 slots (fresh at the
start of each develop session) and never writes them. Afterwards, a separate "Recipes" screen could edit a slot, or
save an edited look back to a slot, through `CameraLink.load`. FujiKit backs up all seven slots first and reads every
value back.

## 7. Risks and open questions

- **Which camera?** "X107" isn't a Fujifilm model. The plan assumes the **X100VI**, the only body FujiKit has verified
  for RAW conversion. On another body, run `fuji info --json` first; rendering may not be qualified there.
- **`ptpcamerad` / Photos grabbing the camera:** macOS may open Photos or Image Capture when the camera appears.
  FujiKit already handles the daemon claim; turn off "open Photos when this device is connected" in Image Capture.
- **USB import is `CITED`, not `VERIFIED-HW`, in fujikit for X100VI 1.10:** fuji-bridge reports it working on fw 1.32.
  The spike confirms it.
- **Render fidelity:** the default D185 layout (FilmKit) is verified. The full 29-field layout (image size, colour
  space) is "not yet tried on the camera", so milestone 1 should test `start: .one` + size L before relying on it.
- **Wedges:** the camera can hang mid-render and needs a power cycle. `review.json` must be written after every
  action so nothing is lost.
- **Camera controls** are locked while the cable is in RAW CONV mode, so you can't shoot during a develop session.
