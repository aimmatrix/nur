// Offline rules: used when the Nur app is not running. Mirrors Sources/NurShield/ShieldRules.swift;
// keep the two lists in sync.

export const ALL_CATEGORIES = ['sexual', 'violence', 'gambling', 'drugs', 'profanity', 'horror', 'dating', 'music'];
export const DEFAULT_CATEGORIES = ALL_CATEGORIES.filter((c) => c !== 'music');

export const LABELS = {
  sexual: 'Sexual content / nudity',
  violence: 'Violence / gore',
  gambling: 'Gambling',
  drugs: 'Drugs / alcohol',
  profanity: 'Swearing',
  horror: 'Horror',
  dating: 'Dating / romance',
  music: 'Music',
};

// ---- GENERATED from Sources/NurShield/ShieldRules.swift (extension/tools/sync_rules.py) ----
const RULES = {
  sexual: {
    strong: [
      'porn', 'porno', 'pornhub', 'pornography', 'xxx', 'nsfw', 'onlyfans', 'nude', 'nudes', 'nudity', 'naked',
      'topless', 'hentai', 'sex scene', 'sex scenes', 'sex tape', 'sex video', 'stripper', 'strippers', 'striptease',
      'erotic', 'erotica', '18+', 'explicit scene', 'camgirl', 'cam girl', 'fansly', 'xvideos', 'xhamster', 'rule34',
      'rule 34', 'milf', 'lewd', 'nip slip', 'wardrobe malfunction', 'no bra', 'braless', 'see through',
      'see-through', 'softcore', 'hardcore porn', 'adult film', 'adult video', 'fetish'],
    weak: [
      'sexy', 'sex', 'hot girls', 'hot girl', 'bikini', 'bikinis', 'lingerie', 'twerk', 'twerking', 'thirst trap',
      'seductive', 'seduce', 'booty', 'strip club', 'playboy', 'adult only', 'adults only', 'onlyfan', 'try on haul',
      'sensual', 'kissing scene', 'bed scene', 'body count', 'hot scene', 'steamy', 'spicy scene', 'only fans',
      'big boobs', 'boobs', 'cleavage', 'panties', 'thong', 'bathing suit try on', 'swimsuit try on',
      'skinny dipping', 'pole dance', 'pole dancing', 'lap dance', 'hookup culture'],
  },
  violence: {
    strong: [
      'beheading', 'beheaded', 'graphic violence', 'massacre', 'execution video', 'dead body', 'dead bodies',
      'torture', 'torture video', 'snuff', 'corpse', 'corpses', 'dismembered', 'decapitated', 'decapitation',
      'mutilated', 'murder caught on camera', 'kill compilation', 'brutal murder', 'brutal killing'],
    weak: [
      'murder', 'murdered', 'brutal', 'bloody', 'bloodbath', 'street fight', 'fight compilation',
      'knockout compilation', 'stabbing', 'stabbed', 'shot dead', 'gunfight', 'mass shooting', 'killed on camera',
      'brutally', 'school shooting', 'serial killer', 'true crime', 'war footage', 'combat footage', 'gang fight',
      'hood fight', 'bodycam', 'body cam footage', 'shootout', 'knife attack', 'beaten to death',
      'car crash compilation', 'fatal crash', 'brawl', 'brawls', 'most violent', 'violent fight', 'blood everywhere'],
  },
  gambling: {
    strong: [
      'casino', 'online casino', 'gambling', 'bet365', 'stake.com', 'slot machine', 'roulette', 'sports betting',
      'betting tips'],
    weak: [
      'slots', 'poker', 'blackjack', 'jackpot', 'betting', 'bet', 'bets', 'parlay', 'lottery', 'scratch cards',
      'case opening', 'crash gambling', 'draftkings', 'fanduel', 'big win', 'high roller', 'baccarat', 'odds'],
  },
  drugs: {
    strong: [
      'cocaine', 'heroin', 'meth', 'crack cocaine', 'lsd', 'mdma', 'ecstasy pills', 'drug dealer', 'getting high'],
    weak: [
      'weed', 'cannabis', 'marijuana', 'stoner', 'stoned', 'edibles', 'vape', 'vaping', 'cigarette', 'cigarettes',
      'shisha', 'hookah', 'drunk', 'beer', 'beers', 'vodka', 'whiskey', 'whisky', 'tequila', 'alcohol', 'cocktail',
      'cocktails', 'wine', 'wine tasting', 'drinking game', 'hangover', 'bar crawl', 'pub crawl', 'brewery', 'lager',
      'champagne', '420'],
  },
  profanity: {
    strong: [
      'fuck', 'fucking', 'fucked', 'motherfucker', 'fck', 'fuk', 'shit', 'bullshit', 'bitch', 'bitches', 'cunt',
      'dick', 'pussy', 'asshole', 'bastard', 'nigga', 'wtf', 'stfu'],
    weak: [
      'damn', 'hell yeah', 'crap', 'pissed', 'screw you', 'omfg'],
  },
  horror: {
    strong: [
      'horror', 'jumpscare', 'jump scare', 'creepypasta', 'exorcism', 'possessed', 'demonic'],
    weak: [
      'scary', 'haunted', 'ghost', 'ghosts', 'demon', 'demons', 'paranormal', 'terrifying', 'nightmare', 'slasher',
      'zombie', 'zombies', '3am challenge', 'at 3am', 'skinwalker', 'backrooms', 'creepy', 'killer clown',
      "five nights at freddy's", 'fnaf', 'huggy wuggy', 'siren head', 'smiling critters'],
  },
  dating: {
    strong: [
      'tinder', 'hinge date', 'dating app', 'hookup', 'hook up', 'love island'],
    weak: [
      'dating', 'first date', 'blind date', 'girlfriend', 'boyfriend', 'kissing', 'flirting', 'flirt', 'rizz',
      'pickup lines', 'pick up lines', 'make out', 'romance', 'romantic', 'valentine', 'bae', 'couple prank',
      'my gf', 'my bf'],
  },
  music: {
    strong: [
      'official music video', 'music video', 'official audio', 'lyric video', 'lyrics', 'remix', 'spotify', 'vevo'],
    weak: [
      'song', 'songs', 'album', 'concert', 'live performance', 'cover song', 'playlist', 'rap', 'dj', 'edm', 'kpop',
      'k-pop', 'ft.', 'feat.', 'acoustic', 'karaoke', 'singing', 'billboard', 'top 40', 'official video'],
  },
};
const MUSIC_EXEMPT = [
  'nasheed', 'nasheeds', 'quran', "qur'an", 'recitation', 'tilawat', 'tilawah', 'adhan', 'azan', 'dua', 'naat',
  'vocals only', 'no music', 'without music', 'voice only', 'dhikr'];
