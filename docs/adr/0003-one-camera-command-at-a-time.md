# ADR-0003: Send the camera one command at a time

- **Status:** Accepted
- **Date:** 2026-12-25
- **Scope:** Camera connection, queue

## Context

The X100VI hangs when commands overlap, and only switching it off helps. A second USB connection in the same app also
stalled imports.

## Decision

There is one connection, owned by `CameraMonitor` and `USBCamera`. Every command after connecting goes through
`JobQueue`, most urgent first. Cassini reacts to the camera arriving and leaving, and never retries a camera that
hangs.

## Consequences

- Better: Unplugging, sleep and mode changes recover by themselves.
- Tradeoff: Nothing runs in parallel, so background renders wait for previews.

## Revisit when

A camera or FujiKit version is shown to handle overlapping commands.
