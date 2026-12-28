# ADR-0004: Never lose or overwrite a photo

- **Status:** Accepted
- **Date:** 2026-12-25
- **Scope:** Import, files, Trash

## Context

The library holds original RAWs and hours of decisions. Losing either is worse than any missing feature.

## Decision

The card is only read. A photo is recognised by its RAF name and capture time, and one that was imported before isn't
imported again. Rejected photos and replaced camera JPEGs go to the Trash. Only files Cassini made itself, such as an
earlier render, are deleted. A damaged record is set aside, not overwritten.

## Consequences

- Better: Every mistake can be undone.
- Tradeoff: The Trash grows, and the card has to be emptied in the camera.

## Revisit when

Someone asks to free up space from within Cassini.
