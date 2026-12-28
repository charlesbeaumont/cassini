# ADR-0010: Work from the keyboard, compare by switching

- **Status:** Accepted
- **Date:** 2026-12-27
- **Scope:** Photo view

## Context

Going through a day means the same few actions for every photo. To judge a recipe, you want to see the whole photo
before and after.

## Decision

Everything needed to go through a day has a single key, and also a button or menu. The one exception is `Space`, which
has no button and is named in the settings panel's list of keys. It switches the whole photo between as shot and yours;
holding it switches back on release. Changing a setting or photo always returns to yours. There is no split slider.

## Consequences

- Better: Comparing is instant and keeps your eyes in one place.
- Tradeoff: Two versions are never visible side by side.

## Revisit when

Switching turns out not to show small differences well enough.
