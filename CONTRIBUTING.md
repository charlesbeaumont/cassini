# Contributing

Bug reports and small fixes are welcome. For a new feature, open an issue first: Cassini stays small on purpose, and
[the decisions](docs/adr/README.md) say what it leaves out.

Please don't attach photos you wouldn't publish. RAF and JPEG files can contain your camera's serial number and location.

## Build

You need macOS 26 or later and Swift 6.2. The Command Line Tools are enough.

```sh
make open        # build Cassini.app and start it
make test        # the tests, no camera needed
make run         # debug build from the terminal
make selftest    # demo photos and scripted keys, window captures in ./selftest-out
make install     # copy it to /Applications (quit Cassini first)
make icon        # draw the icon again
```

## Without a camera

```sh
CASSINI_DEMO=1 .build/debug/Cassini             # demo photos and a simulated camera
CASSINI_SIMULATOR=1 .build/debug/Cassini        # your library and a simulated camera
CASSINI_FOLDER=/tmp/lib .build/debug/Cassini    # another library folder
```

The simulator's colors are not Fujifilm's. It's only for working on the app.

## With a camera

Measured on an X100VI with firmware 1.31 and an 83 MB RAF:

| Step | Time | Result |
|---|---|---|
| Send the RAF to the camera, once per photo | 2.1 s | |
| Preview | 1.5 s | 3888×2592 |
| Final render | 2.0 s | 7728×5152 |
| Import | about 27 MB/s | |

For what Cassini sees of the camera, without file names or serial numbers:

```sh
log show --last 30m --info --style compact --predicate 'subsystem == "app.cassini"'
```

## Pull requests

- Add a test when behaviour changes, and a line under `[Unreleased]` in [CHANGELOG.md](CHANGELOG.md) when a user would notice.
- Say whether you tried it on a real camera, and on which model and firmware.
- Releases are described in [RELEASING.md](RELEASING.md).
