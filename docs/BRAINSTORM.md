# Deen Developers Hackathon: Notch Companion (working title)

An AI companion that **lives in the MacBook notch** as an animated character (like a Dynamic Island).
It answers Islamic questions, checks whether restaurants are halal, gently locks the Mac at salah time,
and keeps haram content away from kids.

**The character is a cat 🐈** — a good fit, since cats are loved in Islamic tradition. The companion
Abu Hurairah ("father of the kitten") got his nickname from the kitten he carried, and there is an authentic
hadith that a cat's leftover water is clean (Abu Dawud 75).

**Name: Nur ✅** (نور, "light"). Design canvas: https://claude.ai/artifact/GcBuu15GenWFsgA5B92HDk

Other names we considered: **Muezza** (the name popularly given to the Prophet's ﷺ cat; the story is well known, but it has no
strong chain, so present it as tradition, not hadith), **Hurayrah** (little kitten), **Noor**, **Rafiq**,
**Qitt** (Arabic for cat), **Simsim**.

---

## 1. The notch experience (the "wow" layer)

The notch is the character's home. It has three sizes:

| State | Size | What you see |
|---|---|---|
| **Resting** | Same width as the notch | Character peeks out the side, blinks, breathes. A small "Asr in 42m" ticker on the other side |
| **Peek** | Hover → widens ~2x | Next prayer countdown, Hijri date, Qibla arrow, quick buttons (Ask, Halal check, Kids mode) |
| **Expanded** | Click / hotkey / "Hey Rafiq" | Full chat panel drops down from the notch: text + voice, answer cards, restaurant results |

**The cat's behaviour (its exact look is still to be decided):**
- **Idle:** curled up beside the notch with its tail swishing. Its eyes follow your cursor, it slow-blinks
  (the cat "I trust you" blink), and after 10 min idle it falls asleep with Zzz bubbles
- **Your cursor gets close:** ears twitch, and it paws at the cursor like a toy
- **Petting:** move the cursor back and forth over it → it purrs (soft sound + vibrating outline) and gives a
  happy squint. Petting it is also the **dhikr counter**: each pet = one tasbih
- **Listening:** sits up with ears forward, its whiskers move with the voice waveform
- **Thinking:** its tail flicks, it looks up, and it bats a small ball of yarn or a misbaha bead
- **Answering:** its mouth moves with the TTS, and it "drops" the answer card down from the notch like a cat
  knocking something off a table 😹
- **Prayer approaching (10 min):** a big stretch and yawn, then it walks across the notch to "get your attention"
- **Adhan time:** sits up straight facing the Qibla, the glow pulses, and it unrolls a tiny prayer mat into the lock
  screen
- **After you pray:** headbutts the screen, a heart pops up, streak +1
- **Excused / exception chosen:** a gentle nod and it curls back up. No sad face and no guilt
- **Blocked content caught:** covers its eyes with its paws, then hisses and swats the video away (the video blurs)
- **Halal verdict:** ✅ happy loaf with a chef's hat · 🟡 head tilt with a "?" · 🔴 ears flat, it pushes the plate away
- **Ramadan:** wears a little fanoos lantern; at iftar it eats a date (or a fish 🐟)
- **Jummah:** wears a small kufi on Friday
- **Night (after Isha):** dims, and its eyes glow softly in the dark
- **Kids mode:** a kitten version (bigger eyes, more playful)

**Interactions:**
- Drag a file / link / screenshot of a menu onto the notch → the agent analyses it
- Global hotkey (⌥ Space) to open chat
- Voice wake word, push-to-talk on the notch
- Swipe on the trackpad over the notch to dismiss
- Notifications (meetings, messages) pass through the island the way iPhone notifications do

---

## 2. Feature: Ask an Islamic question

- Chat with voice or text, answers show as **cards with sources** (Quran ayah + translation, hadith with
  collection/number/grading)
- **Grounded only:** the agent searches real Quran/hadith data first (quran.com API, sunnah.com API) and quotes it.
  It never makes up a hadith. If it can't find a source, it says so
- **Shows madhab differences** where they exist ("Hanafi view… / Shafi'i view…") and lets you set your madhab
- **Knows its limits:** for serious personal rulings (divorce, inheritance, medical) it tells you to ask a scholar
  and can show local imams or the masjid contact
- Extras: "Explain this ayah to a 7-year-old", daily ayah in the notch, dua for the moment
  (before travel, exams, when stressed), tap an ayah to hear the recitation

## 3. Feature: Is this restaurant halal?

Input: name, Google Maps link, screenshot of a menu, or "what's halal near me?"

