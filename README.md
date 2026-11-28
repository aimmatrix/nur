# Nur نور

Nur is a macOS menu-bar companion for Muslims, built for the **Deen Developers** hackathon. It lives in a
Dynamic-Island-style panel around the MacBook notch, drawn as an animated cat named Nur. It:

- **answers Islamic questions with real sources**: it searches the Quran (Sahih International) and the major hadith
  collections, cites only what it found, shows where the madhabs differ, and sends serious personal rulings to a
  qualified scholar or local imam;
- **checks whether a restaurant is halal**, with the evidence and a confidence verdict (not a fatwa);
- **locks the Mac at salah time**, with respectful exceptions (excused, unwell, travelling, in a meeting, already prayed);
- **filters haram content for kids** in Safari, Chrome, Brave and Arc with nothing to install: Nur reads the frontmost
  browser window through macOS Accessibility and covers warned / hidden YouTube videos and blocked sites itself
  (the Chrome extension is still there as an optional extra).

### Autopilot: Nur acts on its own

Nur doesn't wait to be asked. Two background agents drop a nudge down from the notch:

- **Daily routines** (`Sources/NurApp/Autopilot/Autopilot.swift`, offline): "Asr in 15 min, make wudu"; morning
  adhkar and an ayah of the day after Fajr; Surah Al-Kahf, Jumu'ah and the last-hour dua on Fridays; Monday/Thursday
  sunnah fasts (Tirmidhi 747); the white days; suhoor and iftar (with the dua) in Ramadan; evening adhkar after Asr.
- **Context watcher** (`Sources/NurApp/Autopilot/Watcher/ContextWatcher.swift`): reads the frontmost app and browser
  tab through Accessibility and steps in. Opening a restaurant on Deliveroo, Uber Eats, Just Eat, OpenTable or Google
  Maps runs a halal check by itself and shows the verdict. A grocery product with pork, gelatine or alcohol gets flagged.
  If a prayer starts while you're on Zoom, Teams or Meet, it tells you when that prayer ends. And it reminds you to sleep
  for Fajr if you're still scrolling YouTube or TikTok after 23:00.

Demo: crescent menu → Demo → "Autopilot: daily routines demo" / "Autopilot: context watcher demo", or launch with
`--env NUR_DEMO_AUTOPILOT=1` / `--env NUR_DEMO_WATCHER=1`.

Without an API key, Nur runs an **offline demo mode**: canned answers for the demo questions that still call the real
tools, so every source card is genuine.

## Requirements

- macOS 14 Sonoma or later (a MacBook with a notch is best; other screens get a black pill at the top centre)
- Xcode 16+ command-line tools / Swift 6 toolchain (`swift --version`)
- Optional: an Anthropic API key for full answers (`ANTHROPIC_API_KEY`, or paste it in Settings → General; it is
  stored in your Keychain and never logged)

## Build and run

```bash
cd "ai agent/Nur"
./scripts/make-signing-identity.sh   # once: creates the "Nur Local Signing" certificate (see below)
./scripts/run.sh                 # builds build/Nur.app (release, signed) and opens it
# or step by step:
./scripts/build-app.sh           # prints the path of build/Nur.app
open build/Nur.app
```

### Accessibility permission and the stable signing identity

The screen shield (and the Right ⌥ voice shortcut) need **System Settings → Privacy & Security → Accessibility → Nur**.
macOS remembers that grant by the app's code signature. An ad-hoc signature changes on every rebuild, so macOS would
forget the grant each time. `scripts/make-signing-identity.sh` creates a self-signed code-signing certificate,
**"Nur Local Signing"**, in your login keychain (openssl + `security import`, no password prompts), and
`scripts/build-app.sh` signs with it whenever it exists (otherwise it falls back to ad-hoc). The app's designated
requirement then stays `identifier "dev.deendevelopers.nur" and certificate root = H"…"`, so you enable Nur in
Accessibility **once** and it survives every rebuild.

- `security find-identity -v` lists the certificate as not trusted (it is self-signed); `codesign` uses it anyway.
- If you granted Accessibility to an older ad-hoc build, that entry is pinned to the old build's hash: run
  `tccutil reset Accessibility dev.deendevelopers.nur`, relaunch Nur and switch it on again.
- `./scripts/make-signing-identity.sh --force` recreates the certificate (you then grant Accessibility again).
- `NUR_SIGN_IDENTITY=- ./scripts/build-app.sh` forces an ad-hoc build.

