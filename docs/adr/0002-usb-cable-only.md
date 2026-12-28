# ADR-0002: Connect by USB cable only

- **Status:** Accepted
- **Date:** 2026-12-02
- **Scope:** Camera connection, import

## Context

RAW files are over 80 MB, and rendering on the camera only works over USB. Wi-Fi would add a slower second way to do
half of the job.

## Decision

Import uses USB CARD READER mode, everything else uses USB RAW CONV./BACKUP RESTORE. Cassini recognises the mode, says
which one is needed and continues by itself after the switch. No Wi-Fi or Bluetooth.

## Consequences

- Better: One connection to build, test and explain.
- Tradeoff: You switch modes on the camera between importing and editing.

## Revisit when

The camera can import and render in one mode, or iPhone support is wanted.
