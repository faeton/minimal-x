(() => {
  "use strict";

  if (globalThis.__minimalXBridge) {
    return;
  }

  const DOC_ID = Math.random().toString(36).slice(2) + "-" + Date.now().toString(36);

  const ALLOWED_HOSTS = new Set([
    "x.com",
    "www.x.com",
    "mobile.x.com",
    "twitter.com",
    "www.twitter.com",
    "mobile.twitter.com",
  ]);

  const AUTH_PATH_PREFIXES = [
    "/login",
    "/logout",
    "/i/flow",
    "/i/jf",
    "/account",
    "/i/oauth2",
    "/oauth",
    "/sessions",
  ];

  const SINGLE_THREAD_REGEX = /^\/[a-z0-9_]{1,15}\/status\/\d+$/;
  const MEDIA_OVERLAY_REGEX = /^\/[a-z0-9_]{1,15}\/status\/\d+\/(photo|video)\/\d+$/;

  const DIALOG_SELECTOR = '[role="dialog"], [role="alertdialog"], dialog';

  const HIDABLE_CONTAINER_SELECTORS = [
    'header[role="banner"]',
    '[data-testid="sidebarColumn"]',
    '[data-testid="DMDrawer"]',
    '[data-testid="GrokDrawer"]',
    '[data-testid="GrokDrawerHeader"]',
    'nav a[href="/i/grok"]',
    'nav a[href^="/i/premium"]',
    'aside a[href^="/i/premium"]',
    'nav a[href^="/i/verified"]',
    'aside a[href^="/i/verified"]',
  ];

  const DETAILED_TRIGGERS = new Set([
    "configure",
    "native",
    "health-check",
    "test-ready",
    "didFinish",
    "boot",
    "composer-fast",
  ]);

  const INITIAL_DEBOUNCE_MS = 16;
  const DEBOUNCE_MS = 150;
  const MAX_WAIT_MS = 750;
  const SCROLL_QUIET_MS = 200;
  const SPA_GRACE_MS = 1000;

  const state = {
    minimalEnabled: true,
    hideComposer: true,
    layoutCSS: "",
    provisionalMaxMs: 3000,
    bootAt: performance.now(),
    provisionalUntil: 0,
    provisionalTimer: null,
    confirmedActive: false,
    readyReported: false,
    adoptedStyleSheetApplied: false,
    adoptedSheetInstance: null,
    lastReportSignature: "",
    observer: null,
    cachedComposerEl: null,
    lastRejectedAnchor: null,
    debounceTimer: null,
    firstDirtyAt: 0,
    lastScrollAt: 0,
    lastAtTop: true,
    evaluationCount: 0,
  };

  function normalizedPath(pathname) {
    if (!pathname) return "/";
    let p = String(pathname).toLowerCase();
    while (p.length > 1 && p.endsWith("/")) {
      p = p.slice(0, -1);
    }
    return p;
  }

  function classifyLocation() {
    if (window.location.protocol !== "https:") return "disallowed";
    const host = window.location.hostname.toLowerCase().replace(/\.$/, "");
    if (!ALLOWED_HOSTS.has(host)) return "disallowed";

    const path = normalizedPath(window.location.pathname);
    if (AUTH_PATH_PREFIXES.some((prefix) => path === prefix || path.startsWith(prefix + "/"))) {
      return "auth";
    }
    if (path === "/settings" || path.startsWith("/settings/")) {
      return "settings";
    }
    if (path === "/") {
      return "root";
    }
    if (path === "/home") {
      return "home";
    }
    if (SINGLE_THREAD_REGEX.test(path)) {
      return "thread";
    }
    if (
      MEDIA_OVERLAY_REGEX.test(path) ||
      path === "/compose" ||
      path.startsWith("/compose/") ||
      path === "/i/display" ||
      path === "/i/keyboard_shortcuts"
    ) {
      return "overlay";
    }
    return "browse";
  }

  function isMinimalRouteKind(routeKind) {
    return routeKind === "home" || routeKind === "thread" || routeKind === "browse";
  }

  function isActiveDialog(dialog) {
    if (!dialog) return false;
    if (dialog.hidden || dialog.hasAttribute("hidden")) return false;
    if ((dialog.getAttribute("aria-hidden") || "").toLowerCase() === "true") return false;
    if (dialog.closest('[hidden], [aria-hidden="true"]')) return false;
    if (dialog.tagName === "DIALOG" && !dialog.open) return false;
    if (dialog.style && (dialog.style.display === "none" || dialog.style.visibility === "hidden")) {
      return false;
    }
    return true;
  }

  function getActiveDialogs() {
    const nodes = document.querySelectorAll(DIALOG_SELECTOR);
    if (nodes.length === 0) return [];
    const active = [];
    for (const node of nodes) {
      if (isActiveDialog(node)) {
        active.push(node);
      }
    }
    return active;
  }

  function hasChallengeOrPasswordDOM(activeDialogs) {
    if (
      document.querySelector(
        'input[type="password"], input[autocomplete="current-password"], input[autocomplete="username"], input[name="password"]'
      )
    ) {
      return true;
    }

    const iframes = document.querySelectorAll("iframe[src]");
    for (const frame of iframes) {
      const src = (frame.getAttribute("src") || "").toLowerCase();
      if (
        src.includes("arkoselabs") ||
        src.includes("funcaptcha") ||
        src.includes("challenges.cloudflare")
      ) {
        return true;
      }
    }

    for (const dialog of activeDialogs) {
      if (
        dialog.querySelector(
          'a[href*="/i/flow/login"], [data-testid="loginButton"], [data-testid="OCF_CallToAction_Button"]'
        )
      ) {
        return true;
      }
    }

    return false;
  }

  function hasAccountMarker() {
    // Check DOM presence rather than visibility because minimal CSS hides header[role="banner"].
    return (
      document.querySelector(
        '[data-testid="SideNav_AccountSwitcher_Button"], [data-testid="AppTabBar_Profile_Link"]'
      ) !== null
    );
  }

  // Login/signup controls mean "signed out" only when no account UI is present: logged-in pages can
  // embed login-styled controls, and treating those as sign-out would reset the user's saved settings.
  function hasSignedOutMarker() {
    return (
      document.querySelector(
        '[data-testid="loginButton"], [data-testid="signupButton"], [data-testid="login"]'
      ) !== null && !hasAccountMarker()
    );
  }

  function hasLoggedInMarker() {
    return hasAccountMarker();
  }

  function clearComposerTags() {
    if (state.cachedComposerEl) {
      state.cachedComposerEl.removeAttribute("data-xmin-role");
      state.cachedComposerEl = null;
    }
    const tagged = document.querySelectorAll('[data-xmin-role="inline-composer"]');
    for (const el of tagged) {
      el.removeAttribute("data-xmin-role");
    }
  }

  function clearProvisionalTimer() {
    if (state.provisionalTimer !== null) {
      window.clearTimeout(state.provisionalTimer);
      state.provisionalTimer = null;
    }
  }

  function scheduleProvisionalExpiry() {
    clearProvisionalTimer();
    const remaining = Math.max(10, Math.ceil(state.provisionalUntil - performance.now()) + 15);
    state.provisionalTimer = window.setTimeout(() => {
      state.provisionalTimer = null;
      evaluate("provisional-expiry", true);
    }, remaining);
  }

  function syncDialogAncestors(activeDialogs) {
    const nextMarked = new Set();
    if (activeDialogs.length > 0) {
      for (const selector of HIDABLE_CONTAINER_SELECTORS) {
        const containers = document.querySelectorAll(selector);
        for (const container of containers) {
          if (activeDialogs.some((dialog) => dialog === container || container.contains(dialog))) {
            nextMarked.add(container);
          }
        }
      }
    }

    const currentMarked = document.querySelectorAll('[data-xmin-has-dialog="true"]');
    for (const el of currentMarked) {
      if (!nextMarked.has(el)) {
        el.removeAttribute("data-xmin-has-dialog");
      }
    }
    for (const el of nextMarked) {
      if (el.getAttribute("data-xmin-has-dialog") !== "true") {
        el.setAttribute("data-xmin-has-dialog", "true");
      }
    }
  }

  function unsafeComposerReason(el, primaryColumn) {
    if (el === primaryColumn) return "primaryColumn";
    // Never tag the sole root wrapper inside primaryColumn (which hosts header + composer + timeline).
    if (primaryColumn && el.parentElement === primaryColumn && primaryColumn.children.length === 1) {
      return "soleRoot";
    }
    if (el.closest(DIALOG_SELECTOR)) return "insideDialog";
    if (el.querySelector(DIALOG_SELECTOR)) return "containsDialog";
    if (el.querySelector('[role="tablist"] [role="tab"][aria-selected]')) return "tablist";
    if (el.querySelector('article[data-testid="tweet"]')) return "tweet";
    if (el.querySelector('[data-testid="cellInnerDiv"]')) return "cellInnerDiv";
    if (el.querySelector('[aria-label*="Timeline" i]')) return "timeline";
    if (el.querySelector("section")) return "section";
    if (el.querySelector('[data-testid="placementTracking"]')) return "placementTracking";
    if (el.querySelector("video")) return "video";
    return null;
  }

  const COMPOSER_ANCHOR_SELECTOR = '[data-testid="tweetTextarea_0"], [data-testid="tweetButtonInline"]';

  function isUnsafeComposerContainer(el, primaryColumn) {
    return unsafeComposerReason(el, primaryColumn) !== null;
  }

  function isCachedComposerValid(primaryColumn) {
    const el = state.cachedComposerEl;
    if (
      !el ||
      !el.isConnected ||
      !primaryColumn ||
      !primaryColumn.contains(el) ||
      el.getAttribute("data-xmin-role") !== "inline-composer" ||
      isUnsafeComposerContainer(el, primaryColumn)
    ) {
      return false;
    }
    // Invalidate cache if the composer anchor was moved out while leaving the empty wrapper connected.
    return el.querySelector(COMPOSER_ANCHOR_SELECTOR) !== null;
  }

  function tagSafeInlineComposer(primaryColumn, shouldHide) {
    if (!shouldHide || !primaryColumn) {
      clearComposerTags();
      return { hidden: false, includesPostButton: false, stopReason: "disabled", depth: 0 };
    }

    // Fast path: reuse cached composer section when still connected, tagged, safe, and still holding the composer.
    if (isCachedComposerValid(primaryColumn)) {
      const hasPost = state.cachedComposerEl.querySelector('[data-testid="tweetButtonInline"]') !== null;
      return { hidden: true, includesPostButton: hasPost, stopReason: "cached", depth: 0 };
    }

    const filterComposerAnchors = (nodes) =>
      Array.from(nodes).filter(
        (node) => !node.closest(DIALOG_SELECTOR) && !node.closest('article[data-testid="tweet"]')
      );

    let rawCandidates = filterComposerAnchors(
      primaryColumn.querySelectorAll('[data-testid="tweetTextarea_0"]')
    );
    if (rawCandidates.length === 0) {
      rawCandidates = filterComposerAnchors(
        primaryColumn.querySelectorAll('[data-testid="tweetButtonInline"]')
      );
    }

    if (rawCandidates.length !== 1) {
      clearComposerTags();
      return { hidden: false, includesPostButton: false, stopReason: `candidates=${rawCandidates.length}`, depth: 0 };
    }

    // Walk up past Draft.js/React Native Web wrapper layers (often 20-28 divs deep)
    // to capture the entire composer section (avatar, input, toolbar, Post button, divider).
    let current = rawCandidates[0];
    let bestSafe = null;
    let steps = 0;
    let stopReason = "maxDepth";

    while (current && current !== primaryColumn && steps < 35) {
      const reason = unsafeComposerReason(current, primaryColumn);
      if (reason !== null) {
        stopReason = reason;
        break;
      }
      bestSafe = current;
      current = current.parentElement;
      steps += 1;
    }

    if (!bestSafe || !primaryColumn.contains(bestSafe)) {
      clearComposerTags();
      return { hidden: false, includesPostButton: false, stopReason, depth: steps };
    }

    if (state.cachedComposerEl && state.cachedComposerEl !== bestSafe) {
      state.cachedComposerEl.removeAttribute("data-xmin-role");
    }
    if (bestSafe.getAttribute("data-xmin-role") !== "inline-composer") {
      bestSafe.setAttribute("data-xmin-role", "inline-composer");
    }
    state.cachedComposerEl = bestSafe;
    state.lastRejectedAnchor = null;
    const hasPost = bestSafe.querySelector('[data-testid="tweetButtonInline"]') !== null;
    return { hidden: true, includesPostButton: hasPost, stopReason, depth: steps };
  }

  function ensureAdoptedStyleSheet() {
    if (state.adoptedStyleSheetApplied || !state.layoutCSS) {
      return state.adoptedStyleSheetApplied;
    }
    try {
      if (typeof CSSStyleSheet === "function" && "adoptedStyleSheets" in document) {
        const sheet = new CSSStyleSheet();
        sheet.replaceSync(state.layoutCSS);
        document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
        state.adoptedSheetInstance = sheet;
        state.adoptedStyleSheetApplied = true;
        return true;
      }
    } catch (_err) {
      state.adoptedStyleSheetApplied = false;
    }
    return false;
  }

  function collectGeometry(primaryColumn) {
    if (!primaryColumn) {
      return { primaryX: 0, primaryWidth: 0, viewportWidth: window.innerWidth || 0 };
    }
    const rect = primaryColumn.getBoundingClientRect();
    return {
      primaryX: Math.round(rect.x),
      primaryWidth: Math.round(rect.width),
      viewportWidth: Math.round(window.innerWidth || 0),
    };
  }

  function applyEarlyProvisionalHide() {
    const root = document.documentElement;
    if (!root || !state.minimalEnabled) {
      return;
    }
    const routeKind = classifyLocation();
    if (!isMinimalRouteKind(routeKind)) {
      return;
    }
    ensureAdoptedStyleSheet();
    if (root.dataset.xmin !== "on") {
      root.dataset.xmin = "on";
    }
    state.provisionalUntil = performance.now() + state.provisionalMaxMs;
    scheduleProvisionalExpiry();
  }

  function evaluate(trigger, forceReport) {
    state.evaluationCount += 1;

    const root = document.documentElement;
    const primaryColumn = document.querySelector('[data-testid="primaryColumn"]');
    const hasPrimary = primaryColumn !== null;
    const activeDialogs = getActiveDialogs();
    const signedOut = hasSignedOutMarker();
    const loggedIn = !signedOut && hasLoggedInMarker();
    const authOrChallenge = hasChallengeOrPasswordDOM(activeDialogs);
    const routeKind = classifyLocation();
    const isDetailed = DETAILED_TRIGGERS.has(trigger);
    const now = performance.now();

    const tweetCount = isDetailed
      ? document.querySelectorAll('article[data-testid="tweet"]').length
      : primaryColumn && primaryColumn.querySelector('article[data-testid="tweet"]')
        ? 1
        : 0;

    let reason = "active";
    let shouldActivate = true;
    const currentlyActive = root && root.dataset.xmin === "on";

    if (!state.minimalEnabled) {
      shouldActivate = false;
      reason = "userDisabled";
      state.confirmedActive = false;
      state.provisionalUntil = 0;
      clearProvisionalTimer();
      state.readyReported = true;
    } else if (routeKind === "auth" || authOrChallenge) {
      shouldActivate = false;
      reason = routeKind === "auth" && !authOrChallenge ? "disallowedRoute" : "authOrChallengeDetected";
      state.confirmedActive = false;
      state.provisionalUntil = 0;
      clearProvisionalTimer();
      state.readyReported = true;
    } else if (signedOut) {
      shouldActivate = false;
      reason = "notLoggedIn";
      state.confirmedActive = false;
      state.provisionalUntil = 0;
      clearProvisionalTimer();
      state.readyReported = true;
    } else if (routeKind === "overlay") {
      // Preserve existing minimal state on photo/video/compose overlays to avoid column jumps.
      shouldActivate = currentlyActive && hasPrimary && loggedIn;
      reason = shouldActivate ? "active" : "disallowedRoute";
      if (!shouldActivate) {
        state.confirmedActive = false;
      }
      state.provisionalUntil = 0;
      clearProvisionalTimer();
      state.readyReported = true;
    } else if (!isMinimalRouteKind(routeKind)) {
      shouldActivate = false;
      reason = "disallowedRoute";
      state.confirmedActive = false;
      state.provisionalUntil = 0;
      clearProvisionalTimer();
      state.readyReported = true;
    } else if (!hasPrimary || !loggedIn) {
      // If previously confirmed active, grant a brief SPA transition grace before dropping data-xmin.
      if (state.confirmedActive && state.provisionalUntil === 0 && trigger !== "provisional-expiry") {
        state.provisionalUntil = now + SPA_GRACE_MS;
      }
      if (now < state.provisionalUntil) {
        shouldActivate = true;
        reason = "pending";
        scheduleProvisionalExpiry();
      } else {
        shouldActivate = false;
        reason = !hasPrimary ? "missingPrimaryColumn" : "notLoggedIn";
        state.confirmedActive = false;
        state.provisionalUntil = 0;
        clearProvisionalTimer();
        state.readyReported = true;
      }
    } else {
      // Confirmed active minimal route with primaryColumn and logged-in marker.
      state.provisionalUntil = 0;
      clearProvisionalTimer();
      state.confirmedActive = true;
      if (routeKind !== "home" || tweetCount > 0) {
        state.readyReported = true;
      }
    }

    let composerInfo = { hidden: false, includesPostButton: false, stopReason: "inactive", depth: 0 };
    // Hide Composer is independent of the left panel: it applies on logged-in /home in Minimal and Full X.
    // Never hide tweetTextarea_0 on thread or profile routes, auth flows, or signed-out pages.
    const allowComposerHide =
      state.hideComposer &&
      routeKind === "home" &&
      (shouldActivate || (hasPrimary && loggedIn && !authOrChallenge));
    if (root) {
      syncDialogAncestors(activeDialogs);
      if (allowComposerHide) {
        composerInfo = tagSafeInlineComposer(primaryColumn, true);
        if (root.dataset.xminComposer !== "hidden") {
          root.dataset.xminComposer = "hidden";
        }
      } else {
        clearComposerTags();
        if ("xminComposer" in root.dataset) {
          delete root.dataset.xminComposer;
        }
        composerInfo.stopReason = shouldActivate ? "disabled" : "inactive";
      }
    }
    if (shouldActivate && root) {
      ensureAdoptedStyleSheet();
      if (root.dataset.xmin !== "on") {
        root.dataset.xmin = "on";
      }
    } else if (root && "xmin" in root.dataset) {
      delete root.dataset.xmin;
    }

    const geometry = isDetailed
      ? collectGeometry(primaryColumn)
      : { primaryX: 0, primaryWidth: 0, viewportWidth: 0 };
    const atTop = window.scrollY <= 1;
    state.lastAtTop = atTop;

    const payload = {
      kind: "pageState",
      docId: DOC_ID,
      trigger: trigger || "evaluate",
      url: window.location.href,
      pathname: normalizedPath(window.location.pathname),
      routeKind,
      minimalRequested: state.minimalEnabled,
      minimalActive: root ? root.dataset.xmin === "on" : false,
      reason,
      hasPrimaryColumn: hasPrimary,
      hasLoggedInMarker: loggedIn,
      hasSignedOutMarker: signedOut,
      authOrChallengeDetected: authOrChallenge,
      hasOpenDialog: activeDialogs.length > 0,
      atTop,
      tweetCount,
      composerHidden: composerInfo.hidden,
      composerIncludesPostButton: composerInfo.includesPostButton,
      composerStopReason: composerInfo.stopReason,
      composerDepth: composerInfo.depth,
      adoptedStyleSheetApplied: state.adoptedStyleSheetApplied,
      primaryX: geometry.primaryX,
      primaryWidth: geometry.primaryWidth,
      viewportWidth: geometry.viewportWidth,
    };

    const signature = JSON.stringify([
      payload.url,
      payload.minimalRequested,
      payload.minimalActive,
      payload.reason,
      payload.hasPrimaryColumn,
      payload.hasLoggedInMarker,
      payload.hasSignedOutMarker,
      payload.authOrChallengeDetected,
      payload.hasOpenDialog,
      payload.tweetCount > 0,
      payload.composerHidden,
      payload.composerIncludesPostButton,
      payload.composerStopReason,
      payload.adoptedStyleSheetApplied,
    ]);

    if (forceReport || signature !== state.lastReportSignature) {
      state.lastReportSignature = signature;
      try {
        window.webkit?.messageHandlers?.minimalX?.postMessage(payload);
      } catch (_err) {
        // Ignore bridge post errors during teardown.
      }
    }

    return payload;
  }

  function flushScheduledEvaluate() {
    state.debounceTimer = null;
    const now = performance.now();
    const isInitialLoadWindow = !state.readyReported && now - state.bootAt < 3000;

    if (!isInitialLoadWindow) {
      const scrollAge = now - state.lastScrollAt;
      const waitElapsed = state.firstDirtyAt > 0 ? now - state.firstDirtyAt : 0;

      if (scrollAge < SCROLL_QUIET_MS && waitElapsed < MAX_WAIT_MS) {
        const delay = Math.min(SCROLL_QUIET_MS - scrollAge, MAX_WAIT_MS - waitElapsed);
        state.debounceTimer = window.setTimeout(flushScheduledEvaluate, Math.max(16, delay));
        return;
      }
    }

    state.firstDirtyAt = 0;
    evaluate("mutation", false);
  }

  function scheduleMutationEvaluate() {
    const now = performance.now();
    if (state.firstDirtyAt === 0) {
      state.firstDirtyAt = now;
    }

    if (state.debounceTimer !== null) {
      window.clearTimeout(state.debounceTimer);
      state.debounceTimer = null;
    }

    const isInitialLoadWindow = !state.readyReported && now - state.bootAt < 3000;
    if (isInitialLoadWindow) {
      state.debounceTimer = window.setTimeout(flushScheduledEvaluate, INITIAL_DEBOUNCE_MS);
      return;
    }

    const elapsed = now - state.firstDirtyAt;
    const remainingMax = Math.max(0, MAX_WAIT_MS - elapsed);
    const delay = Math.min(DEBOUNCE_MS, remainingMax);
    state.debounceTimer = window.setTimeout(flushScheduledEvaluate, delay);
  }

  function tryFastPathInMicrotask(hasAddedNodes) {
    if (!hasAddedNodes) return false;
    const root = document.documentElement;
    if (!root) return false;

    const routeKind = classifyLocation();
    if (!state.minimalEnabled) {
      return tryFullXComposerFastPath(root, routeKind);
    }
    if (!isMinimalRouteKind(routeKind)) return false;

    // Case A: Returning via SPA from a non-minimal route (e.g. /settings -> /home) where data-xmin is still off.
    if (root.dataset.xmin !== "on") {
      const primaryColumn = document.querySelector('[data-testid="primaryColumn"]');
      if (!primaryColumn) return false;
      if (hasSignedOutMarker() || !hasLoggedInMarker() || hasChallengeOrPasswordDOM(getActiveDialogs())) {
        return false;
      }
      // Runs synchronously in the MutationObserver microtask BEFORE WebKit paints the new route.
      state.lastRejectedAnchor = null;
      evaluate("spa-enter-fast", false);
      return true;
    }

    // Case B: Minimal mode is already active on /home; tag a newly mounted inline composer before first paint.
    if (!state.hideComposer || routeKind !== "home") return false;

    const primaryColumn = document.querySelector('[data-testid="primaryColumn"]');
    if (!primaryColumn) return false;
    if (isCachedComposerValid(primaryColumn)) return false;

    const anchor = primaryColumn.querySelector(COMPOSER_ANCHOR_SELECTOR);
    if (!anchor || anchor === state.lastRejectedAnchor) return false;

    // Runs synchronously in the MutationObserver microtask checkpoint BEFORE WebKit paints the frame.
    const info = tagSafeInlineComposer(primaryColumn, true);
    if (info.hidden) {
      evaluate("composer-fast", false);
      return true;
    }
    state.lastRejectedAnchor = anchor;
    return false;
  }

  // Full X (left panel open) with Hide Composer: tag the /home composer in the MutationObserver
  // microtask before first paint, on initial load and on SPA return to /home.
  function tryFullXComposerFastPath(root, routeKind) {
    if (!state.hideComposer || routeKind !== "home") return false;
    const primaryColumn = document.querySelector('[data-testid="primaryColumn"]');
    if (!primaryColumn) return false;
    if (root.dataset.xminComposer === "hidden" && isCachedComposerValid(primaryColumn)) return false;
    const anchor = primaryColumn.querySelector(COMPOSER_ANCHOR_SELECTOR);
    if (!anchor || anchor === state.lastRejectedAnchor) return false;
    if (hasSignedOutMarker() || !hasLoggedInMarker() || hasChallengeOrPasswordDOM(getActiveDialogs())) {
      return false;
    }
    const info = tagSafeInlineComposer(primaryColumn, true);
    if (info.hidden) {
      if (root.dataset.xminComposer !== "hidden") {
        root.dataset.xminComposer = "hidden";
      }
      evaluate("composer-fast", false);
      return true;
    }
    state.lastRejectedAnchor = anchor;
    return false;
  }

  function handlePassiveScroll() {
    state.lastScrollAt = performance.now();
    const atTop = window.scrollY <= 1;
    if (atTop !== state.lastAtTop) {
      state.lastAtTop = atTop;
      try {
        window.webkit?.messageHandlers?.minimalX?.postMessage({
          kind: "scrollEdge",
          atTop,
        });
      } catch (_err) {
        // Ignore during teardown.
      }
    }
  }

  function startObserver() {
    if (state.observer || !document.documentElement) return;
    const observer = new MutationObserver((mutations) => {
      let hasRelevantMutation = false;
      let hasAddedNodes = false;
      let hasSafetyAttrChange = false;

      for (const mutation of mutations) {
        if (mutation.type === "attributes") {
          const name = mutation.attributeName;
          if (
            name === "data-xmin" ||
            name === "data-xmin-has-dialog" ||
            name === "data-xmin-role"
          ) {
            continue;
          }
          if (name === "style") {
            const target = mutation.target;
            if (!target || typeof target.matches !== "function" || !target.matches(DIALOG_SELECTOR)) {
              continue;
            }
          }
          if (name === "src") {
            const target = mutation.target;
            if (!target || target.tagName !== "IFRAME") {
              continue;
            }
            hasSafetyAttrChange = true;
          } else if (
            name === "type" ||
            name === "autocomplete" ||
            name === "data-testid" ||
            name === "hidden" ||
            name === "aria-hidden"
          ) {
            hasSafetyAttrChange = true;
          }
          hasRelevantMutation = true;
        } else {
          hasRelevantMutation = true;
          if (mutation.type === "childList" && mutation.addedNodes && mutation.addedNodes.length > 0) {
            hasAddedNodes = true;
          }
        }
      }

      if (!hasRelevantMutation) {
        return;
      }

      // Drop provisional or active minimal hiding synchronously before paint if login/password/challenge appears.
      const root = document.documentElement;
      if (
        root &&
        (root.dataset.xmin === "on" || root.dataset.xminComposer === "hidden") &&
        (hasAddedNodes || hasSafetyAttrChange)
      ) {
        if (hasSignedOutMarker() || hasChallengeOrPasswordDOM(getActiveDialogs())) {
          evaluate("safety-drop-fast", true);
          return;
        }
      }

      if (tryFastPathInMicrotask(hasAddedNodes)) {
        return;
      }

      scheduleMutationEvaluate();
    });
    observer.observe(document.documentElement, {
      childList: true,
      subtree: true,
      attributes: true,
      attributeFilter: [
        "role",
        "hidden",
        "aria-hidden",
        "open",
        "type",
        "autocomplete",
        "data-testid",
        "style",
        "src",
      ],
    });
    state.observer = observer;
  }

  window.addEventListener("scroll", handlePassiveScroll, { passive: true });
  window.addEventListener("popstate", () => {
    state.lastRejectedAnchor = null;
    evaluate("popstate", true);
  });
  window.addEventListener("hashchange", () => evaluate("hashchange", true));
  window.addEventListener("pageshow", () => evaluate("pageshow", true));

  globalThis.__minimalXBridge = {
    configure(config) {
      if (typeof config?.minimalEnabled === "boolean") {
        state.minimalEnabled = config.minimalEnabled;
      }
      if (typeof config?.hideComposer === "boolean") {
        state.hideComposer = config.hideComposer;
      }
      if (typeof config?.layoutCSS === "string" && config.layoutCSS.length > 0) {
        state.layoutCSS = config.layoutCSS;
      }
      if (typeof config?.provisionalMaxMs === "number" && config.provisionalMaxMs >= 0) {
        state.provisionalMaxMs = config.provisionalMaxMs;
      }
      state.lastRejectedAnchor = null;
      startObserver();
      return evaluate("configure", true);
    },
    evaluate(trigger) {
      startObserver();
      return evaluate(trigger || "native", true);
    },
    scrollToTopSmart() {
      const vh = window.innerHeight || 900;
      if (window.scrollY > 3 * vh) {
        window.scrollTo(0, vh);
      }
      window.scrollTo({ top: 0, behavior: "smooth" });
      return window.scrollY;
    },
    pauseAllMedia() {
      const media = document.querySelectorAll("video, audio");
      let pausedCount = 0;
      for (const el of media) {
        if (typeof el.pause === "function" && !el.paused) {
          el.pause();
          pausedCount += 1;
        }
      }
      return pausedCount;
    },
    // Navigates through X's own router by clicking its existing nav link (present even while the
    // left panel is hidden). Returns false when no logged-in X link exists, so native code can full-load.
    navigateInApp(path) {
      if (classifyLocation() === "auth" || hasSignedOutMarker() || !hasLoggedInMarker()) return false;
      const target = normalizedPath(path);
      for (const link of document.querySelectorAll('nav a[href], header[role="banner"] a[href]')) {
        let href;
        try {
          href = new URL(link.getAttribute("href"), window.location.href);
        } catch (_err) {
          continue;
        }
        if (href.origin === window.location.origin && normalizedPath(href.pathname) === target) {
          link.click();
          return true;
        }
      }
      return false;
    },
    // Reason an idle auto-refresh must wait, or "" when reloading cannot lose user work.
    idleRefreshBlocker() {
      if (getActiveDialogs().length > 0) return "dialog";
      const active = document.activeElement;
      if (active && active !== document.body) {
        const typed =
          active.isContentEditable
            ? (active.textContent || "").trim().length > 0
            : (active.tagName === "INPUT" || active.tagName === "TEXTAREA") &&
              typeof active.value === "string" &&
              active.value.length > 0;
        if (typed) return "editing";
      }
      // Count only editor text nodes: the composer placeholder ("What's happening?") is not a draft.
      for (const el of document.querySelectorAll('[data-testid^="tweetTextarea_"]')) {
        let typedText = "";
        for (const node of el.querySelectorAll('[data-text="true"]')) {
          typedText += node.textContent || "";
        }
        if (typedText.trim().length > 0) {
          return "draft";
        }
      }
      for (const media of document.querySelectorAll("video, audio")) {
        if (!media.paused && !media.ended && !media.muted && media.volume > 0) {
          return "media";
        }
      }
      return "";
    },
    getDocumentID() {
      return DOC_ID;
    },
    getEvaluationCount() {
      return state.evaluationCount;
    },
    resetEvaluationCount() {
      state.evaluationCount = 0;
    },
  };

  if (globalThis.__minimalXInitialConfig) {
    const cfg = globalThis.__minimalXInitialConfig;
    if (typeof cfg.minimalEnabled === "boolean") state.minimalEnabled = cfg.minimalEnabled;
    if (typeof cfg.hideComposer === "boolean") state.hideComposer = cfg.hideComposer;
    if (typeof cfg.layoutCSS === "string") state.layoutCSS = cfg.layoutCSS;
    if (typeof cfg.provisionalMaxMs === "number" && cfg.provisionalMaxMs >= 0) {
      state.provisionalMaxMs = cfg.provisionalMaxMs;
    }
  }

  // Apply provisional hiding & layout sheet immediately at document-start before first paint.
  applyEarlyProvisionalHide();
  startObserver();
  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", () => evaluate("dom-ready", true), { once: true });
  } else {
    evaluate("boot", true);
  }
})();
