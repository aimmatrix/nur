# Nur Shield (Chrome extension)

Nur Shield works with the Nur Mac app. On YouTube it hides videos a parent doesn't want their child to see
(home, search, sidebar, Shorts), and it pauses and covers a blocked video on its watch page. It also blocks
adult, gambling and dating sites and sends them to a friendly "Nur covered this one" page. When the Nur app
isn't running, the extension keeps working with its built-in keyword rules and last-known settings.

## Load it in Chrome (unpacked)

1. Open `chrome://extensions`.
2. Turn on **Developer mode** (top right).
3. Click **Load unpacked** and choose this `extension` folder (next to `Package.swift`).
   In the Nur app, Settings → Shield → "Install the Chrome extension" has a **Reveal in Finder** button.
4. Pin **Nur Shield**. Its popup says **Connected to Nur** while the app runs, or
   **Nur app offline: using built-in rules** when it doesn't.

After editing files here, click the reload icon on the extension's card in `chrome://extensions`, then reload YouTube.

## What it does

| Part | File | Notes |
|---|---|---|
| YouTube filter | `content.js`, `content.css` | Scans tiles with a `MutationObserver` (infinite scroll, recycled tiles), sends titles in batches of up to 30 to `/classify`, covers blocked ones with "Hidden by Nur" + a cat. On `/watch` and `/shorts/` it pauses, mutes and covers a blocked video. In kids mode there is no "Show anyway" button. |
| Service worker | `background.js` | Proxies `/classify` and `/event` to the app, syncs `/config` every 30 s, and rebuilds the `declarativeNetRequest` dynamic rules. Falls back to `rules.js` when the app is offline. |
| Offline rules + block list | `rules.js` | Same keyword lists as `Sources/NurShield/ShieldRules.swift` (keep them in sync). Built-in domain lists per category: adult (`sexual`), `gambling`, `dating`. |
| Blocked page | `blocked.html`, `blocked.js` | Shows the site and the reason; in kids mode it says "Ask a parent if you think this is a mistake." Reports a `blocked_site` event. |
| Popup | `popup.html`, `popup.js` | Connection status, the categories being hidden, recent blocks, "Sync now". |
| Icons | `icons/`, `tools/make_icons.py` | Generated locally with Pillow: `python3 extension/tools/make_icons.py`. |

Site rules: the parent's own block list always applies. The built-in lists apply when their category is on.
The allowlist wins over everything. In **kids mode** the extension also turns on YouTube Restricted Mode
(the official `YouTube-Restrict: Moderate` header) and Google SafeSearch (`safe=active`).

## The local bridge

The Nur app listens on **`http://127.0.0.1:47800`** (loopback only, never the network). JSON in and out.
Requests from ordinary web pages are refused (`403`): only requests with no `Origin` header (curl, the app) or
an extension origin (`chrome-extension://…`) are accepted.

| Route | Body | Response |
|---|---|---|
| `GET /health` | | `{"ok":true,"app":"Nur","version":1,"shieldEnabled":true}` |
| `GET /config` | | `{"enabled":true,"kidsMode":false,"categories":["sexual","violence","gambling","drugs","profanity","horror","dating"],"blockedDomains":["example.com"],"allowlist":["school.org"],"allowedChannels":[],"app":"Nur","version":1}` |
| `POST /classify` | `{"items":[{"id":"dQw4w9WgXcQ","title":"…","channel":"…","description":"…"}]}` (≤200 items) | `{"results":[{"id":"dQw4w9WgXcQ","block":true,"reason":"Gambling (\"casino\")","category":"gambling"}]}` |
| `POST /event` | `{"type":"blocked_video"\|"blocked_site","url":"…","title":"…","reason":"…","location":"feed"\|"watch"\|"shorts"\|"site"}` | `{"ok":true}`. Nur covers its eyes, then hisses, and the block goes in the log. |

Categories: `sexual`, `violence`, `gambling`, `drugs` (drugs and alcohol), `profanity`, `horror`, `dating`, `music`
(off by default; nasheeds and Qur'an recitation are never treated as music).

Classification in the app: the keyword rules run first. If an LLM is registered in Nur, titles the rules let
through go to it in one batch (8 s timeout). Results are cached by title.

Try it without Chrome:

```sh
curl -s http://127.0.0.1:47800/health
curl -s -X POST http://127.0.0.1:47800/classify -H 'Content-Type: application/json' \
  -d '{"items":[{"id":"1","title":"INSANE casino slots session"},{"id":"2","title":"Surah Al-Kahf recitation"}]}'
curl -s -X POST http://127.0.0.1:47800/event -H 'Content-Type: application/json' \
  -d '{"type":"blocked_video","url":"https://youtube.com/watch?v=x","title":"demo","reason":"Gambling"}'
```

## Limits

- Titles and channel names only: no thumbnail images or transcripts are checked yet, and there is no
  mid-video frame check.
- YouTube changes its markup often. Tile selectors live at the top of `content.js` (`TILE_SEL`, `TITLE_SEL`).
- A child with access to `chrome://extensions` can turn the extension off. For real enforcement, use a
  managed Chrome profile or Screen Time alongside it.
