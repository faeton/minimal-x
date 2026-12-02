# Minimal X

A small native macOS app (Swift 6, AppKit, and `WKWebView`) for reading your X (formerly Twitter) "For You" feed without clutter.

<!-- Screenshot placeholder: ![Minimal X screenshot](docs/screenshot.png) -->

## Why Minimal X

Reading X in a regular browser brings sidebars, trending panels, and upsells into view. Official X APIs (Application Programming Interfaces) do not provide the personalized recommended home timeline for small desktop clients. Unofficial scraping breaks under anti-bot checks and risks account locks.

Minimal X wraps the real `https://x.com` web app in a calm, narrow macOS window. You sign in through X's normal web login inside WebKit, and Minimal X hides surrounding clutter without breaking infinite scroll or media playback.

## Features

- **Focused reading window:** Fixed `500pt` width (vertically resizable, `540pt` minimum height) with a transparent, separator-free titlebar and quiet icon-only toolbar.
- **Clutter hiding (Minimal mode):** Hides the left navigation sidebar, right sidebar (trends and recommendations), Direct Message (DM) drawer, Grok drawer, and navigation or aside links to Grok, Premium, and Verified across logged-in X pages (`/home`, threads, profiles, explore, bookmarks, and notifications).
- **Independent composer hiding:** Hides the inline home composer on `/home` in both Minimal and Full X modes while keeping reply boxes on threads visible.
- **Native X browsing intact:** Keeps the "For You" and "Following" tabs, smooth infinite scroll, media playback, and open dialogs working.
- **Dark mode by default:** Uses dark appearance before the window appears, matches the window background to the page theme color, seeds X's `night_mode=2` cookie when none exists, and supports **Dark**, **Light**, or **Use System Setting**.
- **Trackpad pull-to-refresh:** Native macOS trackpad pull-to-refresh with a progress ring and haptic feedback. It ignores scroll-wheel mice, momentum scrolling, short accidental pulls, and horizontal swipes.
- **Idle auto-refresh:** Refreshes each window after 5 minutes without keyboard, mouse, or trackpad input in that window. It waits while a dialog is open, a field or composer contains typed text, audible media is playing, or an authentication page is open.
- **Flash-free loading and stall recovery:** Fades the page in after the layout is ready and reloads once if X stalls on its splash screen.
- **Smart Home:** Scrolls smoothly to the top on `/home`, refreshes when already at the top, or returns to `/home` from threads.
- **Multiple windows and session restore:** Opens duplicate pages or new-window links in matching `500pt` windows. Quitting saves open windows and preferences, and the next launch reopens them.
- **Instant Full X fallback:** Toggle between Minimal mode and Full X at any time with `⌘⇧M`, or hold Option (`⌥`) while launching to start directly in Full X.

## Requirements

- macOS 14 (Sonoma) or newer.
- To install from source: Xcode or Xcode Command Line Tools with Swift 6 or newer. Install the Command Line Tools with:

```sh
xcode-select --install
```

## Install from Source (Recommended)

Builds from source are not quarantined by macOS Gatekeeper.

```sh
git clone https://github.com/laikrodiz/minimal-x.git
cd minimal-x
./scripts/install.sh
```

You can also run `make install` instead of `./scripts/install.sh`.

By default, the script installs `Minimal X.app` into `/Applications`, or into `~/Applications` when `/Applications` is not writable.

Available install options:

- `--dest DIR`: Install `Minimal X.app` into a specific folder.
- `--open`: Launch Minimal X after installation finishes.

Example:

```sh
./scripts/install.sh --dest ~/Applications --open
```

Your X sign-in and app settings are kept between installs. To update later:

```sh
git pull
./scripts/install.sh
```

If Minimal X is already running during an update, quit it (`⌘Q`) and reopen it to use the new version.

## Install from a Release Zip

Release builds target Apple Silicon (`arm64`) Macs.

