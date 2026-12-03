# Minimal X

## Problem and User

A macOS user wants to read their personalized recommended ("For You") X (formerly Twitter) feed in a fast, calm, dark-first Mac app without browser clutter, sidebars, trending panels, or upsells.
Official X APIs do not provide the personalized recommended home timeline for small desktop clients, and unofficial GraphQL scraping breaks under anti-bot checks and risks account locks.

## Intended Outcome and Value

Deliver a small, launchable native macOS `.app` bundle (`Minimal X.app`) that lets the user sign in through the standard X web UI and read their recommended home feed and threads with smooth infinite scroll, default dark mode, and native trackpad pull-to-refresh.

Expected value: lower visual noise and first-party Mac feel during daily reading while preserving native X login, persistent sessions, infinite scroll, media playback, and instant fallback to Full X when needed.

## Find a topic

- System structure and trust boundaries: [docs/ARCHITECTURE.md](ARCHITECTURE.md)
- Origin, route, thread, and overlay policy: [Sources/MinimalXCore/XURLPolicy.swift](../Sources/MinimalXCore/XURLPolicy.swift)
- Default dark appearance and `night_mode` cookie seeding: [Sources/MinimalXCore/MinimalXAppearance.swift](../Sources/MinimalXCore/MinimalXAppearance.swift)
- Native trackpad pull-to-refresh state machine: [Sources/MinimalXCore/PullToRefreshTracker.swift](../Sources/MinimalXCore/PullToRefreshTracker.swift)
- Safari-aligned WebKit user-agent resolution: [Sources/MinimalXCore/UserAgentProvider.swift](../Sources/MinimalXCore/UserAgentProvider.swift)
- Bundled resource lookup: [Sources/MinimalXCore/ResourceLoader.swift](../Sources/MinimalXCore/ResourceLoader.swift)
- Content-blocker hiding rules and horizontal-only layout CSS: [Sources/MinimalXCore/Resources/minimal-rules.json](../Sources/MinimalXCore/Resources/minimal-rules.json), [Sources/MinimalXCore/Resources/minimal-layout.css](../Sources/MinimalXCore/Resources/minimal-layout.css)
- Build, sign, and launch procedures: [docs/OPERATIONS.md](OPERATIONS.md)

## Scope

### In

