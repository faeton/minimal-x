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

- Native macOS AppKit shell (`NSApplicationDelegate` + autosaved `NSWindowController`, locked minimal `500pt` width with vertical resizing, `540pt` minimum height) with transparent separator-free titlebar, quiet icon-only toolbar (Left Panel toggle `sidebar.left` and Home `house` on top left; Composer toggle `square.and.pencil`, Notifications `bell`, New Window `plus.circle` (duplicates the current page in an identical window offset nearby), and More `ellipsis.circle` on top right; toggles keep one icon and show state by brightness, white when shown and grey when hidden; no Back or Refresh buttons, which stay in the menu bar as ⌘[ and ⌘R), 2pt loading progress hairline, flash-free `RevealGate` fade-in on cold launch and reloads, and identical `500pt` child windows for links opened in a new window.
- Default dark mode (`MinimalXAppearance.dark`) applied to `NSApp.appearance` before window creation, synced to `WKWebView.themeColor`, with **View ▸ Appearance** (Dark / Light / Use System Setting) and non-destructive `night_mode=2` cookie seeding on `.x.com` when no `night_mode` cookie exists.
- Standard X web login (username/password, 2FA, and interactive challenges handled directly by the user) plus `WKUIDelegate` popup windows preserving `window.opener` for supported OAuth flows.
- Virtualizer-safe, CSP-proof minimalist presentation layer active across logged-in X browsing pages (`/home`, single-post threads, user profiles, explore, bookmarks, notifications), while preserving active state on photo/video/compose overlays and staying off on auth, challenge, and `/settings` routes:
  - Injects configuration and bridge scripts at `.atDocumentStart` so `html[data-xmin="on"]` and horizontal layout CSS apply before first paint on eligible routes (never on auth, settings, root, or Full X), with a bounded provisional window that drops immediately if signed-out, password, or challenge markers appear.
  - Hides left navigation sidebar, right sidebar, DM drawer, Grok drawer, nav/aside Grok/Premium/Verified links, using `WKContentRuleList` (`css-display-none`) scoped to `html[data-xmin="on"]`. **Hide Composer** is independent of the left panel: on logged-in `/home` it hides the full home composer section (avatar, textarea, toolbar, and Post button) in both Minimal and Full X, scoped to `html[data-xmin-composer="hidden"]`. Showing the composer while scrolled down scrolls `/home` to the top.
  - Tags dynamically mounted home composers synchronously inside the `MutationObserver` microtask before first paint on initial load, reload, and single-page-app (SPA) navigation back to `/home`.
  - Uses strictly horizontal-axis layout CSS (`minimal-layout.css`, linted against `overflow`, `height`, `justify-content`, `transform`, and `body` selectors) so X's `window.scrollY` virtualized infinite scroll never stalls.
  - Debounced, scroll-aware `MutationObserver` with diff-only attribute writes and zero layout reads on the scroll/mutation path.
  - After logout, auth, onboarding, or a signed-out page, preloads Minimal mode and Hide Composer into the document-start config and bridge (without committing the user's flags), so the first logged-in page after sign-in, whether a full load or SPA navigation, paints directly in its final state. The flags are committed once a logged-in page is confirmed.
  - Keeps X's "For You" / "Following" tab switcher, reply boxes on threads, media `placementTracking`, and open dialogs visible and operable.
- Session memory: Minimal / Full X (left panel) and Hide Composer persist in `UserDefaults` and are never reset by ordinary logged-in browsing (login-styled controls count as signed-out only when no account UI is present). Quitting saves every open window's page and frame (`windowSession`); the next launch reopens them, sending auth, overlay, and external pages to `/home`.
- Load resilience: Notifications switches through X's own in-page router (no full reload) when X's nav link exists. Any eligible full load still on X's splash logo 8 s after it finishes (no primary column, not signed-out or auth) reloads once bypassing caches; a repeat stall shows a Retry banner instead of a black screen.
- Idle auto-refresh: each window refreshes after 5 minutes with no key press, click, scroll, or trackpad gesture in it; every such action restarts the countdown. The refresh waits (retrying every 30 s) while a dialog is open, a field or composer holds typed text, audible media plays, or the page is an auth route.
- Native macOS trackpad pull-to-refresh (`MinimalXWebView` + `PullToRefreshTracker` at `150pt` arm / `120pt` disarm + non-interactive progress ring + haptic detent) that ignores wheel mice, momentum inertia, short accidental pulls, and horizontal swipes.
- Smart Home (`⌘⇧H` / Home button): smooth-scroll to top on `/home`, refresh when already at top, or jump back to nearest `/home` history entry from threads; pauses media when closing the window while keeping the web view warm.
- Escape hatches: toolbar and menu **Minimal / Full X** toggle (`⌘⇧M`), Option-key (`⌥`) at launch to force Full X, non-destructive layout-drift banner, **Open in Safari**, and **Clear Local Session…** with confirmation.

### Out or Deferred

- Unofficial GraphQL API clients, cookie extraction, header forging (`x-client-transaction-id`), or CAPTCHA/anti-bot bypasses (permanently out of scope).
- Hiding promoted posts inside X's virtualized timeline (causes height mismatches and scroll jumps).
- CSS dark-mode inversion filters or overriding an existing user-set `night_mode` cookie on ordinary launches.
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
- Version: V1.3 (1.3.0)
- Version goal: Flash-free fixed-width minimal dark X reader with top-left Left Panel toggle, top-right Composer toggle, longer accidental-proof pull-to-refresh (no toolbar Refresh button), no login hint banner, automatic post-login minimal restore, and identical `500pt` child windows.
- Exit evidence: Passing `swift test` (38/38), passing bundle verification and isolated-copy live launch smoke test confirming `composerHidden=true` before `Reveal`, updated `docs/OPERATIONS.md`, and independent Verifier PASS.
