# ADR 0003 — Localized notices and GitHub Pages

[Documentation](../README.md) · [Architecture decisions](README.md)

## Status

Accepted.

## Context

The license page needs to follow the selected language. GitHub Pages may serve
the project at a repository path before a custom domain becomes available.

## Decision

Use the same localized shell for guides, home and notices. Link to GitHub
for sources and tracked license files. Bundle the license texts with the
site and link to generated notices locally. Route internal links and Flutter
resources through the Pages base path. Use the existing Slang locales for
language selection and package local CJK font subsets.

Build and test from the public repository. Pass the resulting static artifact
to a separate GitHub Pages deployment job with its own publishing permissions.

## Alternatives

* **Separate license pages per language** would duplicate navigation and markup.
* **A fixed domain root** would break repository-prefixed deployments.
* **Publishing a generated branch** would put generated files back in Git.

## Consequences

Changing the Pages domain requires a new build. The editor must authorize the
deployed origin before it can accept files. Font subsets need a refresh when
new characters appear in translated messages.
