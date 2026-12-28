# Security

Fixes go into the newest release. Older versions aren't updated.

## Report a problem

Use **Report a vulnerability** on this repository's [Security page](https://github.com/charlesbeaumont/cassini/security). If you don't see that button, open
an issue that only says you found a security problem, without details.

## What Cassini can do

- It makes no network connections. Links to recipe sites open in your browser.
- It reads the camera's card and never writes to it. It changes a recipe slot only when you upload to it.
- It can add photos to Photos, but not see what's there.
- It moves files to the Trash inside `~/Pictures/Cassini`, and keeps its records in `~/Library/Application Support/Cassini`.

## Check a download

From 0.4.0 on, releases are signed with a Developer ID certificate and checked by Apple, so macOS refuses a copy that was changed.
They're built on the maintainer's Mac ([why](docs/adr/0013-signed-on-one-mac.md)). Each one also comes with a SHA-256 file. With both
files in the same folder:

```sh
shasum -a 256 -c Cassini-*.zip.sha256
```
