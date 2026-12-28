# ADR-0012: Pin FujiKit and read every update

- **Status:** Accepted
- **Date:** 2026-12-27
- **Scope:** Dependencies, releases

## Context

FujiKit is the only dependency. It is young, changes quickly and controls the camera.

## Decision

`Package.swift` names one exact version and `Package.resolved` the commit. An update is its own commit, after reading
the changes and looking for new network, process or file access, and after all tests pass. Before a release, one photo
and one recipe upload are tried on a real camera. GitHub Actions are pinned to a commit as well.

## Consequences

- Better: An update can't change what Cassini does to the camera unnoticed.
- Tradeoff: Improvements arrive later, and each one takes time.

## Revisit when

FujiKit reaches 1.0 with signed releases.