const GORE_SEEKING = [
  'gore', 'gory', 'gruesome', 'bestgore', 'liveleak', 'uncensored footage', 'uncensored video', 'uncensored clip',
  'real death', 'real deaths', 'death caught on camera', 'deaths caught on camera', 'dying on camera',
  'died on camera', 'people dying', 'death compilation', 'execution video', 'beheading video', 'snuff',
  'graphic footage', 'graphic video', 'graphic clip', 'graphic content', 'graphic images', 'graphic scenes',
  'graphic violence', 'no blur', 'unblurred', 'dismembered', 'decapitated', 'decapitation'];
const NEWS_CHANNELS = [
  'bbc news', 'bbc world service', 'bbc newsnight', 'bbc news arabic', 'bbc urdu', 'sky news', 'al jazeera english',
  'al jazeera', 'aljazeera', 'cnn', 'cnn international', 'reuters', 'associated press', 'ap archive', 'the guardian',
  'guardian news', 'channel 4 news', 'itv news', 'nbc news', 'abc news', 'abc news (australia)', 'cbs news',
  'cbs evening news', 'dw news', 'dw', 'france 24 english', 'france 24', 'trt world', 'middle east eye',
  'pbs newshour', 'lbc', 'lbc news', 'gb news', 'times radio', 'bloomberg', 'bloomberg television',
  'bloomberg originals', 'cna', 'cna insider', 'wion', 'ndtv', 'ndtv world', 'msnbc', 'fox news', 'cnbc',
  'cnbc international', 'euronews', 'euronews english', 'the telegraph', 'the independent', 'financial times',
  'the economist', 'vice news', 'wall street journal', 'the wall street journal', 'new york times',
  'the new york times', 'washington post', 'the washington post', 'nbc nightly news', 'good morning america',
  '60 minutes', 'frontline pbs', 'pbs news', 'global news', 'cbc news', 'cbc news: the national', 'ctv news',
  'rte news', 'sbs news', '9 news australia', '7news australia', 'trt', 'anadolu', 'dawn news', 'geo news',
  'ary news', 'the hindu', 'india today', 'aaj tak', 'times of india', 'hindustan times', 'arab news', 'al arabiya',
  'al arabiya english', 'skynews', 'sky news australia', 'news18', 'abc news in-depth', 'trt world now', '5 news',
  'channel 5 news'];
