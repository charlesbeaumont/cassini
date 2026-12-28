# ADR-0007: Write one slot at a time, and only when asked

- **Status:** Accepted
- **Date:** 2026-12-26
- **Scope:** Uploading recipes

## Context

Uploading a recipe is the only change Cassini makes to the camera's settings. A mistake there affects photos that are
yet to be taken.

## Decision

An upload touches one slot, after one confirmation. Cassini reads the slot, writes it, reads it back, reports any
difference and offers Undo. It writes only to an X100VI with firmware FujiKit has verified, even if FujiKit allows
other models. All of it lives in `SlotEditing.swift`.

## Consequences

- Better: The camera is never left in an unknown state without you being told.
- Tradeoff: After a firmware update, uploading may be off until FujiKit has verified it.

## Revisit when

Someone with another model is ready to test it (then menus and limits need work too).
