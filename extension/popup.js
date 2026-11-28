import { LABELS } from './rules.js';

const $ = (id) => document.getElementById(id);
let state = null;
let filter = 'all';

const ago = (t) => {
  const s = Math.max(1, Math.round((Date.now() - t) / 1000));
  if (s < 60) return `${s}s ago`;
  if (s < 3600) return `${Math.round(s / 60)}m ago`;
  if (s < 86400) return `${Math.round(s / 3600)}h ago`;
  return `${Math.round(s / 86400)}d ago`;
};

const kindOf = (e) => (e.type === 'warned_video' ? 'warn' : e.type === 'blocked_site' ? 'site' : 'block');
const BADGE = { warn: 'Warned', block: 'Hidden', site: 'Site' };

function render(next) {
  if (next && !next.error) state = next;
  if (!state) return;
  const { config, connected, lastSync, lastContact, recent } = state;

  $('dot').className = `dot ${connected ? 'on' : 'off'}`;
  $('status').textContent = connected ? 'Connected to Nur' : 'Nur app offline: using built-in rules';
  $('bigdot').className = `big-dot ${connected ? 'on' : 'off'}`;
  $('conn').textContent = connected ? 'Connected to the Nur app' : 'Not connected to the Nur app';
  $('connsub').textContent = connected
    ? `Nur is checking videos on this Mac${lastContact ? ` · last contact ${ago(lastContact)}` : ''}`
    : 'Open Nur on your Mac. Until then the built-in rules keep working.';

  const start = new Date(); start.setHours(0, 0, 0, 0);
  const today = recent.filter((e) => e.at >= start.getTime());
  $('nblock').textContent = today.filter((e) => kindOf(e) !== 'warn').length;
  $('nwarn').textContent = today.filter((e) => kindOf(e) === 'warn').length;

  $('cats').replaceChildren(...(config.enabled ? config.categories : []).map((c) => {
    const el = document.createElement('span');
    el.className = 'chip';
    el.textContent = LABELS[c] || c;
    return el;
  }));
  if (!config.enabled) $('cats').textContent = 'The shield is switched off in the Nur app.';
  $('mode').textContent = config.kidsMode
    ? 'Kids mode is on: sensitive news is hidden too, and YouTube Restricted Mode and SafeSearch are enforced.'
    : 'Sensitive news is blurred with a warning, not hidden.';
  $('sync').textContent = lastSync ? `Synced ${ago(lastSync)}` : 'Never synced with the app';

  const list = $('recent');
  const shown = recent.filter((e) => filter === 'all' || (filter === 'warn' ? kindOf(e) === 'warn' : kindOf(e) !== 'warn'));
  if (!shown.length) {
    const li = document.createElement('li');
    li.className = 'muted';
    li.textContent = filter === 'warn' ? 'No warnings yet.' : filter === 'block' ? 'Nothing hidden yet.' : 'Nothing blocked or warned yet.';
    list.replaceChildren(li);
    return;
  }
  list.replaceChildren(...shown.slice(0, 15).map((e) => {
    const li = document.createElement('li');
    const badge = document.createElement('span');
    badge.className = `badge ${kindOf(e)}`;
    badge.textContent = BADGE[kindOf(e)];
    const body = document.createElement('span');
    body.className = 'body';
    const t = document.createElement('span');
    t.className = 't';
    t.textContent = e.title || e.url || 'Video';
    const r = document.createElement('span');
    r.className = 'r';
    r.textContent = `${e.reason || ''}${e.location ? ` · ${e.location}` : ''} · ${ago(e.at)}`;
    body.append(t, r);
    li.append(badge, body);
    return li;
  }));
}

document.querySelectorAll('.tab').forEach((b) => b.addEventListener('click', () => {
  filter = b.dataset.f;
  document.querySelectorAll('.tab').forEach((x) => x.classList.toggle('on', x === b));
  render();
}));

chrome.runtime.sendMessage({ type: 'status' }).then(render);
chrome.runtime.sendMessage({ type: 'sync' }).then(render);
chrome.storage.onChanged.addListener(() => chrome.runtime.sendMessage({ type: 'status' }).then(render));
$('refresh').addEventListener('click', async () => {
  $('refresh').textContent = 'Syncing…';
  render(await chrome.runtime.sendMessage({ type: 'sync' }));
  $('refresh').textContent = 'Sync now';
});
