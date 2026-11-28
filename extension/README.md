# Nur Shield (Chrome extension)

> **Optional.** The Nur app now filters Safari, Chrome, Brave and Arc by itself through macOS Accessibility, with
> nothing to install (see "Screen shield" in the main README). This extension is an extra for Chrome: it can also
> turn on YouTube Restricted Mode and SafeSearch, and it filters inside the page before anything is drawn.

Nur Shield works with the Nur Mac app. On YouTube it decides one of three things for every video (home, search,
sidebar, Shorts, watch pages):

| Level | What you see |
|---|---|
| **allow** | Nothing changes. |
| **warn** | Real news about war, attacks, crime or disasters. The tile gets a soft blur and a small label, **"Sensitive news · tap to view"**. Tapping it (or opening such a video's watch page) shows a Nur modal: *"This news video may show violence or distressing scenes."* with **Watch anyway** and **Go back**. The video stays paused until you choose. |
| **block** | Explicit content (sexual / nudity, gore, gambling, drugs, swearing, horror, dating; music if switched on). The tile is covered with **"Hidden by Nur"**. A blocked watch page is paused and covered, with a modal that only offers **Go back**. |

News is not violence: videos from news outlets (BBC News, Sky News, Al Jazeera English, CNN, Reuters, AP, The Guardian,
Channel 4 News, ITV News, NBC/ABC/CBS News, DW News, France 24, TRT World, Middle East Eye, PBS NewsHour, LBC, GB News,
Times Radio, Bloomberg, CNA, WION, NDTV and more) or with news-style titles ("breaking", "live:", "report", "update",
"explained", "analysis", "latest", "press conference", "killed in", "strike on", "ceasefire"…) are **warned**, not hidden,
when they mention war or violence. Two exceptions are still **blocked** even from news: sexual / nudity terms, and
gore-seeking titles ("gore", "graphic footage", "uncensored footage", "real death"…).

**Kids mode** (set in the Nur app): a warning behaves like a block. There is no "Watch anyway", and the modal says
"Ask a parent". It also blocks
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
| YouTube filter | `content.js`, `content.css` | Scans tiles with a `MutationObserver` plus `yt-navigate-finish` / `yt-page-data-updated` (SPA navigation, infinite scroll, recycled tiles). Each batch of up to 30 titles gets an instant pass with the built-in rules, then Nur's answer (`/classify`, rules + LLM) is final. Warned tiles: soft blur + label + modal. Blocked tiles: "Hidden by Nur" + a cat. Watch and Shorts pages: paused behind the modal (blocked ones are also muted and covered). In kids mode there is no "Show anyway" / "Watch anyway". |
| Service worker | `background.js` | Proxies `/classify` and `/event` to the app, syncs `/config` every 30 s, and rebuilds the `declarativeNetRequest` dynamic rules. Falls back to `rules.js` when the app is offline. |
| Offline rules + block list | `rules.js` | Same keyword lists and allow / warn / block logic as `Sources/NurShield/ShieldRules.swift`. The lists are generated: after editing the Swift lists run `python3 extension/tools/sync_rules.py`. Built-in domain lists per category: adult (`sexual`), `gambling`, `dating`. |
| Rule tests | `tools/test_rules.mjs`, `tools/rule_cases.json` | `node extension/tools/test_rules.mjs` runs the shared cases (the Swift tests run the same file) and checks that `rules.js` has exactly the Swift lists. |
| Blocked page | `blocked.html`, `blocked.js` | Shows the site and the reason; in kids mode it says "Ask a parent if you think this is a mistake." Reports a `blocked_site` event. |
| Popup | `popup.html`, `popup.js` | Whether the extension is connected to the Nur app, hidden / warned counts for today, the categories being hidden, recent blocks and warnings (All / Hidden / Warned), "Sync now". |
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
| `POST /classify` | `{"items":[{"id":"dQw4w9WgXcQ","title":"…","channel":"…","description":"…"}]}` (≤200 items) | `{"results":[{"id":"dQw4w9WgXcQ","level":"block","block":true,"reason":"Gambling (\"casino\")","category":"gambling"}]}` |
| `POST /event` | `{"type":"blocked_video"\|"blocked_site"\|"warned_video","url":"…","title":"…","reason":"…","location":"feed"\|"watch"\|"shorts"\|"site"}` | `{"ok":true}`. A block: Nur covers its eyes, then hisses. A warning: Nur gives an unsure look. Both go in the log. |

`level` is `"allow"`, `"warn"` or `"block"`. `block` stays for older extensions: it is `true` only for `"block"`, and
also for `"warn"` while kids mode is on. A warning has `"category":"news"` and
`"reason":"Distressing news: may show violence or injuries"`. Older apps that send only `block` still work: the
extension reads a missing `level` as `block ? "block" : "allow"`.

Categories: `sexual`, `violence`, `gambling`, `drugs` (drugs and alcohol), `profanity`, `horror`, `dating`, `music`
(off by default; nasheeds and Qur'an recitation are never treated as music).

Classification in the app: the keyword rules run first (whole-word matching). If an LLM is registered in Nur, titles
the rules allow go to it in one batch (8 s timeout); it answers with the same three levels and is told that news is a
warning, not violence. Nur double-checks it: a "violence" block on a news video without gore words becomes a warning.
Results are cached by title.

Try it without Chrome:

```sh
curl -s http://127.0.0.1:47800/health
curl -s -X POST http://127.0.0.1:47800/classify -H 'Content-Type: application/json' \
  -d '{"items":[{"id":"1","title":"INSANE casino slots session"},{"id":"2","title":"Surah Al-Kahf recitation"},
       {"id":"3","title":"Missile strike on Kyiv apartment block","channel":"Sky News"}]}'
# -> 1 block (gambling), 2 allow, 3 warn (news)
curl -s -X POST http://127.0.0.1:47800/event -H 'Content-Type: application/json' \
  -d '{"type":"blocked_video","url":"https://youtube.com/watch?v=x","title":"demo","reason":"Gambling"}'
```

## Limits

- Titles and channel names only: no thumbnail images or transcripts are checked yet, and there is no
  mid-video frame check.
- YouTube changes its markup often. Tile selectors live at the top of `content.js` (`TILE_SEL`, `TITLE_SEL`,
  `CHANNEL_SELS`); they were checked against the live site on 2026-11-28 (`ytd-video-renderer`, `yt-lockup-view-model`
  with `.ytLockupMetadataViewModelTitle`, `ytm-shorts-lockup-view-model(-v2)`, …).
- News detection is a channel list plus title cues, so a news-style title can occasionally soften a violent video
  to a warning (it is still blurred), and a news video from an unknown channel with a plain title may be blocked.
- A child with access to `chrome://extensions` can turn the extension off. For real enforcement, use a
  managed Chrome profile or Screen Time alongside it.