1. Download `Minimal-X-<version>-macOS-arm64.zip` from [GitHub Releases](https://github.com/laikrodiz/minimal-x/releases).
2. Extract the zip file and move `Minimal X.app` into `/Applications` (or `~/Applications`).

Release builds are ad-hoc signed and are **not** notarized by Apple. macOS Gatekeeper blocks a downloaded copy until you allow it using one of these methods:

- Open `Minimal X.app` once, then go to **System Settings ▸ Privacy & Security** and click **Open Anyway**.
- Or remove the quarantine attribute in Terminal:

```sh
xattr -dr com.apple.quarantine "/Applications/Minimal X.app"
```

## Usage

### First Launch and Sign-In

1. Open `Minimal X.app`.
2. Sign in with your X username and password directly on X's web login page. Two-factor authentication (2FA) and interactive security challenges work inside the window.

> [!NOTE]
> Google sign-in often rejects embedded `WKWebView` sessions (`disallowed_useragent`). Platform passkeys (WebAuthn) require Apple browser entitlements that are not available to unsandboxed third-party `WKWebView` apps. Use standard X username and password sign-in instead.

Minimal mode and Hide Composer stay off on login, challenge, and `/settings` routes. When sign-in finishes, your feed opens directly in your saved Minimal mode and Hide Composer settings. Both are on by default.

### Toolbar Buttons

From left to right in the titlebar:

| Button | Location | Action |
| --- | --- | --- |
| **Left Panel** (sidebar icon) | Top left | Toggle Minimal mode and Full X (`⌘⇧M`). Bright icon means the left panel is shown; dimmed grey icon means it is hidden. |
| **Home** (house icon) | Top left | Smart Home (`⌘⇧H`). Scrolls to the top on `/home`, refreshes if already at the top, or returns to `/home` from threads. |
| **Composer** (square-and-pencil icon) | Top right | Toggle **Hide Composer** on `/home`. Bright icon means the composer is shown; dimmed grey icon means it is hidden. Showing the composer while scrolled down scrolls `/home` to the top. |
| **Notifications** (bell icon) | Top right | Open Notifications (`⌘⇧N`). Switches through X's in-page router when available. |
| **New Window** (plus-circle icon) | Top right | Duplicate the current page in a new `500pt` window (`⌘N`). |
| **More** (ellipsis-circle icon) | Top right | Menu for **Hide Composer**, **Appearance** (Dark / Light / Use System Setting), **Open Current Page in Safari**, **Enable Web Inspector**, and **Clear Local Session…**. |

Back (`⌘[`), Forward (`⌘]`), and Refresh (`⌘R`) are in the menu bar rather than the toolbar.

### Keyboard Shortcuts

| Shortcut | Action | Menu |
| --- | --- | --- |
| `⌘⇧M` | Toggle Minimal Feed Mode / Full X | **View ▸ Minimal Feed Mode** |
| `⌘⇧H` | Home (For You) / Smart Home | **Navigate ▸ Home (For You)** |
| `⌘⇧N` | Notifications | **Navigate ▸ Notifications** |
| `⌘R` | Refresh Feed | **View ▸ Refresh Feed** |
| `⌘[` / `⌘]` | Back / Forward | **Navigate ▸ Back** / **Forward** |
| `⌘N` | New Window (duplicate current page) | **File ▸ New Window** |
| `⌘⇧O` | Open Current Page in Safari | **Navigate ▸ Open Current Page in Safari** |
| `⌘+` / `⌘-` / `⌘0` | Zoom In / Zoom Out / Actual Size | **View** |
| `⌘W` / `⌘M` / `⌘Q` | Close Window / Minimize / Quit | **Window** / **Minimal X** |

### Start in Full X

Hold the Option key (`⌥`) while launching Minimal X to start directly in Full X mode.

### Clear Local Session

Choose **Session ▸ Clear Local Session…** (or **More ▸ Clear Local Session…**) to remove locally stored X cookies, cache, and website data on your Mac and reload the X sign-in page. Minimal X asks for confirmation before clearing data. This action does not sign you out on other devices.

## Privacy and Security

- **No API keys or separate credential storage:** Minimal X does not ask for API keys and does not store your X credentials outside WebKit's standard website data on your Mac.
- **No scraping or unofficial APIs:** X's own web application runs inside WebKit and handles authentication, feed ranking, scrolling, and media directly.
- **No telemetry:** Minimal X does not send analytics or usage data to any server.
- **Local WebKit session storage:** X cookies and website data live on your Mac in WebKit's default data store for bundle identifier `local.minimalx.app` (`~/Library/WebKit/local.minimalx.app/`). App preferences are saved locally in macOS `UserDefaults`.
- **Private system logs:** Page paths and page titles are redacted as `<private>` in macOS unified logs (`subsystem == "local.minimalx.app"`).

## Development

### Common Commands

Run the unit and WebKit integration tests (WebKit tests require a logged-in graphical macOS session, but do not require network access):

```sh
swift test
# or
make test
```

Build and ad-hoc sign `dist/Minimal X.app`:

```sh
./scripts/bundle.sh
# or
make
```

Build a release zip (`dist/Minimal-X-<version>-macOS-<arch>.zip`) and its `.sha256` checksum:

```sh
./scripts/package.sh
# or
make package
```

Remove `.build` and `dist`:

```sh
make clean
```

### Project Layout

- `Sources/MinimalXCore/` — URL and route policy, appearance and cookie seeding, pull-to-refresh state machine, reveal gate, WebKit engine, and bundled web resources (`minimal-rules.json`, `minimal-layout.css`, `minimal-bridge.js`).
- `Sources/MinimalXApp/` — AppKit application delegate, main window controller, toolbar, menus, banners, and preferences.
- `Tests/` — Unit tests, CSS lint checks, and strict-CSP (Content Security Policy) WebKit integration tests.
- `scripts/` — Build (`bundle.sh`), install (`install.sh`), and release packaging (`package.sh`) scripts.
- `docs/` — Project scope ([docs/PROJECT.md](docs/PROJECT.md)), operations ([docs/OPERATIONS.md](docs/OPERATIONS.md)), and system design ([docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)).

For system architecture and safety boundaries, see [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Limitations and Disclaimer

- X can change its web markup at any time, which can break element hiding or layout rules. If the layout breaks, press `⌘⇧M` (or click the Left Panel button) to switch to Full X without reloading, or hold Option (`⌥`) at launch.
- Promoted posts inside the timeline are not hidden, because removing timeline items causes height mismatches and scroll jumps in X's virtualized feed.
- Minimal X is a personal-use tool. It is not affiliated with, endorsed by, or sponsored by X Corp.

## License

MIT License. See [LICENSE](LICENSE).
