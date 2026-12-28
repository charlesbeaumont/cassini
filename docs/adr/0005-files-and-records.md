# ADR-0005: Keep photos plain and records apart

- **Status:** Accepted
- **Date:** 2026-12-25
- **Scope:** Library, storage

## Context

Photo folders are used in Finder and other apps. Sidecar files and working copies made them messy.

## Decision

A day's folder holds the RAF and one JPEG with the same name. A final render takes the camera JPEG's place. Decisions
and settings are readable JSON in Application Support. A render counts as final only if it was made with the photo's
current settings.

## Consequences

- Better: Folders make sense without Cassini, and an outdated render can't be sent.
- Tradeoff: Moving the library to another Mac means copying the records too.

## Revisit when

Libraries need to sync between Macs.
