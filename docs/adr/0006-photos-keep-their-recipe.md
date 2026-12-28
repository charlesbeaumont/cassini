# ADR-0006: Give each photo its own copy of the recipe

- **Status:** Accepted
- **Date:** 2026-12-25
- **Scope:** Recipes, records

## Context

A camera slot is only a number. If C4 changes, photos that used the old C4 would silently change with it.

## Decision

A photo stores the full recipe it was given, not a reference to a slot or saved recipe. Changing or deleting a recipe
never changes a photo. Copying settings to another photo copies all of it: recipe, changes and exposure.

## Consequences

- Better: Old photos render the same years later, also with other recipes on the camera.
- Tradeoff: An improved recipe has to be chosen again for photos that used the old one.

## Revisit when

People ask to update many photos when a recipe changes.
