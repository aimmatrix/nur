// The page Nur shows instead of a blocked site. The original URL arrives in the hash.
(async () => {
  const raw = decodeURIComponent(location.hash.slice(1) || '');
  let host = '';
  try { host = new URL(raw).hostname.replace(/^www\./, ''); } catch { /* not a URL */ }
  document.getElementById('host').textContent = host || '';
  document.getElementById('back').addEventListener('click', () => {
    if (history.length > 1) history.back(); else location.href = 'https://www.google.com/';
  });
  document.getElementById('home').addEventListener('click', () => { location.href = 'https://www.google.com/'; });
  // Report once per page load (not on refresh of the same blocked URL within a minute).
  const key = `nur-reported:${raw}`;
  const recently = Number(sessionStorage.getItem(key) || 0) > Date.now() - 60000;
  try {
    const res = await chrome.runtime.sendMessage(recently ? { type: 'config' } : { type: 'siteBlocked', url: raw });
    if (!recently) sessionStorage.setItem(key, String(Date.now()));
    const kids = !!res?.kidsMode;
    if (res?.reason) document.getElementById('reason').textContent = res.reason;
    if (kids) {
      document.getElementById('ask').hidden = false;
      document.getElementById('msg').textContent = 'This website is not for you right now.';
    } else {
      document.getElementById('msg').textContent = 'This website is on your block list.';
    }
  } catch { /* extension reloading */ }
})();
