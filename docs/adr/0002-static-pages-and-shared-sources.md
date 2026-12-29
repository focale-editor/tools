# ADR 0002 — Static pages and shared sources

[Documentation](../README.md) · [Architecture decisions](README.md)

## Status

Accepted.

## Context

The first build wrote generated routes alongside the source template. The format
catalogue and locale choices existed in Python and Dart. Three small packages
were maintained inside one application without separate release plans.

## Decision

Use one Flutter package. Keep conversion code independent of widgets and expose
shared editor sources under MIT in `lib/shared`. Use the same Dart formats and
Slang locales to render one HTML template into the build directory. Use the
Sass sources in the website repository to refresh the bundled MIT theme.
This amends the packaging in [ADR 0001](0001-local-image-conversion.md).

## Alternatives

* **Nuxt** would introduce a second application and a bridge to the Dart
  catalogue for a static template and a file picker.
* **A Python page generator** requires its own access to the Flutter catalogue
  and the translations.
* **Separate Dart packages** would retain three manifests and release boundaries.

## Consequences

The release build produces every localized entry point. The browser only needs
the picker script before Flutter loads. Editor snapshots and compiled styles
stay usable when their upstream checkouts are absent.
