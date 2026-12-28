# ADR-0008: Keep the interface native and quiet

- **Status:** Accepted
- **Date:** 2026-12-26
- **Scope:** UI

## Context

The photo is what matters. The example is Things: calm, few choices, and it feels like part of the Mac.

## Decision

Use standard macOS 26 controls before making custom ones. Every action has a visible button; right-click is only an
extra. Liquid Glass is for controls that float over content and for Keep and Reject, never for content or plain lists.
Secondary controls stay subtle. Dark is the default. A message says what is going on and what to do next.

## Consequences

- Better: New system versions and accessibility settings mostly work by themselves.
- Tradeoff: Older macOS versions aren't supported.

## Revisit when

Many people ask for an older macOS.
