# Minimal X

A calm, native macOS app (Swift 6, AppKit, and `WKWebView`) for reading X (formerly Twitter) without browser clutter.

Minimal X wraps the real `https://x.com` web app in a narrow, dark-first Mac window. It hides sidebars, trending panels, and upsells while keeping your personalized "For You" and "Following" feeds, infinite scroll, and media playback working. Because X runs directly inside WebKit, Minimal X needs no Application Programming Interface (API) keys and never scrapes X.

## What's New in 1.4.0

- **Side-by-side columns:** Open up to 5 X columns in one window (`⌘T` to add one on the right, `⌥`-click **New Column** to add one on the left). Each column has its own close button (`×`), and columns beyond your screen width scroll sideways and snap cleanly to column edges. **Open Link in New Window** and `⌘`-click now open X links as a new column to the right.
- **Redesigned per-column toolbar:** Each column has a quiet toolbar with a centered **Home / Notifications / Search** page switcher and X's unread count as a blue badge.
- **Live tabs that never reload:** Switching between Home, Notifications, and Search keeps each tab's live page, scroll position, and history. Posts and profiles stay inside the tab where you opened them. Home belongs to each column, while Notifications and Search are shared app-wide (keeping memory to one page per column plus at most two shared pages). Notifications preloads a few seconds after your feed first appears and refreshes quietly every 5 minutes while hidden on its list; Search loads on first use.
- **Tab-aware session restore:** Quitting now saves every open window with its columns and each column's tabs, then reopens them on the next launch.
- **Synced appearance and legible icons:** X's own theme now follows Minimal X's Dark or Light setting, and each column's toolbar icons adapt to the page's actual brightness so they stay visible on any X theme.
- **No idle auto-refresh and calmer pull-to-refresh:** Idle auto-refresh is gone, and trackpad pull-to-refresh now requires a longer, deliberate pull so accidental scrolls do not reload your feed.

## Features

- **Focused reading columns:** Up to 5 fixed-width (`500pt`) columns side by side in one window (`540pt` minimum height, vertically resizable), each with its own quiet toolbar under a transparent, separator-free titlebar.
- **Clutter hiding (Minimal mode):** Hides the left navigation sidebar, right sidebar (trends and recommendations), Direct Message (DM) drawer, Grok drawer, and navigation or aside links to Grok, Premium, and Verified across logged-in X pages (`/home`, threads, profiles, explore, bookmarks, and notifications).
- **Independent composer hiding:** Hides the inline home composer on `/home` in both Minimal and Full X modes while keeping reply boxes on threads visible.
- **Native X browsing intact:** Keeps "For You" and "Following" tabs, smooth infinite scroll, media playback, and open dialogs working.
- **Instant page switching:** Home, Notifications, and Search stay loaded in live tabs, so switching never reloads or loses your scroll position.
- **Dark-first appearance:** Starts in dark mode before the window appears, aligns X's own theme with your app setting, and supports **Dark**, **Light**, or **Use System Setting**.
- **Deliberate trackpad pull-to-refresh:** Native macOS pull-to-refresh with a progress ring and haptic feedback. It ignores scroll-wheel mice, momentum scrolling, short accidental pulls, horizontal swipes, sign-in routes, and open dialogs.
- **Flash-free loading and stall recovery:** Fades pages in once layout is ready and reloads once if X stalls on its splash screen.
- **Smart Home:** Scrolls smoothly to the top on `/home`, refreshes when already at the top, or returns to `/home` from a thread.
- **Session restore:** Saves every open window, its columns, each column's tabs, and your preferences on quit, then restores them on launch.
- **Instant Full X fallback:** Toggle between Minimal mode and Full X at any time with `⌘⇧M`, or hold Option (`⌥`) while launching to start directly in Full X.

## Install

### Requirements

- **macOS 14 (Sonoma) or newer.**
- **Prebuilt releases:** Apple Silicon (`arm64`) Mac.
- **Building from source:** Xcode or Xcode Command Line Tools with Swift 6 or newer. Install the Command Line Tools with:

```sh
xcode-select --install
```

### Install from Source (Recommended)

Builds from source are not quarantined by macOS Gatekeeper.

```sh
git clone https://github.com/laikrodiz/minimal-x.git
cd minimal-x
./scripts/install.sh
```

You can also run `make install` instead of `./scripts/install.sh`.

By default, the script installs `Minimal X.app` into `/Applications`, or into `~/Applications` if `/Applications` is not writable.

Available options:

- `--dest DIR`: Install `Minimal X.app` into a specific folder.
- `--open`: Launch Minimal X after installation finishes.

Example:

```sh
./scripts/install.sh --dest ~/Applications --open
```

Your X sign-in and app settings stay intact between installs. To update later:

```sh
git pull
./scripts/install.sh
```

If Minimal X is already running during an update, quit it (`⌘Q`) and reopen it to use the new version.

### Install from a Release Zip

Prebuilt release zips target Apple Silicon (`arm64`) Macs.

