import { LABELS } from './rules.js';

const $ = (id) => document.getElementById(id);

const ago = (t) => {
  const s = Math.max(1, Math.round((Date.now() - t) / 1000));
  if (s < 60) return `${s}s ago`;
  if (s < 3600) return `${Math.round(s / 60)}m ago`;
  if (s < 86400) return `${Math.round(s / 3600)}h ago`;
  return `${Math.round(s / 86400)}d ago`;
};

function render(state) {
  if (!state) return;
  const { config, connected, lastSync, recent } = state;
  $('dot').className = `dot ${connected ? 'on' : 'off'}`;
  $('status').textContent = connected ? 'Connected to Nur' : 'Nur app offline: using built-in rules';
  $('cats').replaceChildren(...(config.enabled ? config.categories : []).map((c) => {
    const el = document.createElement('span');
    el.className = 'chip';
    el.textContent = LABELS[c] || c;
    return el;
  }));
  if (!config.enabled) $('cats').textContent = 'The shield is switched off in the Nur app.';
  $('mode').textContent = config.kidsMode ? 'Kids mode is on: YouTube Restricted Mode and SafeSearch are enforced.' : '';
  $('sync').textContent = lastSync ? `Synced ${ago(lastSync)}` : 'Never synced with the app';
  const list = $('recent');
  if (!recent.length) {
    const li = document.createElement('li');
    li.className = 'muted';
    li.textContent = 'Nothing blocked yet.';
    list.replaceChildren(li);
    return;
  }
  list.replaceChildren(...recent.slice(0, 12).map((e) => {
    const li = document.createElement('li');
    const t = document.createElement('span');
    t.className = 't';
    t.textContent = `${e.type === 'blocked_site' ? 'Site' : 'Video'}: ${e.title || e.url || 'Blocked'}`;
    const r = document.createElement('span');
    r.className = 'r';
    r.textContent = `${e.reason || ''} · ${ago(e.at)}`;
    li.append(t, r);
    return li;
  }));
}

chrome.runtime.sendMessage({ type: 'status' }).then(render);
chrome.runtime.sendMessage({ type: 'sync' }).then(render);
$('refresh').addEventListener('click', async () => {
  $('refresh').textContent = 'Syncing…';
  render(await chrome.runtime.sendMessage({ type: 'sync' }));
  $('refresh').textContent = 'Sync now';
});
