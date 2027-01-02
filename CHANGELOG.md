# Changelog

All notable user-facing changes to **Arc Node Installer** (`arc-node-installer`) are documented in this file.

Releases follow [Semantic Versioning](https://semver.org/) (`vMAJOR.MINOR.PATCH`). When cutting a release, the GitHub Release workflow automatically pulls the matching `## [vX.Y.Z]` section below into **What's Changed** (or falls back to grouped commit bullets if no entry is present).

---

## [Unreleased]

#### Bug Fixes
- Avoided a macOS `nc` EOF race during the local Stratum readiness probe so healthy nodes are detected reliably.

---

## [v1.0.10] - 2027-01-02

#### Bug Fixes
- Auto-detected active `ngrok` TCP tunnel endpoints cleanly and propagated `ARC_TUNNEL_ENDPOINT` into node status updates.

#### Improvements & Release Infrastructure
- Included `arc-node`'s short SHA-256 fingerprint in the GitHub Release notes table alongside `install.sh` and `ArcNodeInstaller.dmg`.
- Mirrored verified release artifacts and notes directly from `johanf11/arc-node-installer` to `buildquietly11/arc-node-installer` without duplicate macOS runner builds.

---

## [v1.0.9] - 2027-01-02

#### Improvements & Documentation
- Updated all user-facing installer, macOS DMG, checksum, fingerprint, and release-note links to the official `buildquietly11/arc-node-installer` repository.

---

## [v1.0.8] - 2027-01-01

#### New Features
- Added DATUM block template presets (`arc-standard`, `core-default`, `knots-filtered`, `max-fees`) with `arc-node preset list` and `arc-node preset set <id>`.
- Updated pool configuration for launch: live `ratum-prime` public key, optional charity split disabled by default, and launch-month fee schedule advertised (`0%` DATUM during launch month).

#### Documentation
- Documented the canonical installer release workflow and one-line pool public key rotation procedure in `AGENTS.md`.

---

## [v1.0.7] - 2027-01-01

#### New Features
- Added the custom orange **Arc Node Installer** app and volume icon to `ArcNodeInstaller.dmg`.

#### Bug Fixes
- Fixed `install.sh` lookup inside the macOS app bundle when Gatekeeper relocates `Arc Node Installer.app`.
- Removed outdated AppleScript timeout wording from the DMG layout.

---

## [v1.0.6] - 2027-01-01

#### New Features
- Launched `install.sh` directly inside Terminal when opening `Arc Node Installer.app` from `ArcNodeInstaller.dmg`.
- Added automated **Cut Release** and official release verification workflows.

---

## [v1.0.5] - 2027-01-01

#### Security & Distribution
- Added short human-readable **Hash Security Fingerprints** (`XXXX XXXX XXXX XXXX`) in `FINGERPRINT` and `checksums.json`, plus automated macOS DMG (`ArcNodeInstaller.dmg`) releases.
- Added automatic mirroring of `main` and semver tags from `johanf11/arc-node-installer` to `buildquietly11/arc-node-installer`.
