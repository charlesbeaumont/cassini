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
4. **Commit and tag**, on `main`:
   ```sh
   git commit -am "Release 0.2.0"
   git tag -a v0.2.0 -m "Cassini 0.2.0"
   ```
5. **Build**: `make dist`. It signs the app, waits for Apple's check and makes the zip. It stops if the app contains paths from
   your home folder.
6. **Push**, and wait until the checks on GitHub pass:
   ```sh
   git push origin main v0.2.0
   ```
7. **Publish**: `make publish`. It refuses a build that isn't exactly the tagged commit, or a version without a changelog section.
8. **Install**: quit Cassini, then `make install`, or download the zip from the release page.

## Signing

Only the Mac that makes releases needs this ([why](docs/adr/0013-signed-on-one-mac.md)). Once:

1. Create a **Developer ID Application** certificate at
   [developer.apple.com](https://developer.apple.com/account/resources/certificates/list) and install it. The Makefile finds it by itself.
2. Create an app-specific password at [account.apple.com](https://account.apple.com) and save the login in the keychain:
   ```sh
   xcrun notarytool store-credentials notary
   ```

Never put the certificate, the password or the team ID in the repository or in GitHub's secrets. Without a certificate,
`make app` signs ad hoc, which is enough on your own Mac.
