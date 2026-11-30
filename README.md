# Prancheta

**English** · [Português](README.pt-BR.md)

[![CI](https://github.com/victorarthae/Prancheta/actions/workflows/ci.yml/badge.svg)](https://github.com/victorarthae/Prancheta/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/victorarthae/Prancheta)](https://github.com/victorarthae/Prancheta/releases/latest)
[![Build provenance](https://img.shields.io/badge/build-provenance%20attested-2ea44f)](https://github.com/victorarthae/Prancheta/attestations)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-blue)
[![License: MIT](https://img.shields.io/badge/license-MIT-green)](LICENSE)

![Prancheta: privacy-first clipboard history for macOS](docs/images/hero.png)

A privacy-first clipboard history for macOS, in the spirit of Windows + V. It
lives in the menu bar, keeps everything you copy (text, rich text, links,
images and files) and, with a shortcut, opens a panel where you pick what goes
back to the clipboard and gets pasted right where your cursor is.

What sets it apart: **it recognizes passwords, tokens and keys and never
writes them to disk.** They stay in memory only, masked, and expire on their
own. ("Prancheta" is Portuguese for "clipboard".)

<p align="center">
  <img src="docs/images/panel-light.png" width="400" alt="Prancheta panel in light mode, with a GitHub token and a database URL masked as in memory only">
  <img src="docs/images/panel-dark.png" width="400" alt="Prancheta panel in dark mode">
</p>

## Usage

| Key | What it does |
| --- | --- |
| ⇧⌘V | Opens/closes the history (configurable in the menu bar) |
| ↑ ↓, PgUp, PgDn | Moves through the list |
| ↩ or click | Puts the item on the clipboard and pastes it into the current app |
| ⇧↩ | Pastes as plain text (no formatting; for files, pastes the quoted paths) |
| ⌘1 to ⌘9 | Pastes the item at that position |
| ⌘P | Pins/unpins the item (pinned items survive "Clear History" and the limit) |
| ⌘⌫ | Deletes the item (unpin first; with text in the search field, clears the search) |
| ⇥ | Switches between All and Pinned |
| typing | Searches the history (ignores case and accents) |
| esc | Clears the search; with an empty search, closes the panel |

A keyboard pick happens when you release the key, and keys and clicks in the
first 0.3s after the panel opens are ignored, so a ↩ you were already typing
doesn't pick an item by accident. The shortcut and ⌘V follow your keyboard
layout (on Dvorak, for example, the physical V key is a different one).

The interface is available in English and Portuguese, following your Mac's
language.

Opening the app again (Spotlight, Launchpad, Finder) also shows the panel. In
that case the chosen item only goes to the clipboard, without pasting: the
automatic ⌘V is reserved for the shortcut.

From the menu bar you can pause capture, turn secret protection on or off,
save or skip items from other devices, change the shortcut (⇧⌘V, ⌥⌘V, ⌃⌘V,
⌃⌥V), choose how many items to keep (25, 50, 100 or 200), open at login and
clear the history. Clearing, lowering the limit and turning off protection ask
for confirmation.

## Secrets

When copied text looks like a credential, Prancheta keeps the item **in memory
only**: it never goes to disk, shows up in the panel with a key icon and masked
content (only the prefix of well-known formats, like `ghp_••••••••`, or
nothing at all), with its type and size in the details, and it can't be
pinned. The detector looks at every item in the copy and every representation
(text, HTML, RTF, URL), not just the main text.

Secrets disappear from the history 15min after being copied, when the screen
locks, when the Mac goes to sleep and when the app quits. When pasted back, a
secret is marked as concealed (so other clipboard managers don't store it),
stays on this Mac only (out of Universal Clipboard) and is cleared from the
clipboard after 60s, unless something else was copied in the meantime.

It recognizes:

- private keys: PEM and OpenSSH, PuTTY, SSH2, OpenVPN, age and base64 PEM
  (like a kubeconfig's `client-key-data`);
- tokens and keys with their own format: AWS, GitHub, GitLab, Slack, Google,
  Stripe, npm, Vault, Rancher, Azure, Docker, Grafana, Atlassian, Sentry,
  `sk-...` keys, JWTs and webhooks (Slack, Teams, Discord, Telegram);
- `Authorization` and `Cookie` headers, URLs with user and password
  (`postgres://app:password@host`), signed URLs and Oracle connection strings;
- config assignments (`.env`, YAML, JSON, XML, Kubernetes `name`/`value`,
  `setPassword("...")`);
- passwords on the command line (`mysql -p...`, `curl -u user:password`,
  `sshpass -p`, `docker login -p`, `--password ...` and more);
- card numbers (checking the Luhn digit);
- standalone values that look like credentials: randomly generated text,
  `Company@2026`-style passwords and hex strings of 32 digits or more.

Measured against a corpus of 370 credential formats with fake values, it
catches 95% of them. Commit hashes and other random identifiers look exactly
like an API key, so they also stay in memory only: when in doubt, Prancheta
errs on the safe side. Detection is still heuristic, and passphrases made of
common words or short passwords go through as regular text. For those, use
"Pause Capture" or delete the item with ⌘⌫.

When you turn protection on (or update to a version with a better detector),
the full text of the history already on disk is analyzed, and anything that
looks like a secret is removed from disk. Pinned items are left alone; once
unpinned, they get analyzed too.

Anything copied from a password manager stays out of the history, even when
the app doesn't mark it as concealed (Apple's don't). This covers Passwords
(including its menu bar icon), Keychain Access, System Settings, 1Password,
Bitwarden, KeePassXC, KeeWeb, LastPass, Dashlane, Enpass, Proton Pass, Keeper,
Strongbox, NordPass and RoboForm. Since the clipboard is read every 0.4s,
anything copied up to 1.5s after leaving one of them is skipped too. Their
browser extensions can't be recognized by source app: there, protection
depends on the extension marking the content as concealed, or on the detector.

## Other devices

What you copy on your iPhone, iPad or another Mac arrives here through
Universal Clipboard and can still be pasted with ⌘V, but it doesn't go into
the history. To keep those items too, turn on "Save Items From Other Devices"
in the menu.

## Accessibility permission

To **paste automatically** after you pick an item, the app sends a ⌘V, and
macOS only allows that with the Accessibility permission (System Settings >
Privacy & Security > Accessibility). It lets the app send keystrokes and read
the text cursor position in other apps, which is why it's optional: without
it, the chosen item only goes to the clipboard and you paste with ⌘V, and the
panel opens next to the mouse instead of the text cursor.

The ⌘V is only sent if keyboard focus is back in the app where the panel was
opened, if the clipboard still holds the chosen item, and after modifier keys
are released. On launch the app checks its own signature; if any file inside
it was changed, it warns you and won't paste automatically.

Since the app is signed locally (ad-hoc), the permission is tied to that
build's signature (CDHash). `./build.sh --install` resets the old permission
and prints the new build's CDHash. Before granting it again, check that it
matches the installed app:

```bash
codesign -dvvv /Applications/Prancheta.app 2>&1 | grep CDHash
```

To revoke the permission:

```bash
tccutil reset Accessibility local.prancheta
```

## Download

The ready-made app is under [Releases](https://github.com/victorarthae/Prancheta/releases).
It's built by GitHub Actions from the tag's public source code and published
with a signed provenance attestation that ties the file to that commit.
Before opening it, verify it (with the [GitHub CLI](https://cli.github.com)):

```bash
gh attestation verify Prancheta-v*.zip --repo victorarthae/Prancheta
shasum -a 256 -c SHA256SUMS.txt
```

The app is signed locally (ad-hoc, with hardened runtime), without an Apple
Developer ID or notarization. After unzipping it and moving it to
/Applications, macOS blocks the first launch: go to System Settings > Privacy
& Security and click Open Anyway. If you'd rather not allow an app from
outside the App Store, build it yourself as shown below.

## Build and install

Only the Xcode Command Line Tools are needed (`xcode-select --install`).

```bash
./build.sh            # builds build/Prancheta.app
./build.sh --install  # builds, copies to /Applications and opens it
swift test            # tests for the detector, reading and the index
```

`build.sh` compiles in release mode, strips rpaths and debug symbols, signs
with hardened runtime, verifies the signature and refuses to run as root.
Read the diff before rebuilding code that isn't yours: the new build is the
one that will get the Accessibility permission.

The debug build (`swift build`) accepts two test hooks that don't exist in the
release build: the `PRANCHETA_DATA_DIR` variable (absolute path to a separate
data folder) and `--snapshot /path/out.png [--dark] [--wait seconds]`, which
saves a preview of the panel and quits (with `--wait`, it captures the
clipboard for that long before the preview). It has no hardened runtime and,
when run from the terminal, inherits the terminal's permissions: don't give
Accessibility to the terminal to test pasting, use build.sh.

## Privacy and security

- The history stays on your Mac only, in `~/Library/Application Support/Prancheta/`.
  The folder is accessible only to your user (700, files 600), can't be a
  symbolic link and is excluded from Time Machine backups. Local APFS
  snapshots and third-party backup tools don't honor that exclusion, and
  deleting an item isn't a secure erase.
- The app makes no network connections. What goes back to the clipboard
  follows macOS rules, including Universal Clipboard, except for secrets.
- Items marked as concealed by the source app (the
  `org.nspasteboard.ConcealedType` convention, used by password managers like
  1Password and KeePassXC) are **not** stored. Recognized secrets stay in
  memory only (see [Secrets](#secrets)).
- The rest of the history is stored without its own encryption (protection at
  rest is FileVault's). A program running as your user can read those files.
  To swap an item's content, it would have to match the digest saved at
  capture time: the app checks every item before pasting and refuses anything
  that was changed.
- The app asks the system to keep the panel out of screenshots and screen
  sharing. On macOS 15.4 and later, apps using ScreenCaptureKit, mirroring and
  AirPlay may still show it: don't open the history while sharing your screen.
- Copied images only reach the system decoder (for thumbnails and dimensions)
  if they're PNG, JPEG or plain TIFF. Other formats are stored and pasted,
  without a thumbnail.
- Unpinned items take up at most 500MB; the oldest go first. An app that
  writes to the clipboard nonstop gets throttled: after 15 captures in a row,
  capture stops until the clipboard stays unchanged for 3s.
- The source app shown is the one in front when the copy happened (or the one
  the app itself declares), not proof of who copied it.
- The app is signed with hardened runtime, which blocks library injection into
  the process that holds the Accessibility permission.
- If the history index goes missing or becomes unreadable, in whole or in
  part, the app rebuilds the list from the items on disk (pinned items come
  back through `pins.json`) and never deletes items before it manages to
  write the new index.

See also [SECURITY.md](SECURITY.md).

## Uninstall

```bash
pkill -x Prancheta
rm -rf /Applications/Prancheta.app "$HOME/Library/Application Support/Prancheta"
defaults delete local.prancheta
tccutil reset Accessibility local.prancheta
```

If you turned on "Open at Login", turn it off in the menu first (or remove it
in System Settings > General > Login Items).

## Structure

```
Sources/Prancheta/
  AppDelegate.swift       entry point, menu bar, item picking
  ClipboardMonitor.swift  watches the clipboard (changeCount)
  Pasteboard.swift        reads/writes NSPasteboard, classifies, makes thumbnails
  HistoryStore.swift      in-memory history and disk persistence
  PanelController.swift   floating panel, position and keyboard shortcuts
  HistoryView.swift       SwiftUI interface
  HotKey.swift            global shortcut (Carbon)
  Accessibility.swift     simulated ⌘V, text cursor and keyboard layout
  SecretDetector.swift    recognizes credentials and masks the preview
  Settings.swift          preferences
Resources/                Info.plist and translations (en.lproj, pt-BR.lproj)
Tests/PranchetaTests/     tests (swift test)
scripts/make-icon.swift   generates the icon
build.sh                  builds, signs and assembles the .app
```

## Contributing

Issues, translations and pull requests are welcome: see [CONTRIBUTING.md](CONTRIBUTING.md)
and the [changelog](CHANGELOG.md).

## License

[MIT](LICENSE).