With a key in your shell, `ANTHROPIC_API_KEY=sk-ant-… ./scripts/run.sh` passes it to the app.
Development build only: `swift build --scratch-path .build-app --product NurApp`.
(Voice needs the `.app` bundle because macOS requires the microphone/speech usage strings in Info.plist.)

Demo helpers (environment variables, for screenshots and rehearsals):

```bash
open build/Nur.app --env NUR_DEMO_STATE=peek                    # open and hold the peek state
open build/Nur.app --env NUR_DEMO_STATE=expanded \
                   --env "NUR_DEMO_ASK=Can I pray with nail polish on?"   # open the chat and ask
```

## How it fits together

| Module | What it does |
|---|---|
| `NurApp` (this shell) | menu-bar app, notch island (rest / peek / expanded), chat, voice, Claude agent, settings |
| `NurCat` | the animated cat (`NurCatView`) |
| `NurSalah` | prayer times, Qibla, Hijri date, the salah lock overlay and its exceptions |
| `NurShield` | content shield: the built-in screen shield (`ScreenShield/`, Accessibility + Nur's own overlay windows), the local bridge on `127.0.0.1:47800` for the optional Chrome extension, and the halal checker |
| `NurCore` | shared contracts (`NurBus`, moods, cards, tool protocol) |

The agent is a tool-use loop on the Claude Messages API with streaming (default model `claude-opus-5-5`, configurable
in Settings). Tools: `search_quran` (api.alquran.cloud, `en.sahih`), `search_hadith` (fawazahmed0 hadith-api on
cdn.jsdelivr.net, sunnah.com numbering; whole collections are cached in `~/Library/Caches/dev.deendevelopers.nur`),
plus every tool from `SalahController.shared.tools` and `ShieldController.shared.tools`. A source card appears under
an answer only for a source the tools returned **and** the answer cites.

## TESTING checklist

Run `./scripts/run.sh`, then work down the list. "Demo" means the crescent menu-bar icon → Demo.

### Launch and menu bar
- [ ] No Dock icon; a crescent appears in the menu bar.
- [ ] Menu shows Open chat (⌥Space), Settings…, Demo ▸, Quit Nur.
- [ ] Quit Nur quits cleanly.

### The island
- [ ] **Rest**: a black shape hugs the notch (about 60 px wider on each side); the cat sits on the left, the gold
      ticker (e.g. "Asr 49m") on the right. On a screen without a notch, a black pill sits at the top centre.
- [ ] Clicks next to the island (menu-bar items, window title bars) still reach other apps (click-through).
- [ ] **Hover** the notch: the island springs open to **peek** (about 580×172); the cat wakes (mood `waking`).
- [ ] Move away: it springs back to rest after a moment and the cat dozes off again (mood `idle`).
- [ ] The cat's eyes follow the cursor (rest and peek).
- [ ] Peek shows the next prayer, a live countdown, its time, the Hijri date and the current time.
- [ ] **Dhikr**: click the big cat. Each click counts one (the cat purrs); hovering or stroking only makes it purr and does not count;
- [ ] **Change the dhikr**: click the counter pill under the cat → pick a dhikr (after-prayer 33×3, SubhanAllahi wa bihamdihi, Astaghfirullah, La hawla, Salawat, La ilaha illallah, Hasbunallah) or Reset count. The choice is remembered.
- [ ] **Nearest masjid**: ask "Where is the nearest masjid?" → Nur searches Apple Maps around your location (Settings → Salah location, else London) and shows a map card with the closest masjids, distance, walking time and **Directions** (Apple Maps walking) / Google Maps buttons, plus the next prayer time. Works offline-demo too (no API key needed). Or skip the chat: hover the notch and tap **Masjids** to see the three closest right in the island (tap one for walking directions, **Map** opens the full card).
- [ ] **Break reminder**: after 50 min of continuous work (Settings → General → Break reminders; 5 idle minutes reset it) the island drops down: "You've been working for N min… try this dhikr" with the Arabic, meaning and source. Start dhikr / Another / In 10 min / ✕. Demo menu → Show break reminder (or launch with `NUR_DEMO_BREAK=1`).
      33/33 SubhanAllah → Alhamdulillah → Allahu Akbar, with a trackpad haptic at each 33. Double-click the pill to reset.
- [ ] **Qibla** button: arrow and bearing in degrees from true north; tap **Prayer** to go back.
- [ ] **Ask Nur**, a click on the rest island, a click on the prayer text, or **⌥Space** anywhere → **expanded** chat
      (about 680×620); the text field takes typing straight away.
- [ ] Esc, the chevron button, ⌥Space again, or a click outside the island closes the chat and returns focus to your app.
- [ ] **Double-tap Right ⌥ Option** anywhere → chat opens and Nur starts listening (cat goes `.listening`); double-tap again → it stops and sends what you said. First launch asks for Accessibility permission (System Settings → Privacy & Security → Accessibility → Nur), which is needed for the shortcut to work in other apps.
- [ ] Switch Spaces and open a full-screen app: the island stays at the notch.
- [ ] Drag a link (e.g. from Safari's address bar) or selected text onto the notch → the chat opens and asks about it.
      A Google Maps link becomes a halal check.

### Halal radar and screen check
- [ ] Open a restaurant in the browser (e.g. Google Maps → Dishoom Shoreditch, an OpenTable / Deliveroo / Uber Eats /
      Just Eat / Tripadvisor / Yelp page, or a restaurant's own site): within a few seconds the island drops open with
      "Hey, <name> might not be halal" (or "is halal certified" / "says it's halal"), the cat's matching mood and the
      summary. Needs Accessibility (same as the screen shield). One pop-up per restaurant per session.
- [ ] It tucks away after ~10–16 s unless the cursor is on it. **Details** opens the chat with the full verdict card;
      **Not on <site>** stops checking that site (undo in Settings → Shield → Halal radar); ✕ dismisses.
- [ ] A non-restaurant site (YouTube, GitHub, a recipe) never pops up. A guessed "own website" only pops up when the
      map listing points at that same site.
- [ ] Demo ▸ Show halal pop-up fakes one for "Dishoom, Shoreditch" seen on OpenTable.
- [ ] Hover the notch → **Halal check** → the middle shows **My screen** / **Select area** / **Type a restaurant name**.
      My screen screenshots the display under the cursor; Select area lets you drag a box (Space = a window, Esc cancels).
      The chat opens with your screenshot, "Reading your screen…", then the verdict card. Pork / alcohol / "halal" /
      certifier names visible on screen count as evidence ("On your screen"). With an API key Claude reads the
      screenshot (restaurant name, halal logos); without one Nur uses the restaurant page you had open, then the
      biggest text on screen.
- [ ] First time: macOS asks for Screen Recording. Nur explains in the chat and opens the settings page; turn Nur on,
      quit and reopen Nur.

### Chat (offline demo: no key set)
- [ ] The header shows an "Offline demo" badge and the welcome screen lists the demo questions.
- [ ] "Can I pray with nail polish on?" → answer citing **Quran 5:6** and **Sahih Muslim 243**, with two source cards
      (reference, text, quran.com / sunnah.com links that open).
- [ ] "Can I combine prayers when travelling?" → **Quran 4:101**, **Sahih al-Bukhari 1107**, **Sahih Muslim 705**; mentions
      the Hanafi difference.
- [ ] "Is a cat's leftover water clean for wudu?" → **Sunan Abu Dawud 75** with its grading.
- [ ] "Can I pray sitting down if I'm ill?" → **Quran 2:286**, **Sahih al-Bukhari 1117**.
- [ ] "Is Dishoom Shoreditch halal?" (or any restaurant) → NurShield's verdict card with evidence and questions to ask.
- [ ] "When is the next prayer?" → prayer-times card with the next prayer highlighted.
- [ ] Any other question → the tools still search; it lists what it found or says plainly that it found no source.
- [ ] The cat looks **thinking** while waiting and **talking** while the reply is spoken.
- [ ] The speaker button toggles spoken replies (and stops speech while speaking). The trash button clears the chat.

### Chat (with an API key)
- [ ] Settings → General → paste the key → Save key: the status reads "Saved in your Keychain"; the badge disappears.
- [ ] Ask the demo questions: answers stream in, the status line shows "Searching the Quran…" / "Searching the hadith
      collections…", and source cards appear only for sources the answer cites.
- [ ] Ask something with no source (e.g. "Is there a hadith about laptops?"): it says it found no source and invents nothing.
- [ ] Ask about divorce or inheritance: general information plus a recommendation to ask a scholar or local imam.
- [ ] Ask about madhab differences (e.g. "Do I need to redo wudu after touching my wife?"): it shows the different views.
- [ ] "Is <restaurant> halal?" uses the halal tool; "When is Maghrib?" uses the salah tools.
- [ ] With a wrong key: a clear "key was rejected" message, no crash. The key never appears in logs.
- [ ] Change the model (e.g. `claude-sonnet-5-5`) and effort in Settings; the next answer uses them.

### Voice
- [ ] Hold the mic button: macOS asks for Microphone and Speech Recognition the first time; the cat shows **listening**,
      the transcript appears live; release to send.
- [ ] Spoken replies use a natural voice; kids mode speaks a little slower and higher.

### Kids mode and appearance
- [ ] Demo ▸ Kids mode (or Settings → General): kitten Nur, a "Kids" badge, simpler and gentler answers.
- [ ] Set a parent PIN in Settings → Salah. Turning kids mode off (Settings or Demo menu) now asks for it; a wrong PIN refuses.
- [ ] Settings → General: fur colour (picker and swatches), outfit, night look change the cat live.
- [ ] Demo ▸ Night toggles the dim night look; Demo ▸ Cycle outfit goes none → kufi → lantern.
- [ ] Demo ▸ Set mood ▸ each mood shows the matching cat animation.

### Salah and shield (from the Demo menu)
- [ ] Demo ▸ Simulate prayer in 30 s: the ticker counts down, the cat gets ready, then the full-screen lock appears
      above everything (including the island) with the exceptions; choosing one unlocks.
- [ ] Demo ▸ Simulate shield block: the cat covers its eyes / hisses in the island.
- [ ] **Demo controls** (Demo ▸ Show demo controls, ⌃⌥D, or launch with `--env NUR_DEMO_CONTROLS=1`): a floating panel,
      bottom-right, that never steals focus. Prayer lock now (⌃⌥P: 3 s warning, then the lock), Prayer lock in 30 s,
      Break reminder (⌃⌥B), Shield block (⌃⌥S). The shortcuts work from any app, panel open or not.
- [ ] Settings → Salah and Settings → Shield tabs load (owned by those modules).

### Screen shield (no extension)
Needs Accessibility (see above). Works in Safari, Google Chrome, Brave, Arc and Edge (and Chrome for Testing).
- [ ] YouTube search "BBC News war": news tiles get a blurred cover with **"Sensitive news · tap to view"**; tapping one
      opens the Nur modal (cat, "This news video may show violence or distressing scenes", the title, Go back /
      Watch anyway). Watch anyway uncovers that title for the rest of the session.
- [ ] "casino slots big win": tiles covered with **"Hidden by Nur"**; clicking a cover does nothing.
- [ ] "Surah Al-Kahf recitation": nothing covered.
- [ ] Scroll: covers follow their tiles, stay inside the page (never over the toolbar or YouTube's search bar) and
      scrolling over a cover still scrolls the page.
- [ ] Open a warned watch page: the video pauses and the modal covers the page. Go back = ⌘[ in the browser.
- [ ] Visit `bet365.com`: "Nur blocked this site" with Go back.
- [ ] Switch to another app, minimise the window or move it off-screen: every cover disappears at once.
- [ ] Kids mode: warnings behave as blocks; the modal only has Go back plus "Ask a parent…".
- [ ] Settings → Shield → "What Nur blocked" lists them with "· screen".

### Settings
- [ ] Settings opens as a normal window with tabs General / Salah / Shield / About.
- [ ] Launch at login toggles (works from `build/Nur.app`; shows an error message otherwise).

## Known limits

- The `.app` is self-signed ("Nur Local Signing") or ad-hoc signed, so the first launch may need right-click → Open.
- Screen shield: it reads YouTube through Accessibility, so it sees titles and channel names (not thumbnails or
  audio). YouTube does not expose thumbnails to Accessibility: in Safari a tile's cover is worked out from its title's
  position (grid / list / sidebar / Shorts layouts); in Chromium browsers Nur uses YouTube's real tile containers.
  New tiles are picked up within about a second of scrolling; covers follow their tiles at 12 Hz. Covers only show
  while the browser is the frontmost app, so a video playing in a background browser window is not paused until
  that window is in front again. Channel cards and ads are not covered. Chrome only builds its web accessibility tree
  once an assistive app asks for it; Nur asks (`AXManualAccessibility`) and the first second on a new browser may
  be uncovered.
- Gaze, hover and click-through use a 30 Hz cursor poll (no Accessibility permission needed).
- Answers are guidance with sources, not fatwas.
