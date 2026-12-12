// Hushbud background service worker.
// Keeps a native-messaging connection to the Hushbud app, tells it whether a Meet
// call is on (and whether the mic is muted), and forwards its "toggle" requests to
// the Meet tab. An open native port keeps this service worker alive.

const HOST = 'io.github.agustin_blanc.hushbud';
const STALE_MS = 6000;
const MAX_RETRY_MS = 30000;

let port = null;
let retryMs = 1000;
let retryTimer = null;

/** tabId -> { inCall, muted, seen, since } as reported by the content scripts. */
const meetTabs = new Map();

function connect() {
  retryTimer = null;
  try {
    port = chrome.runtime.connectNative(HOST);
  } catch (error) {
    console.warn('Hushbud: cannot connect to the app:', error);
    port = null;
    scheduleReconnect();
    return;
  }
  port.onMessage.addListener(onAppMessage);
  port.onDisconnect.addListener(() => {
    console.warn('Hushbud: app disconnected:', chrome.runtime.lastError?.message);
    port = null;
    scheduleReconnect();
  });
  post({ type: 'hello', v: 1, ext: chrome.runtime.getManifest().version });
  pushState();
}

function scheduleReconnect() {
  if (retryTimer !== null) return;
  retryTimer = setTimeout(connect, retryMs);
  retryMs = Math.min(retryMs * 2, MAX_RETRY_MS);
}

function post(message) {
  if (!port) return;
  try {
    port.postMessage(message);
  } catch (error) {
    console.warn('Hushbud: post failed:', error);
  }
}

/** The Meet tab to control: the in-call tab that joined most recently. */
function targetTab() {
  const now = Date.now();
  let best = null;
  for (const [tabId, tab] of meetTabs) {
    if (now - tab.seen > STALE_MS) {
      meetTabs.delete(tabId);
      continue;
    }
    if (tab.inCall && (best === null || tab.since > best.since)) best = { tabId, ...tab };
  }
  return best;
}

function pushState() {
  const target = targetTab();
  post({
    type: 'state',
    inCall: target !== null,
    muted: target?.muted ?? false,
    tabId: target?.tabId ?? null,
  });
}

chrome.runtime.onMessage.addListener((message, sender) => {
  if (message?.type !== 'state' || !sender.tab) return;
  const previous = meetTabs.get(sender.tab.id);
  meetTabs.set(sender.tab.id, {
    inCall: message.inCall === true,
    muted: message.muted === true,
    seen: Date.now(),
    since: message.inCall ? (previous?.inCall ? previous.since : Date.now()) : 0,
  });
  pushState();
});

chrome.tabs.onRemoved.addListener((tabId) => {
  if (meetTabs.delete(tabId)) pushState();
});

async function onAppMessage(message) {
  if (message?.type === 'hello_ack') {
    retryMs = 1000;
    console.info('Hushbud: connected to app', message.app);
    return;
  }
  if (message?.type !== 'toggle') return;
  const target = targetTab();
  if (!target) {
    post({ type: 'toggled', id: message.id, ok: false, err: 'no_call' });
    return;
  }
  try {
    const reply = await chrome.tabs.sendMessage(target.tabId, { type: 'toggle' });
    post({ type: 'toggled', id: message.id, ok: reply?.ok === true, muted: reply?.muted, err: reply?.err });
  } catch (error) {
    post({ type: 'toggled', id: message.id, ok: false, err: String(error?.message ?? error) });
  }
}

// Open Meet tabs don't get the content script when the extension is installed,
// updated or reloaded; inject it so they work without a page refresh.
chrome.runtime.onInstalled.addListener(async () => {
  const tabs = await chrome.tabs.query({ url: 'https://meet.google.com/*' });
  for (const tab of tabs) {
    chrome.scripting.executeScript({ target: { tabId: tab.id }, files: ['content.js'] }).catch(() => {});
  }
});

connect();
