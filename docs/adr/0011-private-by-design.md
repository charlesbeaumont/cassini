# ADR-0011: Keep people's photos and data private

- **Status:** Accepted
- **Date:** 2026-12-03
- **Scope:** Privacy, repository

## Context

Cassini handles personal photos, and its source is public.

## Decision

The app makes no network connections and has no accounts, tracking or crash reporting. It may add to Photos but not
read it. The system log has no file names or serial numbers. The repository, issues and tests contain no real photos,
names, addresses, serial numbers or paths from someone's Mac; the screenshot uses CC0 photos.

## Consequences

- Better: There is nothing to leak and no privacy policy to manage.
- Tradeoff: Problems are only known when someone reports them, and updates are found by hand.

## Revisit when

The app gets automatic updates, which need a network connection.
