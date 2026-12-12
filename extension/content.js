// Hushbud content script for meet.google.com.
// Finds Meet's microphone button, reports whether a call is on and whether the mic
// is muted, and clicks the button when Hushbud asks. Nothing leaves the browser
// except these two booleans, sent to the Hushbud app on this Mac.
//
// Note: Meet's pre-join screen also has a mic button, so it counts as "in call";
// a press there mutes or unmutes the mic you will join with.

(() => {
  // Injected again into open tabs when the extension is installed or reloaded.
  if (globalThis.__hushbudLoaded) return;
  globalThis.__hushbudLoaded = true;

  const HEARTBEAT_MS = 2000;
  const CONFIRM_POLL_MS = 50;
  const CONFIRM_TIMEOUT_MS = 800;

  let lastReported = null;
  let toggling = false;

  /** Meet marks its mic and camera buttons with data-is-muted; pick the mic one. */
  function findMicButton() {
    const buttons = Array.from(document.querySelectorAll('[data-is-muted]'));
    if (buttons.length === 0) return null;
    const labelOf = (element) =>
      [
        element.getAttribute('aria-label'),
        element.getAttribute('data-tooltip'),
        element.closest('[data-tooltip]')?.getAttribute('data-tooltip'),
      ]
        .filter(Boolean)
        .join(' ')
        .toLowerCase();
    // "microphone", "micrófono", "microfone", "Mikrofon"... or the "(⌘ + d)" hint.
    const mic = buttons.find((button) => /micr|mikr|\+\s*d\)/.test(labelOf(button)));
    // Unknown language: with a single button it can only be the mic; with several,
    // don't guess (it could be the camera).
    return mic ?? (buttons.length === 1 ? buttons[0] : null);
  }

  function isMuted(button) {
    return button.getAttribute('data-is-muted') === 'true';
  }

  function currentState() {
    const button = findMicButton();
    return { inCall: button !== null, muted: button !== null && isMuted(button) };
  }

  const observer = new MutationObserver(() => report(false));
  const heartbeat = setInterval(() => report(true), HEARTBEAT_MS);

  function send(message) {
    try {
      chrome.runtime.sendMessage(message).catch(() => {});
    } catch {
      // The extension was reloaded or removed: this copy is orphaned. Stop it; the
      // new copy is injected by the extension.
      clearInterval(heartbeat);
      observer.disconnect();
    }
  }

  /** Sends the state when it changes, and every HEARTBEAT_MS as a heartbeat. */
  function report(force) {
    if (toggling) return; // Don't send while a toggle reply is pending (MV3 port).
    const state = currentState();
    const key = JSON.stringify(state);
    if (!force && key === lastReported) return;
    lastReported = key;
    send({ type: 'state', ...state });
  }

  observer.observe(document.documentElement, {
    subtree: true,
    attributes: true,
    attributeFilter: ['data-is-muted'],
  });
  report(true);

  chrome.runtime.onMessage.addListener((message, _sender, sendResponse) => {
    if (message?.type !== 'toggle') return false;
    const button = findMicButton();
    if (!button) {
      sendResponse({ ok: false, err: 'no_button' });
      return false;
    }
    const before = isMuted(button);
    toggling = true;
    button.click();

    // Meet updates data-is-muted asynchronously: wait until it flips.
    const startedAt = Date.now();
    const poll = setInterval(() => {
      const current = findMicButton();
      const changed = current !== null && isMuted(current) !== before;
      if (!changed && Date.now() - startedAt < CONFIRM_TIMEOUT_MS) return;
      clearInterval(poll);
      toggling = false;
      sendResponse(changed ? { ok: true, muted: !before } : { ok: false, err: 'no_change' });
      report(true); // Deferred push, after the reply has gone out.
    }, CONFIRM_POLL_MS);
    return true; // The reply is sent asynchronously.
  });
})();