The agent gathers evidence and gives a **confidence verdict, not a fatwa**:
1. **Certification check:** HMC, HFA and other certifier lists (UK); zabihah.com listings
2. **Menu scan:** pork, alcohol in dishes, gelatin, "halal options only" vs fully halal
3. **Reviews:** searches Google reviews for "halal", "certificate", "pork", "not halal"
4. **Photos:** looks for a certificate in the window or on the wall
5. **Verdict card:** ✅ Certified (HMC) · 🟡 Claims halal, not certified · 🔴 Serves pork/alcohol · ❓ Unknown
   with every source linked, plus **"Ask them" questions** (e.g. "Is your chicken hand-slaughtered? Which
   certifier?") and a one-tap call button
- Bonus: a community "I checked, they showed me the certificate" report with date; food product/E-number
  checker (drop in an ingredients photo)

## 4. Feature: Salah lock (with mercy built in)

- Prayer times from location + your calculation method (Adhan library, offline), Jummah aware
- **10 min before:** the character warns you in the notch, "Dhuhr in 10, save your work"
- **At adhan:** optional adhan audio, then a **full-screen overlay** ("Time for Dhuhr 🕌") with a countdown
  and Qibla direction. The Mac stays locked for a time you choose (5–20 min)
- **Exceptions ("I'm unable to pray"),** respectful and with no guilt-tripping:
  - 🌸 **Excused** (menstruation / postnatal): a private mode that pauses locks for days and is never shown
    in stats
  - 🤒 **Unwell**, ✈️ **Travelling** (shows qasr/jam' info and combines times), 🚗 **Driving / out**
  - 🎤 **In an exam / meeting / presenting**: snooze until a set time, with a reminder before the prayer window ends
  - ✅ **Already prayed** (at the masjid): unlocks straight away
- **Kids mode:** parents set it, and the exception needs a parent PIN
- Gentle tracking: prayer streaks, a missed-prayer (qada) log, and a weekly "you prayed 31/35 on time"
- **Smart:** never locks during a screen share or a full-screen presentation; it waits and nudges instead

## 5. Feature: Haram content shield (kids + self-control)

- **YouTube filter:** a browser extension sends video titles, thumbnails and transcripts to the agent, and anything
  inappropriate (nudity, gambling, violence, music if the parent chooses… categories the parent sets) is **blurred or removed from the feed**, with the character "covering its eyes" in the notch
- **Site blocking:** category blocklists (adult, gambling, dating) + AI check of new/unknown sites
- **Mid-video check:** samples frames/captions while a video plays, and pauses + blurs if it turns bad
- **Parent dashboard:** what was blocked and why, time limits, a "request unblock" button for the kid
- **Self mode for adults:** a "lower the gaze" filter, plus blocking certain apps during Ramadan or after Isha

---

## 6. Extra features (✅ approved, in scope)

- 🧭 **Qibla arrow** in the notch, with the cat's tail pointing to the Qibla
- 📿 **Dhikr counter:** pet the cat to count tasbih, a trackpad haptic on 33/99, and it purrs louder as you go
- 🌙 **Ramadan mode:** suhoor/iftar countdown in the notch, the character fasts too and "eats" at iftar
- 📖 **Quran streak:** "read 1 page" nudge, with a reading position that syncs
- 🕌 **Jummah mode:** Friday reminders (Surah Kahf, ghusl, khutbah time at your masjid)
- 💰 **Zakat calculator** by chat ("I have £4k savings and some gold…")
- 📈 **Halal stock check:** "is NVDA shariah-compliant?" (AAOIFI screening)
- 🗓 **Calendar awareness:** reads your calendar and warns "your 1pm meeting overlaps Dhuhr, pray at 12:50?"
- 🧒 **Kids learning:** the character teaches a short dua or a prophet story at bedtime
- 🔊 **Voice personalities:** soft voice for kids, plain voice for adults

---

## 7. How it could be built (macOS)

- **App:** native **SwiftUI** menu-bar app (no Dock icon). The notch island is a borderless `NSPanel` pinned to
  the top centre at status-bar level, sized from `NSScreen.safeAreaInsets` / `auxiliaryTopLeftArea`.
  Open-source references: *boring.notch*, *NotchDrop*, *DynamicNotchKit*
- **Character:** Rive (state machines, best for interactive animation) or Lottie, with states driven by the agent
- **Agent brain:** LLM with tool calls → `search_quran`, `search_hadith`, `check_restaurant`, `get_prayer_times`,
  `set_exception`, `block_site`
- **Prayer times:** Adhan Swift (offline), CoreLocation
- **Lock overlay:** full-screen window above everything on all Spaces (works for the hackathon, no special
  entitlements needed). Real production: Screen Time / `ManagedSettings` APIs
- **Content shield:** Chrome/Safari extension ↔ local app (native messaging / localhost), plus a DNS-level blocklist
- **Voice:** Apple Speech for speech-to-text, a natural TTS voice for replies

## 8. Hackathon MVP (what to demo)

**Must-have (the 3-minute demo):**
1. The character idles in the notch → hover → peek → click → ask "Can I pray with nail polish?" → answer with sources
2. Paste a London restaurant → evidence → verdict card
3. Fast-forward the clock → "Asr in 10" warning → the lock overlay → tap "Travelling" → the agent explains combining
   prayers and unlocks
4. Kids mode on YouTube → bad thumbnails blur live, the character covers its eyes

**Nice-to-have:** voice, Qibla, Ramadan mode, parent dashboard

---

## Open questions
- Who is the main user: **families/parents** or **young Muslim adults**? (This changes the pitch and default settings)
- Native Swift app, or Electron/Tauri for speed? (Native gives the best notch feel)
- How strict is the lock: a hard lock, or a nudge with "I'll pray in 5"?
- ~~What is the character?~~ **A cat ✅.** Still open: its art style, colour and name
- Team size and hackathon deadline?
