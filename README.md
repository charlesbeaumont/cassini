<p align="center"><img src="Resources/AppIcon-1024.png" width="128" alt="Cassini icon: an indigo star on white paper"></p>

<h1 align="center">Cassini</h1>

<p align="center">Go through your Fujifilm X100VI photos one by one, develop them with your own recipes, and send the best to Photos.<br>
The camera does the developing, so the colors are exactly Fujifilm's.</p>

<p align="center"><img src="docs/screenshot.png" width="1000" alt="Cassini: a photo of the Matterhorn at sunset, with the camera's recipes on the right and the day's photos below"></p>
<p align="center"><sub>Sample photos (CC0) with approximate colors. In real use, the camera renders them.</sub></p>

- **Import** only what's new, over USB. The card is never changed.
- **Develop** with C1–C7 or recipes you make yourself, and adjust exposure and every other setting per photo.
- **Compare** with the photo as shot by pressing `Space`.
- **Send to Photos** as one RAW+JPEG item per photo.
- **Edit recipes** on the Mac, see them on your own photos, and upload them to the camera.

No account, no tracking, no network connections.

## What you need

- A Fujifilm X100VI and a USB-C data cable. Tested with firmware 1.31; other models haven't been tried.
- A Mac with Apple silicon and macOS 26 or later.
- Photos shot in **FINE+RAW**. A photo without a RAF can only be kept or rejected.

## Install

1. Download the zip from [Releases](https://github.com/charlesbeaumont/cassini/releases/latest), unzip it and move Cassini to Applications.
2. Open it. macOS blocks it the first time, because the app isn't notarised by Apple.
3. Go to **System Settings › Privacy & Security** and click **Open Anyway**.

macOS then asks for access to the camera, which is how it treats cameras on USB.

## Use

Import and develop use different settings of **CONNECTION MODE**, in the camera's **NETWORK/USB SETTING** menu. Cassini shows what
the camera is set to and continues by itself when you switch.

| Step | Camera set to | What you do |
|---|---|---|
| 1. Import | USB CARD READER | Click **Import from Camera**. Photos go to `Pictures/Cassini`, one folder per day |
| 2. Develop | USB RAW CONV./BACKUP RESTORE | Choose a recipe, adjust it if you like, then **Keep** or **Reject** |
| 3. Send | Any, once the kept photos are rendered | Click **Send to Photos**. Rejected photos move to the Trash |

A kept photo is rendered at full size in the background and replaces the camera's JPEG, which moves to the Trash. If the camera stops
responding, switch it off and on. Your decisions are saved.

### Keys

| Key | Does |
|---|---|
| `⏎` / `X` | Keep / reject |
| `U` | Undo |
| `Space` | Before and after: switch between as shot and yours. Hold it for a quick look |
| `0`–`7` | As shot, or C1–C7 |
| `←` `→` | Exposure down or up by ⅓ EV |
| `R` | Back to the recipe's own settings |
| `C` / `V` | Copy a photo's recipe, changes and exposure / use them on another photo |
| `↑` `↓` | Previous or next photo |
| `⌘1`–`⌘4` | Show all, to decide, kept or rejected |

### Recipes

The **Recipes** page has the camera's C1–C7 and your own. Every setting is a menu, in the order recipe sites use. The preview shows the
recipe on three of your photos, rendered by the camera.

**Upload** puts a recipe in one of the camera's slots, after asking once. **Undo** puts the old one back. This works on the X100VI with
firmware 1.10, 1.31 or 1.32. Slots set to DR Auto or D Range Priority Auto can't be edited, and photos keep the recipe they were given.

### Your files

| Where | What |
|---|---|
| `~/Pictures/Cassini/<day>` | Each RAF, and one JPEG with the same name |
| `~/Library/Application Support/Cassini` | Your decisions, settings and recipes |

## More

[What's new](CHANGELOG.md) · [Build and contribute](CONTRIBUTING.md) · [Design decisions](docs/adr/README.md) · [Security](SECURITY.md)

Cassini is built on [FujiKit](https://github.com/maam00/fujikit) and named after Giovanni Cassini, who found the gap in Saturn's rings.
[MIT license](LICENSE). Not made, endorsed by or affiliated with FUJIFILM.