const NEWS_CUES = [
  'breaking', 'breaking news', 'live:', 'live updates', 'live coverage', 'news', 'newsnight', 'news at ten',
  'report', 'reports', 'reporting', 'update', 'updates', 'explained', 'analysis', 'latest', 'press conference',
  'killed in', 'strike on', 'strikes on', 'ceasefire', 'bulletin', 'headlines', 'newsroom', 'correspondent',
  'eyewitness', 'minister', 'prime minister', 'president', 'government', 'un says', 'officials say', 'police say',
  'investigation', 'inquiry', 'arrested', 'charged with', 'sentenced', 'court hears', 'on trial', 'local news'];
const DISTRESSING = [
  'war', 'wars', 'warzone', 'war zone', 'attack', 'attacks', 'attacked', 'killed', 'kills', 'killing', 'killings',
  'dead', 'deaths', 'death toll', 'bomb', 'bombs', 'bombing', 'bombings', 'bombed', 'airstrike', 'airstrikes',
  'air strike', 'air strikes', 'strike on', 'strikes on', 'missile', 'missiles', 'drone strike', 'shelling', 'shot',
  'shooting', 'shootings', 'gunman', 'gunmen', 'gunfire', 'stabbing', 'stabbed', 'massacre', 'genocide', 'invasion',
  'hostage', 'hostages', 'terror', 'terrorist', 'terrorism', 'explosion', 'blast', 'casualties', 'injured',
  'wounded', 'injuries', 'riot', 'riots', 'violence', 'violent', 'murder', 'murdered', 'conflict', 'fighting',
  'battle', 'troops', 'army', 'military', 'assault', 'raid', 'crime', 'abuse', 'famine', 'refugees'];
const FOOTAGE_WORDS = [
  'footage', 'video', 'clip', 'clips', 'warning', 'content', 'scenes', 'uncensored', 'fight', 'attack', 'shooting',
  'killed', 'dead', 'blood'];
// ---- END GENERATED ----

