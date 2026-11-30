# Contributing to Prancheta

Thanks for your interest! Issues and pull requests are welcome, in English or
Portuguese.

## Getting started

You only need the Xcode Command Line Tools (`xcode-select --install`).

```bash
swift build            # debug build
swift test             # detector, reading and index tests
./build.sh             # release app in build/Prancheta.app
```

The debug build accepts `PRANCHETA_DATA_DIR=/absolute/path` (a separate data
folder) and `--snapshot out.png [--dark] [--wait seconds]` (renders the panel
to a PNG and quits), so you can test without touching your real history. Run
it with `-AppleLanguages "(en)"` or `"(pt-BR)"` to check a language.

## Ground rules

- **Never commit real secrets**, not even expired ones. Tests build fake tokens
  by concatenation (`"gh" + "p_" + ...`) so no complete token appears in the
  code and GitHub push protection stays happy.
- **Detector changes need tests** in `Tests/PranchetaTests`: one case that must
  be detected and, if the rule could misfire, one that must not.
- **Regexes must stay linear**: bounded quantifiers (`{8,256}`), or possessive
  ones anchored at the start of a run. An unbounded pattern can freeze capture
  on a large hostile clipboard.
- **Security issues go through private reporting** (Security tab, Report a
  vulnerability), never a public issue. See [SECURITY.md](SECURITY.md).
- Keep the scope small: one change per pull request, with `swift test` passing.

## Translations

The source strings are the Portuguese text in the code. To add a language,
copy `Resources/en.lproj/Localizable.strings` to `Resources/<code>.lproj/`,
translate the values (keep the keys and the `%@`, `%lld` placeholders) and
check it with `-AppleLanguages "(<code>)"`. Secret types (like
`"token do GitHub"`) are in the same file.

## Code style

Plain Swift and AppKit/SwiftUI, no dependencies. Code comments are currently in
Portuguese; comments in English are fine in new code.
