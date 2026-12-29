# ADR 0001 — Local image conversion

[Documentation](../README.md) · [Architecture decisions](README.md)

## Status

Partly superseded by [ADR 0002](0002-static-pages-and-shared-sources.md) for packaging and page generation.

## Context

A visitor should be able to pick a file before Flutter starts. Search engines
and browsers without JavaScript need readable instructions for each workflow.
Both the private editor and public tools need access to reusable code.

## Decision

Keep the static site and embedded Flutter workspace together. Generate localized
pages from the same format descriptions and locale files. Load the app after
selection. Keep files on the device and process one file at a time with bounded
buffers. Use Focale's published codecs, a reusable MIT conversion package and
the MIT website theme. Keep product wording, browser actions and batch policy
in the GPL application.

## Alternatives

* **Full-page Flutter** delays the picker and hides the format guides from HTML.
* **A second Nuxt app** adds a second runtime and dependency graph to a small
  set of static pages.
* **Import the complete editor** couples the public tool to private code.
* **Server uploads** give a host access to the user's files.

## Consequences

The application can be built independently of the editor. Theme changes have
one upstream source. Serve the local runtime assets and third-party notices alongside the pages.
Link to the public sources as described in [ADR 0003](0003-pages-and-localized-notices.md).
