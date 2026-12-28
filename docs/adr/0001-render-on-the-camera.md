# ADR-0001: Render on the camera, never imitate its colors

- **Status:** Accepted
- **Date:** 2026-12-02
- **Scope:** Rendering, previews

## Context

Film simulations are Fujifilm's own processing. Software that imitates them gets close, but not the same.

## Decision

Every preview and every final JPEG comes from the camera's processor, through FujiKit. Without the camera, Cassini
shows the JPEG it has and turns the controls off. The simulator (`CASSINI_SIMULATOR=1`) exists for development and
never appears in the UI.

## Consequences

- Better: What you see is what you get, with the camera's exact colors.
- Tradeoff: Editing needs the camera connected, and a change takes about 1.5 seconds.

## Revisit when

FujiKit can produce the camera's exact output without the camera.
