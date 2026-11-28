// Nur Shield on YouTube: finds video tiles (home, search, sidebar, Shorts), asks Nur which ones to hide,
// and covers them with a "Hidden by Nur" overlay. Blocked watch / Shorts pages are paused and covered.
(() => {
  if (window.__nurShield) return;
  window.__nurShield = true;

  const CAT_SVG = `<svg class="nur-cat" viewBox="0 0 64 64" aria-hidden="true">
    <path d="M12 27 L14 7 L27 18 Q32 16.5 37 18 L50 7 L52 27 Q56 35 52 45 Q46 57 32 57 Q18 57 12 45 Q8 35 12 27Z"
      fill="#F7F0E3" stroke="#2A2320" stroke-width="3" stroke-linejoin="round"/>
    <path d="M17 12 L19 22 L24 18Z M47 12 L45 22 L40 18Z" fill="#E8B7A8"/>
    <path d="M34.5 13.5 a5 5 0 1 0 0 9 a4 4 0 1 1 0 -9z" fill="#F2B640"/>
    <ellipse cx="23" cy="35" rx="8.5" ry="6.5" fill="#F7F0E3" stroke="#2A2320" stroke-width="2.6"/>
    <ellipse cx="41" cy="35" rx="8.5" ry="6.5" fill="#F7F0E3" stroke="#2A2320" stroke-width="2.6"/>
    <path d="M20 31.5 v3 M23 30.5 v3.5 M26 31.5 v3 M38 31.5 v3 M41 30.5 v3.5 M44 31.5 v3" stroke="#2A2320" stroke-width="1.6" stroke-linecap="round"/>
    <path d="M30 44 h4 l-2 2.4z" fill="#E58C8A" stroke="#2A2320" stroke-width="1" stroke-linejoin="round"/>
    <path d="M32 46.4 q-2.6 3 -5 1.2 M32 46.4 q2.6 3 5 1.2" stroke="#2A2320" stroke-width="1.7" fill="none" stroke-linecap="round"/>
  </svg>`;

  const TILE_SEL = [
    'ytd-rich-item-renderer', 'ytd-video-renderer', 'ytd-compact-video-renderer', 'ytd-grid-video-renderer',
    'ytd-reel-item-renderer', 'ytd-playlist-video-renderer', 'ytd-playlist-panel-video-renderer', 'ytd-movie-renderer',
    'yt-lockup-view-model', 'ytm-shorts-lockup-view-model', 'ytm-shorts-lockup-view-model-v2', 'ytd-rich-grid-media',
    'ytd-compact-radio-renderer', 'ytd-radio-renderer', 'ytd-endscreen-element-renderer'
  ].join(',');
  const TITLE_SEL = '#video-title, #video-title-link, .yt-lockup-metadata-view-model__title, ' +
    '.shortsLockupViewModelHostMetadataTitle, .shortsLockupViewModelHostOutsideMetadataTitle, h3, .ytp-ce-element-title';
  const CHANNEL_SEL = 'ytd-channel-name #text, ytd-channel-name a, #channel-name #text, ' +
    '.yt-content-metadata-view-model__metadata-text, .yt-content-metadata-view-model-wiz__metadata-text, #byline';

  let config = { enabled: true, kidsMode: false };
  const verdicts = new Map();          // key -> {block, reason}
  const queue = new Map();             // key -> item
  const reported = new Set();          // ids already sent as events
  let flushTimer = null;
  let alive = true;

  const send = (msg) => new Promise((resolve) => {
    if (!alive) return resolve(null);
    try {
      chrome.runtime.sendMessage(msg, (res) => {
        if (chrome.runtime.lastError) return resolve(null);
        resolve(res);
      });
    } catch {
      alive = false;   // extension reloaded: this old content script should stop
      resolve(null);
    }
  });

  const text = (el) => (el?.getAttribute?.('title') || el?.textContent || '').replace(/\s+/g, ' ').trim();

  function videoIdFrom(href) {
    if (!href) return null;
    try {
      const u = new URL(href, location.origin);
      if (u.pathname.startsWith('/shorts/')) return u.pathname.split('/')[2] || null;
      return u.searchParams.get('v');
    } catch { return null; }
  }

  function extract(tile) {
    let title = '';
    for (const el of tile.querySelectorAll(TITLE_SEL)) { title = text(el); if (title) break; }
    if (!title) title = (tile.querySelector('a[aria-label]')?.getAttribute('aria-label') || '').trim();
    if (!title) return null;
    let channel = '';
    for (const el of tile.querySelectorAll(CHANNEL_SEL)) { channel = text(el); if (channel) break; }
    const link = tile.querySelector('a[href*="/watch"], a[href*="/shorts/"]');
    const vid = videoIdFrom(link?.getAttribute('href'));
    const desc = text(tile.querySelector('#description-text, .metadata-snippet-text'));
    return { id: vid || `t:${title.slice(0, 80)}`, title: title.slice(0, 300), channel: channel.slice(0, 120),
      description: desc.slice(0, 300), url: link ? new URL(link.getAttribute('href'), location.origin).href : '' };
  }

  const keyOf = (item) => `${item.title}|${item.channel}`;

  // ---------- overlay ----------

  function cover(host, reason, { big = false } = {}) {
    let ov = host.querySelector(':scope > .nur-overlay');
    if (!ov) {
      ov = document.createElement('div');
      ov.className = 'nur-overlay' + (big ? ' nur-big' : '');
      ov.setAttribute('role', 'note');
      host.appendChild(ov);
      ['click', 'mousedown', 'mouseup', 'pointerdown', 'auxclick', 'contextmenu'].forEach((t) =>
        ov.addEventListener(t, (e) => {
          if (e.target.closest('.nur-btn')) return;
          e.preventDefault(); e.stopPropagation();
        }, true));
    }
    const reveal = config.kidsMode ? '' : '<button class="nur-btn nur-reveal" type="button">Show anyway</button>';
    const back = big ? '<button class="nur-btn nur-back" type="button">Go back</button>' : '';
    ov.innerHTML = `<div class="nur-card">${CAT_SVG}<div class="nur-text"><b>Hidden by Nur</b>` +
      `<span>${escapeHtml(reason || 'Not for now')}</span>` +
      (config.kidsMode && big ? '<span class="nur-ask">Ask a parent if you think this is a mistake.</span>' : '') +
      `</div><div class="nur-actions">${back}${reveal}</div></div>`;
    ov.querySelector('.nur-reveal')?.addEventListener('click', (e) => {
      e.preventDefault(); e.stopPropagation();
      host.classList.remove('nur-hidden'); host.dataset.nurRevealed = '1'; ov.remove();
      if (big) unblockPlayer();
    });
    ov.querySelector('.nur-back')?.addEventListener('click', (e) => {
      e.preventDefault(); e.stopPropagation();
      if (history.length > 1) history.back(); else location.href = 'https://www.youtube.com/';
    });
    host.classList.add('nur-hidden');
  }

  function uncover(host) {
    host.classList.remove('nur-hidden');
    host.querySelector(':scope > .nur-overlay')?.remove();
  }

  const escapeHtml = (s) => String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

  // ---------- tiles ----------

  function isOuterTile(el) {
    const parent = el.parentElement?.closest(TILE_SEL);
    return !parent;
  }

  function scan(root = document) {
    if (!config.enabled || !alive) return;
    const tiles = root.querySelectorAll ? root.querySelectorAll(TILE_SEL) : [];
    for (const tile of tiles) {
      if (!isOuterTile(tile)) continue;
      const item = extract(tile);
      if (!item) continue;
      const key = keyOf(item);
      if (tile.dataset.nurKey === key) continue;           // already handled this content
      if (tile.dataset.nurKey) { uncover(tile); delete tile.dataset.nurRevealed; } // YouTube recycled the element
      tile.dataset.nurKey = key;
      const v = verdicts.get(key);
      if (v) { apply(tile, item, v); continue; }
      queue.set(key, item);
    }
    if (queue.size) scheduleFlush();
  }

  function apply(tile, item, v) {
    if (v.block && !tile.dataset.nurRevealed) {
      cover(tile, v.reason);
      if (!reported.has(item.id)) {
        reported.add(item.id);
        send({ type: 'event', event: { type: 'blocked_video', url: item.url, title: item.title, reason: v.reason || 'Hidden by Nur',
          location: location.pathname.startsWith('/shorts') ? 'shorts' : 'feed' } });
      }
    } else if (!v.block) {
      uncover(tile);
    }
  }

  function scheduleFlush() {
    if (flushTimer) return;
    flushTimer = setTimeout(flush, 250);
  }

  async function flush() {
    flushTimer = null;
    const batch = [...queue.entries()].slice(0, 30);
    batch.forEach(([k]) => queue.delete(k));
    if (!batch.length) return;
    const items = batch.map(([, i]) => ({ id: i.id, title: i.title, channel: i.channel, description: i.description }));
    const res = await send({ type: 'classify', items });
    if (res?.config) config = { ...config, ...res.config };
    const byId = new Map((res?.results || []).map((r) => [r.id, r]));
    for (const [key, item] of batch) {
      const r = byId.get(item.id) || { block: false };
      verdicts.set(key, { block: !!r.block, reason: r.reason });
    }
    // Apply to every tile currently showing these items.
    for (const tile of document.querySelectorAll(TILE_SEL)) {
      const key = tile.dataset.nurKey;
      if (!key) continue;
      const v = verdicts.get(key);
      const item = batch.find(([k]) => k === key)?.[1];
      if (v && item) apply(tile, item, v);
    }
    if (queue.size) scheduleFlush();
  }

  // ---------- watch & Shorts pages ----------

  let playerBlock = null;     // {id, reason}
  let checkingId = null;

  function playerHost() {
    if (location.pathname.startsWith('/shorts/')) {
      return document.querySelector('ytd-reel-video-renderer[is-active] #player-container') ||
        document.querySelector('ytd-reel-video-renderer[is-active]') || document.querySelector('#shorts-player');
    }
    return document.querySelector('#movie_player') || document.querySelector('ytd-player');
  }

  function pauseAll() {
    document.querySelectorAll('video').forEach((v) => { try { v.pause(); v.muted = true; } catch { /* ignore */ } });
  }

  document.addEventListener('play', (e) => {
    if (playerBlock && e.target instanceof HTMLVideoElement) { e.target.pause(); e.target.muted = true; }
  }, true);

  function blockPlayer(id, reason) {
    playerBlock = { id, reason };
    pauseAll();
    const host = playerHost();
    if (host) {
      if (getComputedStyle(host).position === 'static') host.style.position = 'relative';
      cover(host, reason, { big: true });
    }
  }

  function unblockPlayer() {
    playerBlock = null;
    document.querySelectorAll('.nur-overlay.nur-big').forEach((o) => { o.parentElement?.classList.remove('nur-hidden'); o.remove(); });
  }

  function currentVideoId() {
    if (location.pathname === '/watch') return new URLSearchParams(location.search).get('v');
    if (location.pathname.startsWith('/shorts/')) return location.pathname.split('/')[2] || null;
    return null;
  }

  function watchTitle(id) {
    if (location.pathname === '/watch') {
      const flexy = document.querySelector('ytd-watch-flexy');
      if (flexy && flexy.getAttribute('video-id') && flexy.getAttribute('video-id') !== id) return '';
      return text(document.querySelector('ytd-watch-metadata h1 yt-formatted-string, ytd-watch-metadata h1, h1.title'));
    }
    const active = document.querySelector('ytd-reel-video-renderer[is-active]');
    return text(active?.querySelector('h2, .title, yt-shorts-video-title-view-model, .ytShortsVideoTitleViewModelShortsVideoTitle')) ||
      document.title.replace(/^\(\d+\)\s*/, '').replace(/\s*-\s*YouTube$/, '').trim();
  }

  function watchChannel() {
    return text(document.querySelector('ytd-watch-metadata ytd-channel-name a, ytd-reel-video-renderer[is-active] ytd-channel-name a, ' +
      'ytd-reel-video-renderer[is-active] .ytReelChannelBarViewModelChannelName'));
  }

  let lastWatchTitle = '';
  async function checkWatch() {
    const id = currentVideoId();
    if (!id) { if (playerBlock) unblockPlayer(); return; }
    if (playerBlock && playerBlock.id !== id) unblockPlayer();
    if (checkingId === id || !config.enabled) return;
    checkingId = id;
    // Wait for YouTube's SPA to show the new video's title.
    let title = '';
    for (let i = 0; i < 30 && currentVideoId() === id; i++) {
      title = watchTitle(id);
      if (title && (title !== lastWatchTitle || i > 8)) break;
      await new Promise((r) => setTimeout(r, 300));
    }
    if (currentVideoId() !== id) { checkingId = null; return; }
    if (!title) { checkingId = null; return; }
    lastWatchTitle = title;
    const item = { id, title, channel: watchChannel(), description: '' };
    const res = await send({ type: 'classify', items: [item] });
    if (res?.config) config = { ...config, ...res.config };
    const r = res?.results?.[0];
    if (currentVideoId() === id && r?.block) {
      blockPlayer(id, r.reason);
      if (!reported.has(`w:${id}`)) {
        reported.add(`w:${id}`);
        send({ type: 'event', event: { type: 'blocked_video', url: location.href, title, reason: r.reason || 'Hidden by Nur',
          location: location.pathname.startsWith('/shorts') ? 'shorts' : 'watch' } });
      }
    }
    checkingId = null;
  }

  // Keep the player paused + covered even if YouTube re-renders it.
  setInterval(() => {
    if (!alive) return;
    if (playerBlock && currentVideoId() === playerBlock.id) {
      pauseAll();
      const host = playerHost();
      if (host && !host.querySelector(':scope > .nur-overlay')) cover(host, playerBlock.reason, { big: true });
    }
  }, 700);

  // ---------- wiring ----------

  let lastUrl = location.href;
  const onNavigate = () => {
    if (location.href === lastUrl) return;
    lastUrl = location.href;
    checkWatch();
    setTimeout(() => scan(), 400);
  };

  const observer = new MutationObserver((mutations) => {
    if (!config.enabled || !alive) return;
    let added = false;
    for (const m of mutations) {
      if (m.addedNodes.length || m.type === 'attributes') { added = true; break; }
    }
    if (added) scheduleScan();
    if (location.href !== lastUrl) onNavigate();
  });

  let scanTimer = null;
  function scheduleScan() {
    if (scanTimer) return;
    scanTimer = setTimeout(() => { scanTimer = null; scan(); }, 300);
  }

  function unhideAll() {
    document.querySelectorAll('.nur-overlay').forEach((o) => { o.parentElement?.classList.remove('nur-hidden'); o.remove(); });
    document.querySelectorAll('[data-nur-key]').forEach((t) => { delete t.dataset.nurKey; });
    playerBlock = null;
  }

  async function init() {
    const c = await send({ type: 'config' });
    if (c) config = { ...config, ...c };
    observer.observe(document.documentElement, { childList: true, subtree: true, attributes: true, attributeFilter: ['title', 'href'] });
    window.addEventListener('yt-navigate-finish', onNavigate);
    window.addEventListener('popstate', onNavigate);
    scan();
    checkWatch();
  }

  chrome.storage.onChanged.addListener((changes) => {
    if (!changes.config) return;
    const next = { ...config, ...changes.config.newValue };
    const changed = JSON.stringify([next.enabled, next.categories, next.allowedChannels, next.kidsMode]) !==
      JSON.stringify([config.enabled, config.categories, config.allowedChannels, config.kidsMode]);
    config = next;
    if (!changed) return;
    verdicts.clear();
    unhideAll();
    if (config.enabled) { scan(); checkWatch(); }
  });

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', init, { once: true });
  else init();
})();