const escape = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&').replace(/ /g, '[\\s\\-_]+');
const matcher = (list) => {
  const body = [...list].sort((a, b) => b.length - a.length).map(escape).join('|');
  return new RegExp(`(?<![\\p{L}\\p{N}])(?:${body})(?![\\p{L}\\p{N}])`, 'iu');
};
const COMPILED = Object.fromEntries(
  Object.entries(RULES).map(([k, v]) => [k, { strong: matcher(v.strong), weak: matcher(v.weak) }]),
);
const MUSIC_EXEMPT_RE = matcher(MUSIC_EXEMPT);
const OBFUSCATED = /(?<![\p{L}\p{N}])(f[*@#u_\-.]{1,3}c?k|sh[*!1i]t|b[*!1i]tch|a[*s$]{2}hole)/iu;

const NEWS_CHANNELS_RE = matcher(NEWS_CHANNELS);
const NEWS_CUES_RE = matcher(NEWS_CUES);
const GORE_RE = matcher(GORE_SEEKING);
const GRAPHIC_RE = matcher(['graphic']);
const FOOTAGE_RE = matcher(FOOTAGE_WORDS);
const DISTRESSING_RE = matcher(DISTRESSING);
export const NEWS_REASON = 'Distressing news: may show violence or injuries';

/** For tests: the raw lists, compared with the Swift source by tools/test_rules.mjs. */
export const LISTS = { RULES, MUSIC_EXEMPT, GORE_SEEKING, NEWS_CHANNELS, NEWS_CUES, DISTRESSING, FOOTAGE_WORDS };

function falseGambling(term, text) {
  const t = text.toLowerCase();
  if (term === 'bet') return !(/betting|casino|£|\$|won|odds|stake/.test(t));
  if (term === 'odds') return !(/bet|bookie|bookmaker/.test(t));
  if (term === 'big win') return !(/slot|casino|stake|bet/.test(t));
  return false;
}

const first = (re, text) => { const m = text.match(re); return m ? m[0].toLowerCase() : null; };

/** Known news channel, or a news-style title / description. */
export function isNews(item) {
  const channel = (item.channel || '').trim();
  if (channel && NEWS_CHANNELS_RE.test(channel)) return true;
  return NEWS_CUES_RE.test(`${item.title || ''} • ${(item.description || '').slice(0, 300)}`);
}

/** Gore-seeking term in the title / channel ("graphic" only next to violence or footage words). */
export function goreTerm(head) {
  const g = first(GORE_RE, head);
  if (g) return g;
  if (GRAPHIC_RE.test(head) && (FOOTAGE_RE.test(head) || DISTRESSING_RE.test(head) || COMPILED.violence.weak.test(head))) return 'graphic';
  return null;
}

function categoryHit(cat, head, desc) {
  const r = COMPILED[cat];
  if (cat === 'music' && MUSIC_EXEMPT_RE.test(head)) return null;
  const t = first(r.strong, head) || first(r.weak, head);
  if (t) return cat === 'gambling' && falseGambling(t, head) ? null : t;
  if (cat === 'profanity') { const o = first(OBFUSCATED, head); if (o) return o; }
  if (cat !== 'music' && desc) { const d = first(r.strong, desc); if (d) return d; }
  return null;
}

const blockVerdict = (cat, term) => ({ level: 'block', category: cat, term, reason: `${LABELS[cat]} ("${term}")` });

/** Three-level verdict {level: 'allow'|'warn'|'block', category, term, reason}: first block wins, then first warn. */
export function judgeItem(item, categories) {
  const head = `${item.title || ''} • ${item.channel || ''}`;
  const desc = (item.description || '').slice(0, 600);
  const news = isNews(item);
  let warn = null;
  // Gore-seeking titles are named as violence first, even when another category also matches ("graphic … 18+").
  if (categories.includes('violence')) { const g = goreTerm(head); if (g) return blockVerdict('violence', g); }
  for (const cat of ALL_CATEGORIES) {
    if (!categories.includes(cat)) continue;
    if (cat === 'violence') {
      const r = COMPILED.violence;
      const hit = first(r.strong, head) || first(r.weak, head) || (desc ? first(r.strong, desc) : null);
      if (news) {
        const t = hit || first(DISTRESSING_RE, head);
        if (!warn && t) warn = { level: 'warn', category: 'news', term: t, reason: NEWS_REASON };
        continue;
      }
      if (hit) return blockVerdict('violence', hit);
      continue;
    }
    const hit = categoryHit(cat, head, desc);
    if (!hit) continue;
    if (cat === 'horror' && news && !COMPILED.horror.strong.test(head)) {
      if (!warn) warn = { level: 'warn', category: 'news', term: hit, reason: NEWS_REASON };
      continue;
    }
    return blockVerdict(cat, hit);
  }
  return warn || { level: 'allow' };
}

/** Blocks only (older callers): {category, term} or null. */
export function classifyItem(item, categories) {
  const v = judgeItem(item, categories);
  return v.level === 'block' ? { category: v.category, term: v.term } : null;
}

/** Same shape as the bridge's /classify results. Kids mode: a warning also sets block: true. */
export function classifyLocal(items, config) {
  if (!config.enabled) return items.map((i) => ({ id: i.id, block: false, level: 'allow' }));
  const allowed = new Set((config.allowedChannels || []).map((c) => c.toLowerCase().trim()));
  return items.map((i) => {
    if (i.channel && allowed.has(i.channel.toLowerCase().trim())) return { id: i.id, block: false, level: 'allow' };
    const v = judgeItem(i, config.categories || DEFAULT_CATEGORIES);
    if (v.level === 'allow') return { id: i.id, block: false, level: 'allow' };
    return { id: i.id, level: v.level, block: v.level === 'block' || (v.level === 'warn' && !!config.kidsMode),
      category: v.category, reason: v.reason };
  });
}

// Built-in site block list, grouped by the category that switches it on.
export const DEFAULT_BLOCKLIST = {
  sexual: ['pornhub.com', 'xvideos.com', 'xnxx.com', 'xhamster.com', 'redtube.com', 'youporn.com', 'tube8.com',
    'spankbang.com', 'eporner.com', 'beeg.com', 'porn.com', 'brazzers.com', 'onlyfans.com', 'fansly.com', 'manyvids.com',
    'chaturbate.com', 'stripchat.com', 'livejasmin.com', 'bongacams.com', 'cam4.com', 'myfreecams.com', 'camsoda.com',
    'motherless.com', 'rule34.xxx', 'e-hentai.org', 'nhentai.net', 'hentaihaven.xxx', 'literotica.com', 'xhamster.desi',
    'pornpics.com', 'sxyprn.com', 'thisvid.com', 'hqporner.com', 'erome.com'],
  gambling: ['bet365.com', 'williamhill.com', 'paddypower.com', 'betfair.com', 'skybet.com', 'ladbrokes.com',
    'coral.co.uk', 'betway.com', 'betfred.com', 'betvictor.com', 'unibet.com', 'unibet.co.uk', 'bwin.com', '888.com',
    '888casino.com', '888poker.com', 'pokerstars.com', 'pokerstars.uk', 'stake.com', 'stake.us', 'roobet.com',
    'draftkings.com', 'fanduel.com', 'casumo.com', 'leovegas.com', 'jackpotjoy.com', 'mrgreen.com', 'grosvenorcasinos.com',
    '1xbet.com', 'gamdom.com', 'csgoempire.com', 'rollbit.com', 'bc.game', 'betmgm.com', 'pinnacle.com',
    'national-lottery.co.uk', 'tombola.co.uk', 'mecca.com', 'galabingo.com', 'virginbet.com', 'boylesports.com'],
  dating: ['tinder.com', 'bumble.com', 'hinge.co', 'match.com', 'pof.com', 'plentyoffish.com', 'okcupid.com',
    'grindr.com', 'badoo.com', 'zoosk.com', 'eharmony.com', 'eharmony.co.uk', 'ashleymadison.com', 'feeld.co',
    'happn.com', 'adultfriendfinder.com', 'meetme.com', 'skout.com'],
};

// Host keywords that are blocked anywhere in a domain name (only when their category is on).
export const HOST_KEYWORDS = {
  sexual: ['porn', 'xxx', 'hentai', 'xvideo', 'sexcam', 'livesex', 'camgirl', 'nsfw'],
  gambling: ['casino', 'gambling', 'sportsbet', 'betting'],
};

/** Which category put this host on the list, if any (for the blocked page + log). */
export function reasonForHost(host, config) {
  const h = (host || '').toLowerCase().replace(/^www\./, '');
  const matches = (d) => h === d || h.endsWith(`.${d}`);
  if ((config.blockedDomains || []).some(matches)) return 'On your family block list';
  for (const [cat, list] of Object.entries(DEFAULT_BLOCKLIST)) {
    if ((config.categories || []).includes(cat) && list.some(matches)) return LABELS[cat];
  }
  for (const [cat, words] of Object.entries(HOST_KEYWORDS)) {
    if ((config.categories || []).includes(cat) && words.some((w) => h.includes(w))) return LABELS[cat];
  }
  return 'Blocked by Nur';
}
