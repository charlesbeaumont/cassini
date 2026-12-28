# Releasing Cassini

Versions follow [Semantic Versioning](https://semver.org/): `0.x.y` while things still change, a minor bump for new
features, a patch bump for fixes. Every release is a git tag `vX.Y.Z`, a GitHub release with
`Cassini-X.Y.Z.zip` attached, and a section in [CHANGELOG.md](CHANGELOG.md).

## While working

Add a line under `## [Unreleased]` in CHANGELOG.md for anything a user would notice (Added / Changed / Fixed).
CI builds every push to `main`.

## Cutting a release

1. **Version**: `make bump V=0.2.0` (sets `CFBundleShortVersionString` and raises the build number).
2. **Changelog**: rename `## [Unreleased]` to `## [0.2.0] - YYYY-MM-DD`, add a fresh empty `## [Unreleased]` above it,
   and update the compare links at the bottom. `make notes` shows what the release page will say.
3. **Check locally**: `make app`, then use `build/Cassini.app` for a real import, process, send and recipe upload.
4. **Commit and tag**:
   ```sh
   git commit -am "Release 0.2.0"
   git tag -a v0.2.0 -m "Cassini 0.2.0"
   git push origin main v0.2.0
   ```
5. **GitHub** builds the zip and publishes the release (`.github/workflows/release.yml`). It refuses if the tag
   doesn't match Info.plist or the changelog has no section for the version.
6. **Install**: quit Cassini, then `make install` (copies `build/Cassini.app` to `/Applications`), or download the
   zip from the release page.

## Signing

The app is ad-hoc signed, not notarised (that needs a paid Apple Developer account). A downloaded copy is quarantined
by macOS: try to open it once, then use System Settings › Privacy & Security › Open Anyway. A build made on
this Mac (`make install`) isn't quarantined.
