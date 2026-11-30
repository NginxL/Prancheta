# Security

**English** · [Português](SECURITY.pt-BR.md)

## Supported versions

The `main` branch and the latest release. Releases are built by GitHub Actions
from the tag, with the same `build.sh`, and ship with a signed provenance
attestation (`gh attestation verify`) and the file's SHA-256. You can also
build it on your own machine.

## Reporting a vulnerability

Use GitHub's private reporting: the repository's **Security** tab, **Report a
vulnerability** button. Please don't open a public issue for a security flaw.

## Threat model

A clipboard history gathers in one place everything that went through the
clipboard: passwords, tokens, personal data. Prancheta tries to reduce how much
of that is kept and for how long, without relying on the network.

What it protects against:

- **Other users on the same Mac**: the data folder is 700 and the files 600,
  and the folder can't be a symbolic link or belong to another user.
- **Copies leaving the machine**: the history is excluded from Time Machine
  backups, and secrets put back on the clipboard don't go to Universal
  Clipboard. What arrives from other devices isn't stored (unless you turn the
  option on).
- **Secrets on disk**: recognized credentials and anything from password
  managers aren't stored; secrets expire after 15min and disappear when the
  screen locks.
- **Code injection into the process with Accessibility**: hardened runtime,
  a signature self-check on launch and a permission tied to each build's
  CDHash.
- **Unwanted pastes**: the automatic ⌘V only happens through the shortcut,
  into the app where the panel was opened, with the same content you picked;
  other processes can't open the panel in the background.
- **Hostile copied content**: detector regexes run in linear time, images are
  only decoded if PNG, JPEG or plain TIFF, there are size and rate limits, and
  reading happens off the main thread.

What it doesn't protect against:

- **A program running as your user (or as root)**: it can read the data
  folder, the clipboard and the app's memory. The history has no encryption of
  its own; protection at rest is FileVault's.
- **Secrets in a format the detector doesn't know**: passphrases made of
  common words, short passwords, secrets inside images. Those go to disk as
  regular items.
- **Screen capture on macOS 15.4 and later**: the panel asks to stay out of
  captures, but ScreenCaptureKit, mirroring and AirPlay may show it.
- **Local APFS snapshots and third-party backups**: they don't honor the Time
  Machine exclusion, and deleting an item isn't a secure erase.
- **Password manager browser extensions**: they can't be recognized by source
  app.
- **Apple notarization**: the app has no Developer ID or notarization. Trust in
  the downloaded binary comes from the provenance attestation and the open
  source code, and the first launch has to be allowed manually.
