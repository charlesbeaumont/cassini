# ADR-0013: Sign releases on the maintainer's Mac

- **Status:** Accepted
- **Date:** 2026-12-28
- **Scope:** Releases, repository

## Context

macOS blocks a downloaded app that Apple hasn't checked. Getting it checked takes a Developer ID certificate and a login at Apple.
GitHub built the earlier releases, so it would need both.

## Decision

Releases are built, signed, checked by Apple and uploaded from the maintainer's Mac, with `make dist` and `make publish`.
The certificate and the login stay in that Mac's keychain, never in GitHub or the repository. `make publish` only accepts a
build of the tagged commit without other changes. The app runs with the hardened runtime and asks for two things: the
camera, and adding to Photos. Its ID is `com.charlesbeaumont.cassini`.

GitHub still builds and tests every change. Without a certificate, `make app` signs ad hoc, so anyone can build Cassini.

## Consequences

- Better: Cassini opens without a warning, and a break-in at GitHub can't produce a signed release.
- Better: macOS remembers the permissions when Cassini is updated.
- Tradeoff: Nobody can see the build happen, and only one person can release. The certificate shows that person's name.

## Revisit when

Someone else needs to release, or the certificate expires in January 2028.
