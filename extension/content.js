// Nur Shield on YouTube: finds video tiles (home, search, sidebar, Shorts), asks Nur about each one, and
// shows it (allow), softly blurs it behind "Sensitive news · tap to view" (warn), or covers it with
// "Hidden by Nur" (block). Warned and blocked watch / Shorts pages stay paused behind a Nur modal.
(() => {
  if (window.__nurShield) return;
  window.__nurShield = true;

  // Paws over the eyes: used on hidden tiles.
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

  // Wide-eyed, a little worried, holding a gold crescent: used in the modal.
  const MODAL_CAT_SVG = `<svg class="nur-modal-cat" viewBox="0 0 120 120" aria-hidden="true">
    <path d="M96 92 q20 -6 14 -26 q-3 -9 -10 -6" fill="none" stroke="#2A2320" stroke-width="9" stroke-linecap="round"/>
    <path d="M96 92 q20 -6 14 -26 q-3 -9 -10 -6" fill="none" stroke="#F7F0E3" stroke-width="5" stroke-linecap="round"/>
    <circle cx="100" cy="60" r="4" fill="#F2B640"/>
    <ellipse cx="60" cy="96" rx="30" ry="18" fill="#F7F0E3" stroke="#2A2320" stroke-width="3.5"/>
    <path d="M24 52 L27 16 L48 34 Q60 31 72 34 L93 16 L96 52 Q102 66 95 80 Q85 98 60 98 Q35 98 25 80 Q18 66 24 52Z"
      fill="#F7F0E3" stroke="#2A2320" stroke-width="3.5" stroke-linejoin="round"/>
    <path d="M31 24 L33 40 L42 33Z M89 24 L87 40 L78 33Z" fill="#E8B7A8"/>
    <path d="M63 25 a7 7 0 1 0 0 12 a5.5 5.5 0 1 1 0 -12z" fill="#F2B640"/>
    <ellipse cx="44" cy="62" rx="7" ry="8.5" fill="#2A2320"/><ellipse cx="76" cy="62" rx="7" ry="8.5" fill="#2A2320"/>
    <circle cx="46.5" cy="58.5" r="2.6" fill="#F7F0E3"/><circle cx="78.5" cy="58.5" r="2.6" fill="#F7F0E3"/>
    <ellipse cx="44" cy="63" rx="4.2" ry="5" fill="#F2B640" opacity=".55"/><ellipse cx="76" cy="63" rx="4.2" ry="5" fill="#F2B640" opacity=".55"/>
    <path d="M36 50 q6 -4 12 -1 M84 50 q-6 -4 -12 -1" stroke="#2A2320" stroke-width="2.4" fill="none" stroke-linecap="round"/>
    <path d="M56 73 h8 l-4 4.5z" fill="#E58C8A" stroke="#2A2320" stroke-width="1.4" stroke-linejoin="round"/>
    <path d="M54 83 q6 -4 12 0" stroke="#2A2320" stroke-width="2.4" fill="none" stroke-linecap="round"/>
    <ellipse cx="33" cy="76" rx="6" ry="3.5" fill="#E8B7A8" opacity=".6"/><ellipse cx="87" cy="76" rx="6" ry="3.5" fill="#E8B7A8" opacity=".6"/>
    <ellipse cx="46" cy="102" rx="9" ry="6" fill="#F7F0E3" stroke="#2A2320" stroke-width="3"/>
    <ellipse cx="74" cy="102" rx="9" ry="6" fill="#F7F0E3" stroke="#2A2320" stroke-width="3"/>
  </svg>`;

  // Selectors for TODAY's YouTube (checked 2026-11-28). YouTube changes markup often: keep old and new names.
  const TILE_SEL = [
    'ytd-rich-item-renderer', 'ytd-video-renderer', 'ytd-compact-video-renderer', 'ytd-grid-video-renderer',
    'ytd-reel-item-renderer', 'ytd-playlist-video-renderer', 'ytd-playlist-panel-video-renderer', 'ytd-movie-renderer',
    'yt-lockup-view-model', 'ytm-shorts-lockup-view-model', 'ytm-shorts-lockup-view-model-v2', 'ytd-rich-grid-media',
    'ytd-compact-radio-renderer', 'ytd-radio-renderer', 'ytd-endscreen-element-renderer',
  ].join(',');
  const TITLE_SEL = [
    '#video-title', '#video-title-link', 'a.ytLockupMetadataViewModelTitle', 'h3.ytLockupMetadataViewModelHeadingReset',
    '.yt-lockup-metadata-view-model__title', '.yt-lockup-metadata-view-model-wiz__title',
    '.shortsLockupViewModelHostMetadataTitle', '.shortsLockupViewModelHostOutsideMetadataTitle', 'h3', '.ytp-ce-element-title',
  ].join(', ');
  // In priority order: the first selector that gives a name wins (view counts and dates are skipped).
  const CHANNEL_SELS = [
    'ytd-channel-name #text', 'ytd-channel-name a', '#channel-name #text',
    '.ytContentMetadataViewModelMetadataRow:first-child .ytContentMetadataViewModelMetadataText',
    '.yt-content-metadata-view-model__metadata-row:first-child .yt-content-metadata-view-model__metadata-text',
    '.ytContentMetadataViewModelMetadataText', '.yt-content-metadata-view-model__metadata-text',
    '.yt-content-metadata-view-model-wiz__metadata-text', '#byline',
  ];
  const NOT_A_CHANNEL = /^(\d[\d.,]*\s*[kmb]?(\s*(views?|watching))?|.*\bago|live|new|\d+:\d+.*|streamed .*|premiere.*)$/i;
  const DESC_SEL = '.metadata-snippet-text, #description-text, .ytLockupMetadataViewModelDescription';

  let config = { enabled: true, kidsMode: false };
  const verdicts = new Map();          // key -> {level, reason, category}
  const queue = new Map();             // key -> item
  const reported = new Set();          // ids already sent as events
  const watchAnyway = new Set();       // video ids the viewer chose to watch after a warning (this tab)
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
  const escapeHtml = (s) => String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  const where = () => (location.pathname.startsWith('/shorts') ? 'shorts' : location.pathname === '/watch' ? 'watch' : 'feed');

  /** Bridge result -> what this page should do. Older apps only send `block`. Kids mode: a warning is a block. */
  function verdictOf(r) {
    const level = r?.level || (r?.block ? 'block' : 'allow');
    return { level, reason: r?.reason || '', category: r?.category || '' };
  }
  const effective = (v) => (v.level === 'warn' && config.kidsMode ? 'block' : v.level);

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
    outer: for (const sel of CHANNEL_SELS) {
      for (const el of tile.querySelectorAll(sel)) {
        const t = text(el);
        if (t && !NOT_A_CHANNEL.test(t)) { channel = t; break outer; }
      }
    }
    if (!channel) {
      const av = tile.querySelector('[aria-label^="Go to channel "]')?.getAttribute('aria-label');
      if (av) channel = av.replace(/^Go to channel /, '').trim();
    }
    const link = tile.querySelector('a[href*="/watch"], a[href*="/shorts/"]');
    const vid = videoIdFrom(link?.getAttribute('href'));
    const desc = text(tile.querySelector(DESC_SEL));
    return { id: vid || `t:${title.slice(0, 80)}`, vid, title: title.slice(0, 300), channel: channel.slice(0, 120),
      description: desc.slice(0, 300), url: link ? new URL(link.getAttribute('href'), location.origin).href : '' };
  }

  const keyOf = (item) => `${item.title}|${item.channel}`;

  function report(kind, id, data) {
    const key = `${kind}:${id}`;
    if (reported.has(key)) return;
    reported.add(key);
    send({ type: 'event', event: { type: kind, ...data } });
  }

  // ---------- tile UI ----------

  const swallow = (ov, types = ['click', 'mousedown', 'mouseup', 'pointerdown', 'pointerup', 'auxclick', 'contextmenu', 'dblclick']) =>
    types.forEach((t) => ov.addEventListener(t, (e) => {
      if (e.target.closest('.nur-btn')) return;
      e.preventDefault(); e.stopPropagation();
    }, true));

  /** "Hidden by Nur" cover. `big` covers a player. */
  function cover(host, reason, { big = false, buttons = true } = {}) {
    clearWarn(host);
    let ov = host.querySelector(':scope > .nur-overlay');
    if (!ov) {
      ov = document.createElement('div');
      ov.className = 'nur-overlay' + (big ? ' nur-big' : '');
      ov.setAttribute('role', 'note');
      host.appendChild(ov);
      swallow(ov);
    }
    const reveal = config.kidsMode || !buttons ? '' : '<button class="nur-btn nur-reveal" type="button">Show anyway</button>';
    ov.innerHTML = `<div class="nur-card">${CAT_SVG}<div class="nur-text"><b>Hidden by Nur</b>` +
      `<span>${escapeHtml(reason || 'Not for now')}</span></div><div class="nur-actions">${reveal}</div></div>`;
    ov.querySelector('.nur-reveal')?.addEventListener('click', (e) => {
      e.preventDefault(); e.stopPropagation();
      host.classList.remove('nur-hidden'); host.dataset.nurRevealed = '1'; ov.remove();
    });
    host.classList.add('nur-hidden');
  }

  /** Soft blur + "Sensitive news · tap to view". Tapping opens the Nur modal. */
  function warnTile(tile, item, v) {
    tile.querySelector(':scope > .nur-overlay')?.remove();
    tile.classList.remove('nur-hidden');
    let ov = tile.querySelector(':scope > .nur-warn');
    if (!ov) {
      ov = document.createElement('div');
      ov.className = 'nur-warn';
      ov.setAttribute('role', 'button');
      ov.setAttribute('tabindex', '0');
      ov.innerHTML = '<span class="nur-warn-chip"><span class="nur-warn-dot"></span>Sensitive news · tap to view</span>';
      tile.appendChild(ov);
      swallow(ov, ['mousedown', 'mouseup', 'pointerdown', 'pointerup', 'auxclick', 'contextmenu', 'dblclick']);
      const open = (e) => {
        e.preventDefault(); e.stopPropagation();
        const it = tile.__nurItem || item;
        showModal({
          kind: 'warn', title: it.title,
          onWatch: () => {
            if (it.vid) watchAnyway.add(it.vid);
            tile.dataset.nurRevealed = '1';
            clearWarn(tile);
            const link = tile.querySelector('a[href*="/watch"], a[href*="/shorts/"]');
            if (link) link.click(); else if (it.url) location.href = it.url;
          },
          onBack: () => {},
        });
      };
      ov.addEventListener('click', open, true);   // capture: YouTube's own link handlers never see the tap
      ov.addEventListener('keydown', (e) => { if (e.key === 'Enter' || e.key === ' ') open(e); });
    }
    ov.title = v.reason || 'Sensitive news';
    tile.classList.add('nur-warned');
  }

  function clearWarn(host) {
    host.classList.remove('nur-warned');
    host.querySelector(':scope > .nur-warn')?.remove();
  }

  function uncover(host) {
    host.classList.remove('nur-hidden');
    host.querySelector(':scope > .nur-overlay')?.remove();
    clearWarn(host);
  }

  // ---------- modal ----------

  let modal = null;

  /** kind: 'warn' (Watch anyway + Go back; kids mode: Go back only) or 'block' (Go back only). */
  function showModal({ kind, title, reason, onWatch, onBack }) {
    closeModal();
    const kids = !!config.kidsMode;
    const canWatch = kind === 'warn' && !kids && typeof onWatch === 'function';
    const heading = kind === 'warn' ? 'Sensitive news' : 'Hidden by Nur';
    const msg = kind === 'warn'
      ? 'This news video may show violence or distressing scenes.'
      : `Nur covered this video${reason ? `: ${reason}` : '.'}`;
    const ask = kids ? '<p class="nur-modal-ask">Ask a parent if you need to watch this.</p>' : '';
    const wrap = document.createElement('div');
    wrap.className = 'nur-modal-backdrop';
    wrap.dataset.kind = kind;
    wrap.innerHTML = `<div class="nur-modal" role="dialog" aria-modal="true" aria-labelledby="nur-modal-h">
      ${MODAL_CAT_SVG}
      <h2 id="nur-modal-h">${heading}</h2>
      <p class="nur-modal-msg">${escapeHtml(msg)}</p>
      ${title ? `<p class="nur-modal-title">${escapeHtml(title)}</p>` : ''}
      ${ask}
      <div class="nur-modal-actions">
        <button type="button" class="nur-mbtn nur-mbtn-back">Go back</button>
        ${canWatch ? '<button type="button" class="nur-mbtn nur-mbtn-watch">Watch anyway</button>' : ''}
      </div>
    </div>`;
    ['click', 'mousedown', 'pointerdown', 'keydown', 'wheel'].forEach((t) => wrap.addEventListener(t, (e) => e.stopPropagation()));
    wrap.querySelector('.nur-mbtn-back').addEventListener('click', (e) => { e.preventDefault(); closeModal(); onBack?.(); });
    wrap.querySelector('.nur-mbtn-watch')?.addEventListener('click', (e) => { e.preventDefault(); closeModal(); onWatch(); });
    wrap.addEventListener('keydown', (e) => {
      if (e.key === 'Escape') { e.preventDefault(); closeModal(); onBack?.(); }
    });
    (document.body || document.documentElement).appendChild(wrap);
    modal = wrap;
    setTimeout(() => wrap.querySelector(canWatch ? '.nur-mbtn-watch' : '.nur-mbtn-back')?.focus(), 30);
    return wrap;
  }

  function closeModal() {
    modal?.remove();
    modal = null;
  }

  const goBack = () => {
    if (history.length > 1) history.back(); else location.href = 'https://www.youtube.com/';
  };

  // ---------- tiles ----------

  const isOuterTile = (el) => !el.parentElement?.closest(TILE_SEL);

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
      tile.__nurItem = item;
      const v = verdicts.get(key);
      if (v) { apply(tile, item, v); continue; }
      queue.set(key, item);
    }
    if (queue.size) scheduleFlush();
  }

  function apply(tile, item, v) {
    const level = effective(v);
    tile.dataset.nurLevel = v.level;
    if (tile.dataset.nurRevealed) { uncover(tile); return; }
    if (level === 'block') {
      cover(tile, v.level === 'warn' ? 'Distressing news: ask a parent' : v.reason);
      report(v.level === 'warn' ? 'warned_video' : 'blocked_video', item.id,
        { url: item.url, title: item.title, reason: v.reason || 'Hidden by Nur', location: where() === 'shorts' ? 'shorts' : 'feed' });
    } else if (level === 'warn') {
      warnTile(tile, item, v);
      report('warned_video', item.id, { url: item.url, title: item.title, reason: v.reason || 'Sensitive news',
        location: where() === 'shorts' ? 'shorts' : 'feed' });
    } else {
      uncover(tile);
    }
  }

  function scheduleFlush() {
    if (flushTimer) return;
    flushTimer = setTimeout(flush, 200);
  }

  async function flush() {
    flushTimer = null;
    const batch = [...queue.entries()].slice(0, 30);
    batch.forEach(([k]) => queue.delete(k));
    if (!batch.length) return;
    const items = batch.map(([, i]) => ({ id: i.id, title: i.title, channel: i.channel, description: i.description }));
    // 1) Instant: the built-in rules (same lists as the app) cover obvious tiles right away…
    const quick = await send({ type: 'classifyQuick', items });
    if (quick?.results) {
      const byIdQ = new Map(quick.results.map((r) => [r.id, r]));
      for (const tile of document.querySelectorAll(TILE_SEL)) {
        const item = tile.__nurItem;
        const r = item && batch.some(([k]) => k === tile.dataset.nurKey) ? byIdQ.get(item.id) : null;
        if (r && verdictOf(r).level !== 'allow') apply(tile, item, verdictOf(r));
      }
    }
    // 2) …then Nur's answer (rules + its LLM) is final.
    const res = await send({ type: 'classify', items });
    if (res?.config) config = { ...config, ...res.config };
    const byId = new Map((res?.results || []).map((r) => [r.id, r]));
    for (const [key, item] of batch) verdicts.set(key, verdictOf(byId.get(item.id)));
    // Apply to every tile currently showing these items.
    const keys = new Set(batch.map(([k]) => k));
    for (const tile of document.querySelectorAll(TILE_SEL)) {
      const key = tile.dataset.nurKey;
      if (key && keys.has(key) && tile.__nurItem) apply(tile, tile.__nurItem, verdicts.get(key));
    }
    if (queue.size) scheduleFlush();
  }

  // ---------- watch & Shorts pages ----------

  let hold = null;            // {id, level (effective), v (verdict), title}: keeps the player paused
  let checkingId = null;
  let mutedByUs = false;

  function playerHost() {
    if (location.pathname.startsWith('/shorts/')) {
      return document.querySelector('ytd-reel-video-renderer[is-active] #player-container') ||
        document.querySelector('ytd-reel-video-renderer[is-active]') || document.querySelector('#shorts-player');
    }
    return document.querySelector('#movie_player') || document.querySelector('ytd-player');
  }

  function pauseAll() {
    document.querySelectorAll('video').forEach((v) => {
      try {
        if (!v.paused) v.pause();
        if (hold?.level === 'block' && !v.muted) { v.muted = true; mutedByUs = true; }
      } catch { /* ignore */ }
    });
  }

  document.addEventListener('play', (e) => {
    if (hold && e.target instanceof HTMLVideoElement) { e.target.pause(); }
  }, true);

  function holdPlayer(id, v, title) {
    const level = effective(v);
    hold = { id, level, v, title, reason: v.level === 'warn' ? 'Distressing news: ask a parent' : v.reason };
    pauseAll();
    const host = playerHost();
    if (level === 'block' && host) {
      if (getComputedStyle(host).position === 'static') host.style.position = 'relative';
      cover(host, hold.reason, { big: true, buttons: false });
    }
    showHoldModal(id, v);
  }

  function showHoldModal(id, v) {
    const level = effective(v);
    showModal({
      kind: level === 'block' && v.level !== 'warn' ? 'block' : 'warn',
      title: hold?.title, reason: v.reason,
      onWatch: level === 'warn' ? () => {
        watchAnyway.add(id);
        releasePlayer();
        const vid = document.querySelector('#movie_player video, ytd-reel-video-renderer[is-active] video, video');
        if (vid) { if (mutedByUs) vid.muted = false; vid.play().catch(() => {}); }
        mutedByUs = false;
      } : undefined,
      onBack: () => { releasePlayer({ keepCover: true }); goBack(); },
    });
  }

  function releasePlayer({ keepCover = false } = {}) {
    hold = null;
    closeModal();
    if (!keepCover) document.querySelectorAll('.nur-overlay.nur-big').forEach((o) => { o.parentElement?.classList.remove('nur-hidden'); o.remove(); });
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
      'ytd-reel-video-renderer[is-active] .ytReelChannelBarViewModelChannelName, ' +
      'ytd-reel-video-renderer[is-active] .ytReelChannelBarViewModelChannelNameText'));
  }

  function watchDescription() {
    return text(document.querySelector('ytd-watch-metadata #description-inline-expander yt-attributed-string, ytd-watch-metadata #description')).slice(0, 300);
  }

  let lastWatchTitle = '';
  async function checkWatch() {
    const id = currentVideoId();
    if (!id) { if (hold) releasePlayer(); return; }
    if (hold && hold.id !== id) releasePlayer();
    if (checkingId === id || !config.enabled) return;
    checkingId = id;
    // Wait for YouTube's SPA to show the new video's title.
    let title = '';
    for (let i = 0; i < 30 && currentVideoId() === id; i++) {
      title = watchTitle(id);
      if (title && (title !== lastWatchTitle || i > 8)) break;
      await new Promise((r) => setTimeout(r, 300));
    }
    if (currentVideoId() !== id || !title) { checkingId = null; return; }
    lastWatchTitle = title;
    const item = { id, title, channel: watchChannel(), description: watchDescription() };
    const res = await send({ type: 'classify', items: [item] });
    if (res?.config) config = { ...config, ...res.config };
    const v = verdictOf(res?.results?.[0]);
    const level = effective(v);
    const skip = level === 'warn' && watchAnyway.has(id);
    if (currentVideoId() === id && level !== 'allow' && !skip && !(hold && hold.id === id)) {
      holdPlayer(id, v, title);
      report(v.level === 'warn' ? 'warned_video' : 'blocked_video', `w:${id}`,
        { url: location.href, title, reason: v.reason || 'Hidden by Nur', location: where() });
    }
    checkingId = null;
  }

  // Keep the player paused (and covered, for blocks) even if YouTube re-renders it.
  setInterval(() => {
    if (!alive) return;
    if (hold && currentVideoId() === hold.id) {
      pauseAll();
      const host = playerHost();
      if (hold.level === 'block' && host && !host.querySelector(':scope > .nur-overlay')) {
        cover(host, hold.reason, { big: true, buttons: false });
      }
      if (!modal) showHoldModal(hold.id, hold.v);
    } else if (hold) {
      releasePlayer();
    }
  }, 700);

  // ---------- wiring ----------

  let lastUrl = location.href;
  const onNavigate = () => {
    if (location.href === lastUrl) return;
    lastUrl = location.href;
    if (modal && !hold) closeModal();
    checkWatch();
    setTimeout(() => scan(), 400);
  };

  const observer = new MutationObserver((mutations) => {
    if (!config.enabled || !alive) return;
    for (const m of mutations) {
      if (m.addedNodes.length || m.type === 'attributes') { scheduleScan(); break; }
    }
    if (location.href !== lastUrl) onNavigate();
  });

  let scanTimer = null;
  function scheduleScan() {
    if (scanTimer) return;
    scanTimer = setTimeout(() => { scanTimer = null; scan(); }, 250);
  }

  function unhideAll() {
    document.querySelectorAll('.nur-overlay').forEach((o) => { o.parentElement?.classList.remove('nur-hidden'); o.remove(); });
    document.querySelectorAll('.nur-warn').forEach((o) => { o.parentElement?.classList.remove('nur-warned'); o.remove(); });
    document.querySelectorAll('[data-nur-key]').forEach((t) => { delete t.dataset.nurKey; delete t.dataset.nurLevel; });
    hold = null;
    closeModal();
  }

  async function init() {
    const c = await send({ type: 'config' });
    if (c) config = { ...config, ...c };
    observer.observe(document.documentElement, { childList: true, subtree: true, attributes: true, attributeFilter: ['title', 'href', 'is-active'] });
    window.addEventListener('yt-navigate-finish', onNavigate);
    window.addEventListener('yt-page-data-updated', () => { scheduleScan(); checkWatch(); });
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
    checkingId = null;
    lastWatchTitle = '';
    if (config.enabled) { scan(); checkWatch(); }
  });

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', init, { once: true });
  else init();
})();
