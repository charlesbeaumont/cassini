# ADR-0009: Edit recipes with menus, and call them recipes

- **Status:** Accepted
- **Date:** 2026-12-26
- **Scope:** Recipes page

## Context

An earlier design read recipes from pasted text and called them looks. Both were turned down: text has to be checked
anyway, and photographers say recipe.

## Decision

Every setting is a menu with only the values the camera accepts, in the order recipe sites use. The UI says "recipe",
never "look" (some older code still does). Uploading is one button and one confirmation.

## Consequences

- Better: No invalid recipes, and the page can be filled in while reading a website.
- Tradeoff: Copying a recipe over takes a minute.

## Revisit when

Recipes can be shared as files or links, which skips the copying.
