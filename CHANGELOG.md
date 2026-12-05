# Changelog

All notable changes to Prancheta. Versions follow [Semantic Versioning](https://semver.org).

## Unreleased

### Added
- Detect BIP39 recovery phrases of 12, 15, 18, 21, or 24 English words separated by spaces or line breaks.

## [1.1.0] - 2026-11-30

### Added
- English interface. Portuguese stays as is, and other languages fall back to English.
- English README and security policy, with Portuguese versions alongside.

## [1.0.0] - 2026-11-30

First public release.

- Clipboard history in the menu bar with a ⇧⌘V panel, search, pinning and auto-paste.
- Secret detection (95% of 370 credential formats): secrets stay in memory only, masked, expire after 15min and are cleared on screen lock.
- Password manager and concealed content are never stored; items from other devices are skipped by default.
- Private data folder excluded from Time Machine, items verified against a digest before pasting.
- Ad-hoc signature with hardened runtime; releases built by GitHub Actions with a signed provenance attestation.

[1.1.0]: https://github.com/victorarthae/Prancheta/releases/tag/v1.1.0
[1.0.0]: https://github.com/victorarthae/Prancheta/releases/tag/v1.0.0
