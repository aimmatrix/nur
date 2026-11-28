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

const RULES = {
  sexual: {
    strong: ['porn', 'porno', 'pornhub', 'xxx', 'nsfw', 'onlyfans', 'nude', 'nudes', 'nudity', 'naked', 'hentai',
      'sex scene', 'sex tape', 'stripper', 'striptease', 'erotic', '18+'],
    weak: ['sexy', 'sex', 'hot girls', 'hot girl', 'bikini', 'lingerie', 'twerk', 'twerking', 'thirst trap', 'seductive',
      'booty', 'strip club', 'playboy', 'adult only', 'onlyfan', 'try on haul', 'sensual', 'kissing scene', 'bed scene',
      'uncensored', 'body count'],
  },
  violence: {
    strong: ['gore', 'beheading', 'beheaded', 'graphic violence', 'massacre', 'execution video', 'dead body', 'dead bodies',
      'torture', 'snuff'],
    weak: ['murder', 'murdered', 'brutal', 'bloody', 'street fight', 'fight compilation', 'knockout compilation',
      'stabbing', 'stabbed', 'shot dead', 'gunfight', 'mass shooting', 'killed on camera', 'brutally', 'school shooting',
      'serial killer', 'true crime', 'war footage', 'combat footage', 'gang fight', 'hood fight'],
  },
  gambling: {
    strong: ['casino', 'online casino', 'gambling', 'bet365', 'stake.com', 'slot machine', 'roulette', 'sports betting',
      'betting tips'],
    weak: ['slots', 'poker', 'blackjack', 'jackpot', 'betting', 'bet', 'bets', 'parlay', 'lottery', 'scratch cards',
      'case opening', 'crash gambling', 'draftkings', 'fanduel', 'big win', 'high roller', 'baccarat', 'odds'],
  },
  drugs: {
    strong: ['cocaine', 'heroin', 'meth', 'crack cocaine', 'lsd', 'mdma', 'ecstasy pills', 'drug dealer', 'getting high'],
    weak: ['weed', 'cannabis', 'marijuana', 'stoner', 'stoned', 'edibles', 'vape', 'vaping', 'cigarette', 'cigarettes',
      'shisha', 'hookah', 'drunk', 'beer', 'beers', 'vodka', 'whiskey', 'whisky', 'tequila', 'alcohol', 'cocktail',
      'cocktails', 'wine', 'wine tasting', 'drinking game', 'hangover', 'bar crawl', 'pub crawl', 'brewery', 'lager',
      'champagne', '420'],
  },
  profanity: {
    strong: ['fuck', 'fucking', 'fucked', 'motherfucker', 'fck', 'fuk', 'shit', 'bullshit', 'bitch', 'bitches', 'cunt',
      'dick', 'pussy', 'asshole', 'bastard', 'nigga', 'wtf', 'stfu'],
    weak: ['damn', 'hell yeah', 'crap', 'pissed', 'screw you', 'omfg'],
  },
  horror: {
    strong: ['horror', 'jumpscare', 'jump scare', 'creepypasta', 'exorcism', 'possessed', 'demonic'],
    weak: ['scary', 'haunted', 'ghost', 'ghosts', 'demon', 'demons', 'paranormal', 'terrifying', 'nightmare', 'slasher',
      'zombie', 'zombies', '3am challenge', 'at 3am', 'skinwalker', 'backrooms', 'creepy', 'killer clown',
      "five nights at freddy's", 'fnaf', 'huggy wuggy', 'siren head', 'smiling critters'],
  },
  dating: {
    strong: ['tinder', 'hinge date', 'dating app', 'hookup', 'hook up', 'love island'],
    weak: ['dating', 'first date', 'blind date', 'girlfriend', 'boyfriend', 'kissing', 'flirting', 'flirt', 'rizz',
      'pickup lines', 'pick up lines', 'make out', 'romance', 'romantic', 'valentine', 'bae', 'couple prank', 'my gf', 'my bf'],
  },
  music: {
    strong: ['official music video', 'music video', 'official audio', 'lyric video', 'lyrics', 'remix', 'spotify', 'vevo'],
    weak: ['song', 'songs', 'album', 'concert', 'live performance', 'cover song', 'playlist', 'rap', 'dj', 'edm', 'kpop',
      'k-pop', 'ft.', 'feat.', 'acoustic', 'karaoke', 'singing', 'billboard', 'top 40', 'official video'],
  },
};

const MUSIC_EXEMPT = ['nasheed', 'nasheeds', 'quran', "qur'an", 'recitation', 'tilawat', 'tilawah', 'adhan', 'azan', 'dua',
  'naat', 'vocals only', 'no music', 'without music', 'voice only', 'dhikr'];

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

function falseGambling(term, text) {
  const t = text.toLowerCase();
  if (term === 'bet') return !(/betting|casino|£|\$|won|odds|stake/.test(t));
  if (term === 'odds') return !(/bet|bookie|bookmaker/.test(t));
  if (term === 'big win') return !(/slot|casino|stake|bet/.test(t));
  return false;
}

/** Returns {category, term} for the first enabled category that matches, or null. */
export function classifyItem(item, categories) {
  const head = `${item.title || ''} \u2022 ${item.channel || ''}`;
  const desc = (item.description || '').slice(0, 600);
  for (const cat of ALL_CATEGORIES) {
    if (!categories.includes(cat)) continue;
    const r = COMPILED[cat];
    if (cat === 'music' && MUSIC_EXEMPT_RE.test(head)) continue;
    const m = head.match(r.strong) || head.match(r.weak);
    if (m) {
      const term = m[0].toLowerCase();
      if (cat === 'gambling' && falseGambling(term, head)) continue;
      return { category: cat, term };
    }
    if (cat === 'profanity') {
      const o = head.match(OBFUSCATED);
      if (o) return { category: cat, term: o[0].toLowerCase() };
    }
    if (desc && cat !== 'music') {
      const d = desc.match(r.strong);
      if (d) return { category: cat, term: d[0].toLowerCase() };
    }
  }
  return null;
}

export function classifyLocal(items, config) {
  if (!config.enabled) return items.map((i) => ({ id: i.id, block: false }));
  const allowed = new Set((config.allowedChannels || []).map((c) => c.toLowerCase().trim()));
  return items.map((i) => {
    if (i.channel && allowed.has(i.channel.toLowerCase().trim())) return { id: i.id, block: false };
    const hit = classifyItem(i, config.categories || DEFAULT_CATEGORIES);
    return hit
      ? { id: i.id, block: true, category: hit.category, reason: `${LABELS[hit.category]} ("${hit.term}")` }
      : { id: i.id, block: false };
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
