// Nur Shield service worker: talks to the Nur Mac app over http://127.0.0.1:47800, keeps the
// site-blocking rules up to date, and falls back to built-in rules when the app is not running.
import { classifyLocal, DEFAULT_BLOCKLIST, DEFAULT_CATEGORIES, HOST_KEYWORDS, reasonForHost } from './rules.js';

const BRIDGE = 'http://127.0.0.1:47800';
const DEFAULT_CONFIG = {
  enabled: true, kidsMode: false, categories: DEFAULT_CATEGORIES, blockedDomains: [], allowlist: [], allowedChannels: [],
};
const MAX_RECENT = 100;

// ---------- bridge ----------

async function bridge(path, { method = 'GET', body, timeout = 3000 } = {}) {
  const ctrl = new AbortController();
  const t = setTimeout(() => ctrl.abort(), timeout);
  try {
    const res = await fetch(BRIDGE + path, {
      method,
      headers: body ? { 'Content-Type': 'application/json' } : undefined,
      body: body ? JSON.stringify(body) : undefined,
      signal: ctrl.signal,
      cache: 'no-store',
    });
    if (!res.ok) throw new Error(`HTTP ${res.status}`);
    return await res.json();
  } finally {
    clearTimeout(t);
  }
}

async function getState() {
  const s = await chrome.storage.local.get(['config', 'connected', 'lastSync', 'lastContact', 'recent']);
  return {
    config: { ...DEFAULT_CONFIG, ...(s.config || {}) },
    connected: !!s.connected,
    lastSync: s.lastSync || null,
    lastContact: s.lastContact || null,
    recent: s.recent || [],
  };
}

async function setConnected(connected) {
  const { connected: was } = await chrome.storage.local.get('connected');
  if (was !== connected) await chrome.storage.local.set({ connected });
  if (connected) await chrome.storage.local.set({ lastContact: Date.now() });
  chrome.action.setBadgeText({ text: connected ? '' : '!' });
  chrome.action.setBadgeBackgroundColor({ color: '#7A7580' });
  chrome.action.setTitle({ title: connected ? 'Nur Shield: connected to Nur' : 'Nur Shield: Nur app offline (built-in rules)' });
}

let syncing = null;
async function syncConfig() {
  if (syncing) return syncing;
  syncing = (async () => {
    let config;
    try {
      const c = await bridge('/config');
      config = { ...DEFAULT_CONFIG, ...c };
      await chrome.storage.local.set({ config, lastSync: Date.now() });
      await setConnected(true);
    } catch {
      config = (await getState()).config;   // keep the last config we got from the app
      await setConnected(false);
    }
    await applySiteRules(config);
    return config;
  })();
  try { return await syncing; } finally { syncing = null; }
}

// ---------- site blocking (declarativeNetRequest) ----------

const escapeRe = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
const blockedPage = (id) => `chrome-extension://${id}/blocked.html#\\0`;

function buildRules(config) {
  if (!config.enabled) return [];
  const rules = [];
  let id = 1;
  const allow = [...new Set(config.allowlist || [])];
  if (allow.length) {
    rules.push({
      id: id++, priority: 10, action: { type: 'allow' },
      condition: { requestDomains: allow, resourceTypes: ['main_frame', 'sub_frame'] },
    });
  }
  const cats = config.categories || [];
  const domains = new Set(config.blockedDomains || []);
  for (const [cat, list] of Object.entries(DEFAULT_BLOCKLIST)) if (cats.includes(cat)) list.forEach((d) => domains.add(d));
  domains.delete('127.0.0.1');
  for (const d of domains) {
    // Redirect whole pages to the cute blocked page (the URL rides along in the hash)…
    rules.push({
      id: id++, priority: 2,
      action: { type: 'redirect', redirect: { regexSubstitution: blockedPage(chrome.runtime.id) } },
      condition: { regexFilter: `^https?://([a-z0-9-]+\\.)*${escapeRe(d)}([:/?#].*)?$`, resourceTypes: ['main_frame'] },
    });
  }
  // …and simply block them inside frames.
  if (domains.size) {
    rules.push({ id: id++, priority: 2, action: { type: 'block' },
      condition: { requestDomains: [...domains], resourceTypes: ['sub_frame'] } });
  }
  const words = Object.entries(HOST_KEYWORDS).filter(([c]) => cats.includes(c)).flatMap(([, w]) => w);
  if (words.length) {
    rules.push({
      id: id++, priority: 1,
      action: { type: 'redirect', redirect: { regexSubstitution: blockedPage(chrome.runtime.id) } },
      condition: { regexFilter: `^https?://[^/?#]*(${words.map(escapeRe).join('|')})[^/?#]*([/?#].*)?$`, resourceTypes: ['main_frame'] },
    });
  }
  if (config.kidsMode) {
    // Kids mode: YouTube Restricted Mode (official header) and Google SafeSearch.
    rules.push({
      id: id++, priority: 1,
      action: { type: 'modifyHeaders', requestHeaders: [{ header: 'YouTube-Restrict', operation: 'set', value: 'Moderate' }] },
      condition: { requestDomains: ['youtube.com', 'youtube-nocookie.com', 'youtubei.googleapis.com'],
        resourceTypes: ['main_frame', 'sub_frame', 'xmlhttprequest'] },
    });
    // Already SafeSearch: let it through so the redirect below can't loop.
    rules.push({ id: id++, priority: 3, action: { type: 'allow' },
      condition: { regexFilter: '^https://www\\.google\\.[a-z.]+/search\\?(.*&)?safe=active', resourceTypes: ['main_frame'] } });
    rules.push({
      id: id++, priority: 1,
      action: { type: 'redirect', redirect: { transform: { queryTransform: { addOrReplaceParams: [{ key: 'safe', value: 'active' }] } } } },
      condition: { regexFilter: '^https://www\\.google\\.[a-z.]+/search\\?', resourceTypes: ['main_frame'] },
    });
  }
  return rules;
}