- Native macOS AppKit shell (`NSApplicationDelegate` + autosaved `NSWindowController`) whose window holds one to five `500pt` columns side by side (`ColumnController`; the window is as many columns wide as fit on its screen, and extra columns scroll sideways in an `NSScrollView` that snaps to column edges, scrolled by swiping over the toolbar row or the scroller, since swipes over a page stay X's Back/Forward gesture; a new column scrolls into view and the traffic-light inset follows the leftmost visible column; vertical resizing, `540pt` minimum height) under a transparent separator-free titlebar. An empty compact `NSToolbar` makes the titlebar `40pt` tall so the traffic lights line up with the column bars. Each column has its own quiet bar: Close Column `xmark` (shown only when the window has more than one column; red on hover) and the Left Panel toggle `sidebar.left` on the left; a centered fixed-width page switcher (`PageSwitcherView`; a layer-drawn highlight slides to the current segment while segments resize and labels cross-fade on one 0.32s ease-out, Reduce Motion skips it, and the highlight follows the selected tab) with Home `house`, Notifications `bell`, and Search `magnifyingglass` (X's `/explore` search page) as tabs. Each opened tab keeps a live web view, so switching cross-fades (0.18s) to a page that never reloads and keeps its scroll and history. Pages opened inside a tab stay in it; `XPageSection.tab(for:)` maps a restored or copied page to its tab (other pages go to Home). Home is the column's own page; Notifications and Search are one app-wide page each (`SharedTabPages`), lent to the column that shows them while the previous holder falls back to Home. Notifications preloads hidden 3s after the first signed-in Home feed reveals and, while hidden on its list, reloads every 5 min (`NotificationsRefreshPolicy`; also on show when stale); Search starts on first use. Memory is one page per column plus at most two shared pages. New Column and ⌘N from a shared tab open at Home (`XPageSection.pageForCopy`) and shows X's unread count from the page title (`XPageTitle`, capped at 99+, hidden on Notifications); and New Column `rectangle.portrait.badge.plus` (adds a copy of the column's page on its right, Option-click on its left; ⌘T; up to 5 columns per window, then blocked and dimmed) and More `ellipsis` on the right. Buttons show a soft rounded fill on hover. The Left Panel toggle keeps one icon and shows state by brightness, white when shown and grey when hidden; Hide Composer lives in the More and View menus; no Back or Refresh buttons, which stay in the menu bar as ⌘[ and ⌘R. Each column keeps its own page, history, scroll, banner, 2pt loading progress hairline, and pull-to-refresh ring. Menu commands act on the last-clicked column; ⌘W closes that column while more than one is open, and the red close button closes the window. Flash-free `RevealGate` fade-in on cold launch and reloads, and separate `500pt` windows for ⌘N. X links opened in a new window (context menu Open Link in New Window, `target=_blank`, ⌘-click) open as a new column right of their source column (`XPopupDecision.openInNewColumn`; blocked at 5 columns); sign-in popups (auth hosts, `about:blank`, no URL) stay real popup windows that keep `window.opener`.
- Default dark mode (`MinimalXAppearance.dark`) applied to `NSApp.appearance` before window creation, synced to `WKWebView.themeColor`, with **View ▸ Appearance** (Dark / Light / Use System Setting). Each column load aligns X's `night_mode` cookie on `.x.com` with that setting (`XThemeCookieManager.alignNightModeCookie`: Dark writes `2` unless X is already Dim `1` or Lights Out `2`; Light writes `0`), and each column's toolbar resolves its icon colors against the page's actual brightness so they stay visible on any X theme.
- Standard X web login (username/password, 2FA, and interactive challenges handled directly by the user) plus `WKUIDelegate` popup windows preserving `window.opener` for supported OAuth flows.
- Virtualizer-safe, CSP-proof minimalist presentation layer active across logged-in X browsing pages (`/home`, single-post threads, user profiles, explore, bookmarks, notifications), while preserving active state on photo/video/compose overlays and staying off on auth, challenge, and `/settings` routes:
  - Injects configuration and bridge scripts at `.atDocumentStart` so `html[data-xmin="on"]` and horizontal layout CSS apply before first paint on eligible routes (never on auth, settings, root, or Full X), with a bounded provisional window that drops immediately if signed-out, password, or challenge markers appear.
  - Hides left navigation sidebar, right sidebar, DM drawer, Grok drawer, nav/aside Grok/Premium/Verified links, using `WKContentRuleList` (`css-display-none`) scoped to `html[data-xmin="on"]`. **Hide Composer** is independent of the left panel: on logged-in `/home` it hides the full home composer section (avatar, textarea, toolbar, and Post button) in both Minimal and Full X, scoped to `html[data-xmin-composer="hidden"]`. Showing the composer while scrolled down scrolls `/home` to the top.
  - Tags dynamically mounted home composers synchronously inside the `MutationObserver` microtask before first paint on initial load, reload, and single-page-app (SPA) navigation back to `/home`.
  - Uses strictly horizontal-axis layout CSS (`minimal-layout.css`, linted against `overflow`, `height`, `justify-content`, `transform`, and `body` selectors) so X's `window.scrollY` virtualized infinite scroll never stalls.
  - Debounced, scroll-aware `MutationObserver` with diff-only attribute writes and zero layout reads on the scroll/mutation path.
  - After logout, auth, onboarding, or a signed-out page, preloads Minimal mode and Hide Composer into the document-start config and bridge (without committing the user's flags), so the first logged-in page after sign-in, whether a full load or SPA navigation, paints directly in its final state. The flags are committed once a logged-in page is confirmed.
  - Keeps X's "For You" / "Following" tab switcher, reply boxes on threads, media `placementTracking`, and open dialogs visible and operable.
- Session memory: Minimal / Full X (left panel) and Hide Composer persist in `UserDefaults` and are never reset by ordinary logged-in browsing (login-styled controls count as signed-out only when no account UI is present). Quitting saves every open window's frame and each column's tabs, left to right: the tab on screen and the page each opened tab is on (`MinimalXColumnTabs`; the `columns` page list is still written for older versions, and sessions saved without tabs or columns still restore, each page in its own tab); the next launch reopens them, sending auth, overlay, and external pages to `/home`.
- Load resilience: Notifications switches through X's own in-page router (no full reload) when X's nav link exists. Any eligible full load still on X's splash logo 8 s after it finishes (no primary column, not signed-out or auth) reloads once bypassing caches; a repeat stall shows a Retry banner instead of a black screen.
- Native macOS trackpad pull-to-refresh (`MinimalXWebView` + `PullToRefreshTracker` at `600pt` arm / `480pt` disarm + non-interactive progress ring + haptic detent) that ignores wheel mice, momentum inertia, short accidental pulls, and horizontal swipes.
- Smart Home (`⌘⇧H` / Home button): smooth-scroll to top on `/home`, refresh when already at top, or jump back to nearest `/home` history entry from threads; pauses media when closing the window while keeping the web view warm.
- Escape hatches: toolbar and menu **Minimal / Full X** toggle (`⌘⇧M`), Option-key (`⌥`) at launch to force Full X, non-destructive layout-drift banner, **Open in Safari**, and **Clear Local Session…** with confirmation.

### Out or Deferred

- Unofficial GraphQL API clients, cookie extraction, header forging (`x-client-transaction-id`), or CAPTCHA/anti-bot bypasses (permanently out of scope).
- Hiding promoted posts inside X's virtualized timeline (causes height mismatches and scroll jumps).
- CSS dark-mode inversion filters. (Since TASK-030 the app's Appearance setting wins over a `night_mode` value saved inside X; choose Appearance ▸ Light to read X in light.)
- App Store notarization, Sparkle auto-update, multi-account switcher, and native SwiftUI tweet re-rendering (deferred past V1).

## Constraints and Assumptions

- Platform: macOS arm64 (built on macOS 27.2.1 / Xcode 27.2 / Swift 6.4.2; deployment target macOS 14.0+).
- Stable bundle identifier (`local.minimalx.app`) keys `WKWebsiteDataStore.default()` persistence under `~/Library/WebKit/local.minimalx.app/`.
- Google OAuth often rejects embedded `WKWebView` sessions (`disallowed_useragent`); use standard X username/password sign-in.
- Platform passkeys (WebAuthn) require Apple browser entitlements unavailable to unsandboxed third-party `WKWebView` apps.
- Live X DOM markup and server-side theme sync can change; selectors live in bundled resources, fail open to Full X, and never run on auth, challenge, or settings routes.

## Success Criteria

- `swift test` passes all unit and strict-CSP WebKit integration tests, including X-style virtualized `window.scrollY == 3000` scroll preservation, CSS forbidden-property lint, mutation-burst throttling, thread/overlay gating, dark appearance/cookie policy, and pull-to-refresh state transitions.
- `scripts/bundle.sh` builds a self-contained, ad-hoc signed V1 `dist/Minimal X.app` passing `plutil -lint` and `codesign --verify --strict --verbose=2`.
- An isolated copy outside the build tree launches cleanly in dark mode with a Dock icon and loads `https://x.com` without an unsupported-browser rejection.

## Current Promise

- Stage: V1.3 Release
- Version: V1.4 (1.4.0)
- Version goal: Flash-free fixed-width minimal dark X reader with top-left Left Panel toggle, top-right Composer toggle, longer accidental-proof pull-to-refresh (no toolbar Refresh button), no login hint banner, automatic post-login minimal restore, and identical `500pt` child windows.
- Exit evidence: Passing `swift test` (38/38), passing bundle verification and isolated-copy live launch smoke test confirming `composerHidden=true` before `Reveal`, updated `docs/OPERATIONS.md`, and independent Verifier PASS.