1. Download `Minimal-X-<version>-macOS-arm64.zip` from [GitHub Releases](https://github.com/laikrodiz/minimal-x/releases).
2. Extract the zip and move `Minimal X.app` into `/Applications` (or `~/Applications`).

Release builds are ad-hoc signed and are **not** notarized by Apple. macOS Gatekeeper blocks a downloaded copy until you allow it in one of two ways:

- Open `Minimal X.app` once, then open **System Settings ▸ Privacy & Security** and click **Open Anyway**.
- Or remove the quarantine attribute in Terminal:

```sh
xattr -dr com.apple.quarantine "/Applications/Minimal X.app"
```

## Using Minimal X

### First Launch and Sign-In

1. Open `Minimal X.app`.
2. Sign in with your X username and password directly on X's web login page. Two-factor authentication (2FA) and interactive security challenges work inside the window.

> [!NOTE]
> Google sign-in often rejects embedded `WKWebView` sessions (`disallowed_useragent`). Platform passkeys (WebAuthn) require Apple browser entitlements that are not available to unsandboxed third-party `WKWebView` apps. Use standard X username and password sign-in instead.

Minimal mode and **Hide Composer** stay off on login, challenge, and `/settings` pages. When sign-in finishes, your feed opens directly with your saved Minimal mode and Hide Composer settings (both are on by default).

### Columns

One window can hold up to 5 X columns side by side, each with its own page, history, scroll position, and toolbar.

- **Add a column:** Click **New Column** in a column's toolbar to add a copy of that column on its right. Option-click (`⌥`) to add it on the left. **File ▸ New Column** (`⌘T`) copies the column you last used.
- **Close a column:** When a window has more than one column, each column shows an **×** button that closes only that column. `⌘W` closes the column you last used (or the window when one column remains). The window's red close button always closes the whole window.
- **Window width and sideways scrolling:** While all columns fit on your screen, the window grows and shrinks by one `500pt` column at a time. Once columns exceed your screen width, the window stays screen-wide and scrolls sideways: swipe sideways over the toolbar row or drag the horizontal scrollbar, and the view snaps to a column edge. Adding a new column scrolls it into view automatically. At 5 columns, **New Column** is dimmed.
- **Opening links:** Right-click **Open Link in New Window** and `⌘`-click open an X link as a new column to the right of its source column (blocked when the window already has 5 columns). Sign-in popups still open as separate windows, and links to other websites open in your default browser.
- **Active column:** Menu-bar commands and keyboard shortcuts act on the column you last clicked.

### Toolbar and Tabs

Each column's toolbar has a small group on the left, a centered page switcher, and a small group on the right:

| Button | Location | Action |
| --- | --- | --- |
| **Close Column** (`×` icon) | Left | Shown when the window has more than one column. Closes this column only; turns red on hover. |
| **Left Panel** (sidebar icon) | Left | Toggles Minimal mode and Full X (`⌘⇧M`). Full-contrast icon means the left panel is shown; dimmed gray icon means it is hidden. |
| **Home** | Page switcher | Shows the Home tab (`⌘⇧H`). Clicking it again runs Smart Home: scrolls to the top on `/home`, refreshes if already at the top, or returns to `/home` from a post. |
| **Notifications** | Page switcher | Shows the Notifications tab (`⌘⇧N`). Clicking it again returns to the notifications list. Displays X's unread count as a blue badge (capped at `99+`, hidden while on Notifications). |
| **Search** | Page switcher | Shows the Search tab, X's `/explore` search page (`⌘⇧F`). Clicking it again returns to the search page. |
| **New Column** (column-with-plus icon) | Right | Adds a copy of this column on its right (`⌘T`); Option-click adds it on the left. |
| **More** (ellipsis icon) | Right | Opens a menu with **Hide Composer**, **Appearance** (Dark / Light / Use System Setting), **Open Current Page in Safari**, **Enable Web Inspector**, and **Clear Local Session…**. |

How tabs work:

- **No reloads on switch:** Each opened tab keeps its own live page, scroll position, and navigation history. Posts and profiles you open stay inside the tab you opened them from. Home only refreshes when you pull to refresh, press `⌘R`, or click **Home** at the top of the feed.
- **Per-column Home, shared Notifications and Search:** Every column has its own Home feed. Notifications and Search are kept as one shared page each across the app and shown in whichever column chooses them. If another column was showing that tab, that column switches back to its Home.
- **Preloading and background refresh:** Notifications preloads in the background 3 seconds after your signed-in feed first appears, so it is ready on your first click. While no column is showing Notifications, it reloads quietly every 5 minutes (only when it is on the notifications list, never while you left it on a post), and it reloads when shown if older than 5 minutes. Search loads the first time you open it and stays loaded afterward.
- **Bounded memory:** Minimal X keeps one page per column plus at most two shared pages, so 5 columns use at most 7 pages.
- **Copying a column or window:** **New Column** (`⌘T`) and **New Window** (`⌘N`) copy the page on screen. From Notifications or Search, they open at Home instead of pulling the shared tab away from its current column.

**Back** (`⌘[`), **Forward** (`⌘]`), **Refresh Feed** (`⌘R`), and **New Window** (`⌘N`) live in the menu bar rather than the toolbar. **Hide Composer** is available in both the **More** menu and the **View** menu.

### Appearance

Minimal X opens in **Dark** mode by default and matches the window background to the page's theme color so launches and reloads stay flash-free.

- Choose **Dark**, **Light**, or **Use System Setting** from **View ▸ Appearance** or a column's **More** menu.
- X's own theme follows your app setting via X's `night_mode` cookie on `.x.com`. In dark mode, Minimal X accepts both of X's dark themes (**Dim** and **Lights Out**).
- Each column's toolbar icons adapt to the actual brightness of the page behind them, so controls stay legible on any X theme.

### Keyboard Shortcuts

| Shortcut | Action | Menu |
| --- | --- | --- |
| `⌘⇧M` | Toggle Minimal Feed Mode / Full X | **View ▸ Minimal Feed Mode** |
| `⌘⇧H` | Home (For You) / Smart Home | **Navigate ▸ Home (For You)** |
| `⌘⇧N` | Notifications | **Navigate ▸ Notifications** |
| `⌘⇧F` | Search (X's search page) | **Navigate ▸ Search** |
| `⌘R` | Refresh Feed | **View ▸ Refresh Feed** |
| `⌘[` / `⌘]` | Back / Forward | **Navigate ▸ Back** / **Forward** |
| `⌘T` | New Column (copy the active column to its right) | **File ▸ New Column** |
| `⌘N` | New Window (open the current page in a new window) | **File ▸ New Window** |
| `⌘⇧O` | Open Current Page in Safari | **Navigate ▸ Open Current Page in Safari** |
| `⌘+` / `⌘-` / `⌘0` | Zoom In / Zoom Out / Actual Size | **View** |
| `⌘W` | Close active column (or the window when one column is left) | **Window ▸ Close** |
| `⌘M` | Minimize window | **Window ▸ Minimize** |
| `⌘Q` | Quit Minimal X | **Minimal X ▸ Quit Minimal X** |

### Session Restore and Clearing Data

- **Automatic session restore:** Quitting Minimal X saves every open window's position, its columns, each column's tabs, and your preferences. The next launch reopens them (sending sign-in, overlay, or external URLs back to `/home`).
- **Clear Local Session:** Choose **Session ▸ Clear Local Session…** or **More ▸ Clear Local Session…** to delete locally stored X cookies, cache, and website data on your Mac and reload the X sign-in page. Minimal X asks for confirmation first. This does not sign you out on other devices.

## Privacy and Data

- **No API keys or separate credential storage:** Minimal X never asks for API keys and never stores your X credentials outside WebKit's standard website data on your Mac.
- **No scraping or unofficial APIs:** X's own web application runs inside WebKit and handles authentication, feed ranking, scrolling, and media directly.
- **No telemetry:** Minimal X sends no analytics or usage data to any server.
- **Local storage only:** X cookies and website data stay on your Mac in WebKit's default data store for bundle identifier `local.minimalx.app` (`~/Library/WebKit/local.minimalx.app/`). App preferences are stored locally in macOS `UserDefaults`.
- **Private system logs:** Page paths and page titles are redacted as `<private>` in macOS unified logs (`subsystem == "local.minimalx.app"`).

## Troubleshooting and Limitations

- **X layout changed or looks broken:** X can update its web markup at any time, which can affect element hiding or layout rules. Press `⌘⇧M` (or click the **Left Panel** button) to switch to Full X without reloading. To start directly in Full X on launch, hold the Option key (`⌥`) while opening Minimal X.
- **Blank screen or stuck X splash logo:** If a page stays on X's splash screen for 8 seconds after loading finishes, Minimal X automatically reloads it once bypassing caches. If it stalls again, a **Retry** banner appears.
- **Stale or stuck sign-in:** Choose **Session ▸ Clear Local Session…** (or **More ▸ Clear Local Session…**) to wipe local X website data and sign in again.
- **Promoted posts remain visible:** Minimal X does not hide promoted posts inside the timeline, because removing timeline items causes height mismatches and scroll jumps in X's virtualized feed.
- **Not affiliated with X:** Minimal X is a personal-use tool. It is not affiliated with, endorsed by, or sponsored by X Corp.

## Building and Testing

Run the unit and WebKit integration tests (WebKit tests require a logged-in graphical macOS session, but no network access):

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

- `Sources/MinimalXCore/` — URL and route policy, column layout, tabs and refresh policy, appearance and cookie alignment, pull-to-refresh state machine, reveal gate, WebKit engine, and bundled web resources (`minimal-rules.json`, `minimal-layout.css`, `minimal-bridge.js`).
- `Sources/MinimalXApp/` — AppKit application delegate, main window controller, column controller, shared tab manager, toolbar controls, menus, banners, and preferences.
- `Tests/` — Unit tests, CSS lint checks, and strict Content Security Policy (CSP) WebKit integration tests.
- `scripts/` — Build (`bundle.sh`), install (`install.sh`), and release packaging (`package.sh`) scripts.
- `docs/` — Project scope ([docs/PROJECT.md](docs/PROJECT.md)), operations ([docs/OPERATIONS.md](docs/OPERATIONS.md)), and system architecture ([docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)).

## License

MIT License. See [LICENSE](LICENSE).