let lastRulesKey = '';
async function applySiteRules(config) {
  const rules = buildRules(config);
  const key = JSON.stringify(rules);
  if (key === lastRulesKey) return;
  const existing = await chrome.declarativeNetRequest.getDynamicRules();
  try {
    await chrome.declarativeNetRequest.updateDynamicRules({ removeRuleIds: existing.map((r) => r.id), addRules: rules });
    lastRulesKey = key;
  } catch (e) {
    console.warn('Nur: could not update site rules', e);
  }
}

// ---------- classification ----------

const memo = new Map();   // title|channel -> result (per service-worker lifetime)

async function classify(items) {
  const { config } = await getState();
  const keyOf = (i) => `${(i.title || '').toLowerCase()}|${(i.channel || '').toLowerCase()}|${(config.categories || []).join(',')}|${config.kidsMode ? 'k' : ''}`;
  const out = new Map();
  const todo = [];
  for (const i of items) {
    const hit = memo.get(keyOf(i));
    if (hit) out.set(i.id, { ...hit, id: i.id }); else todo.push(i);
  }
  let source = 'cache';
  if (todo.length) {
    try {
      const res = await bridge('/classify', { method: 'POST', body: { items: todo }, timeout: 12000 });
      // Older Nur apps send only `block`: derive the level.
      for (const r of res.results || []) out.set(r.id, { ...r, level: r.level || (r.block ? 'block' : 'allow') });
      source = 'nur';
      setConnected(true);
    } catch {
      for (const r of classifyLocal(todo, config)) out.set(r.id, r);
      source = 'local';
      setConnected(false);
    }
    for (const i of todo) {
      const r = out.get(i.id);
      if (r) memo.set(keyOf(i), r);
    }
    if (memo.size > 4000) memo.clear();
  }
  return { results: items.map((i) => out.get(i.id) || { id: i.id, block: false, level: 'allow' }), source, config };
}

// ---------- events ----------

// Events arrive in bursts (a feed full of tiles): queue them so storage writes don't overwrite each other.
let eventChain = Promise.resolve();
function recordEvent(event) {
  const run = eventChain.then(() => recordEventNow(event));
  eventChain = run.catch(() => {});
  return run;
}

async function recordEventNow(event) {
  const { recent } = await getState();
  // One line per video in the popup, even if it was seen in the feed and then on its watch page.
  const same = (e) => e.type === event.type && e.title === event.title && Date.now() - e.at < 10 * 60 * 1000;
  if (!recent.some(same)) recent.unshift({ ...event, at: Date.now() });
  await chrome.storage.local.set({ recent: recent.slice(0, MAX_RECENT) });
  bridge('/event', { method: 'POST', body: event })
    .then(() => setConnected(true))
    .catch(() => setConnected(false));   // the app is offline; the block still happened locally
}

// ---------- wiring ----------

chrome.runtime.onMessage.addListener((msg, sender, sendResponse) => {
  (async () => {
    switch (msg?.type) {
      case 'classify':
        return classify(Array.isArray(msg.items) ? msg.items.slice(0, 60) : []);
      case 'classifyQuick': {   // built-in rules only, for an instant first pass
        const { config } = await getState();
        return { results: classifyLocal(Array.isArray(msg.items) ? msg.items.slice(0, 60) : [], config) };
      }
      case 'event':
        await recordEvent(msg.event);
        return { ok: true };
      case 'siteBlocked': {
        const { config } = await getState();
        let host = '';
        try { host = new URL(msg.url).hostname; } catch { /* keep empty */ }
        const reason = reasonForHost(host, config);
        await recordEvent({ type: 'blocked_site', url: msg.url, title: host || msg.url, reason, location: 'site' });
        return { reason, host, kidsMode: !!config.kidsMode };
      }
      case 'config':
        return (await getState()).config;
      case 'status': {
        const s = await getState();
        return s;
      }
      case 'sync': {
        await syncConfig();
        return getState();
      }
      default:
        return { error: 'unknown message' };
    }
  })().then(sendResponse, (e) => sendResponse({ error: String(e) }));
  return true;   // async response
});

chrome.runtime.onInstalled.addListener(() => {
  chrome.alarms.create('nur-sync', { periodInMinutes: 0.5 });
  syncConfig();
});
chrome.runtime.onStartup.addListener(() => {
  chrome.alarms.create('nur-sync', { periodInMinutes: 0.5 });
  syncConfig();
});
chrome.alarms.onAlarm.addListener((a) => { if (a.name === 'nur-sync') syncConfig(); });
syncConfig();
