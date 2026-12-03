# Operations

## Status

Active

## Maintenance Owner

Lead

## Purpose and Target

Build, ad-hoc sign, verify, install, package, and launch the self-contained macOS application bundle `dist/Minimal X.app` from the repository root on macOS 14.0+.

## Canonical Command

Build and install from a clone (same as `make install`):

```sh
./scripts/install.sh            # into /Applications, or ~/Applications if not writable
./scripts/install.sh --dest DIR --open
```

Build the bundle only (same as `make`):

```sh
./scripts/bundle.sh
```

Build a release zip and SHA-256 checksum for GitHub Releases (same as `make package`):

```sh
./scripts/package.sh            # dist/Minimal-X-<version>-macOS-<arch>.zip(.sha256)
```

Launch the built app:

```sh
open "dist/Minimal X.app"
```

Run automated verification tests:

```sh
swift test
```

## Inputs and Defaults

- Repository root: current working directory containing `Package.swift`, `Sources/MinimalXCore/Resources/`, and `scripts/bundle.sh`.
- Default build configuration: SwiftPM `release` build for the host macOS architecture (`arm64`).
- Default bundle metadata: `CFBundleName = Minimal X`, `CFBundleIdentifier = local.minimalx.app`, `CFBundleShortVersionString = 1.4.0`, `LSMinimumSystemVersion = 14.0`, ad-hoc code signature (`codesign --force --sign -`).
- Default runtime appearance: Dark (`MinimalXAppearance.dark`), configurable in **View ▸ Appearance** (Dark / Light / Use System Setting).

## Outputs and Artifacts

- Installed app (install script): `/Applications/Minimal X.app`, `~/Applications/Minimal X.app`, or `--dest DIR`. The script copies beside the target and then swaps, so a failed copy keeps the previous install.
- Release zip (package script): `dist/Minimal-X-<version>-macOS-<arch>.zip` made with `ditto` (keeps the signature) plus `.sha256`. The app is ad-hoc signed, not notarized: Gatekeeper blocks a downloaded copy until the user allows it in **System Settings ▸ Privacy & Security** or runs `xattr -dr com.apple.quarantine "/Applications/Minimal X.app"`. Builds from source are not quarantined.
- Launchable bundle: `dist/Minimal X.app`
  - Executable: `dist/Minimal X.app/Contents/MacOS/MinimalX`
  - Bundled web assets: `dist/Minimal X.app/Contents/Resources/minimal-rules.json`, `minimal-layout.css`, `minimal-bridge.js`
  - App icon: `dist/Minimal X.app/Contents/Resources/AppIcon.icns`
  - Bundle manifest: `dist/Minimal X.app/Contents/Info.plist`
  - Ad-hoc signature: `dist/Minimal X.app/Contents/_CodeSignature/CodeResources`
- Persistent runtime web session (created on first run by WebKit): `~/Library/WebKit/local.minimalx.app/`

## Prerequisites

- macOS 14.0 or newer with Xcode Command Line Tools / Xcode providing Swift 6+ (`swift`, `sips`, `iconutil`, `plutil`, `codesign`). `bundle.sh` checks these first and names the fix when one is missing.
- Graphical macOS user session for `WebKitIntegrationTests` and app launch verification.
- Network access to `https://x.com` for live X sign-in and smoke checks.

## Steps

1. Run automated unit, CSS lint, pull-to-refresh, cookie-seeding, and strict-CSP WebKit integration tests:
   ```sh
   swift test
   ```
2. Build, package, validate, and ad-hoc sign the release bundle:
   ```sh
   ./scripts/bundle.sh
   ```
3. Verify manifest and code signature directly on the output bundle:
   ```sh
   plutil -lint "dist/Minimal X.app/Contents/Info.plist"
   codesign --verify --strict --verbose=2 "dist/Minimal X.app"
   ```
4. Launch the app directly, or copy `dist/Minimal X.app` to `/Applications` (or a temporary folder outside the repository) and open it:
   ```sh
   open "dist/Minimal X.app"
   ```
5. Optional diagnostics: inspect runtime navigation logs via macOS unified logging (page paths and titles are redacted as `<private>`):
   ```sh
   log show --style compact --last 2m --predicate 'subsystem == "local.minimalx.app"'
   ```

## Success

- `swift test` exits `0` with all 56 tests across 4 suites passing. The tests need a graphical login session (WebKit) but not network access.
- `./scripts/bundle.sh` exits `0` and prints `Built launchable app: .../dist/Minimal X.app`.
- `plutil -lint` reports `OK`.
- `codesign --verify --strict --verbose=2` reports `valid on disk` and `satisfies its Designated Requirement`.
- Opening an isolated copy outside the build directory launches `"Minimal X"` as a dark-default foreground Dock app, starts the WebKit engine with `appearance=dark` and `bundle=local.minimalx.app`, and loads `https://x.com` without an unsupported-browser error, logging `composerHidden=true` before `Reveal`.

## Failure and Recovery

- **Missing source asset or build error:** `./scripts/bundle.sh` stages into a temporary directory under `dist/.staging-*` and removes it on exit, leaving any previous `dist/Minimal X.app` intact. Fix the reported error and rerun `./scripts/bundle.sh`.
- **Signature verification failure:** Do not launch the bundle. Remove `dist/Minimal X.app` and rerun `./scripts/bundle.sh` so signing runs on a clean bundle.
- **X layout drift at runtime:** Press `⌘⇧M` (or click the Minimal toggle icon in the toolbar) to switch immediately to Full X without reloading. Hold the Option key (`⌥`) while launching to start directly in Full X.
- **Corrupted or stale login state:** Use **Session ▸ Clear Local Session…** (or the toolbar `...` menu) to delete local `WKWebsiteDataStore` data, re-seed dark `night_mode` when dark mode is active, and reload X sign-in.

## Last Verified

- Date: 2026-12-02
- Host: macOS 27.2.1 (arm64), Xcode 27.2, Swift 6.4.2
- Verified: V1.4 (`1.4.0`) `./scripts/bundle.sh`, `./scripts/package.sh`, `swift test` (56/56), `codesign --verify --strict` of the unzipped release app, and an isolated-copy live launch against `https://x.com` (shared Notifications preload, Search on first use, tab switching without new page loads).
- Verified: V1.3 (`1.3.0`) `./scripts/bundle.sh`, `swift test` (49/49), `plutil -lint`, `codesign --verify --strict --verbose=2`, and isolated-copy live launch smoke test against `https://x.com`.
- Verified: `./scripts/install.sh --dest <scratch>` and `./scripts/package.sh` from a copy of only the git-publishable files (fresh-clone equivalent); the unzipped release app passes `codesign --verify --strict`.
