// Runs the shared rule cases (rule_cases.json, also used by Tests/NurTests/ShieldTests.swift) against rules.js,
// checks that rules.js has exactly the Swift keyword lists, and checks the /classify-shaped output.
// Usage: node extension/tools/test_rules.mjs
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { classifyLocal, classifyItem, DEFAULT_CATEGORIES, isNews, judgeItem, LISTS, NEWS_REASON } from '../rules.js';

const here = dirname(fileURLToPath(import.meta.url));
const root = join(here, '..', '..');
let passed = 0;
let failed = 0;
const check = (ok, label, detail = '') => {
  if (ok) { passed++; return; }
  failed++;
  console.error(`FAIL ${label}${detail ? `\n     ${detail}` : ''}`);
};

// 1. Shared cases.
const { cases } = JSON.parse(readFileSync(join(here, 'rule_cases.json'), 'utf8'));
for (const c of cases) {
  const v = judgeItem({ title: c.title, channel: c.channel || '' }, c.categories || DEFAULT_CATEGORIES);
  check(v.level === c.level, `level  ${c.title} [${c.channel || ''}]`, `want ${c.level}, got ${JSON.stringify(v)}`);
  if (c.category) check(v.category === c.category, `category  ${c.title}`, `want ${c.category}, got ${v.category}`);
}

// 2. The lists match ShieldRules.swift exactly.
const swift = readFileSync(join(root, 'Sources', 'NurShield', 'ShieldRules.swift'), 'utf8');
const parse = (body) => JSON.parse(`[${body.trim().replace(/,\s*$/, '')}]`);
const swiftList = (name) => parse(swift.match(new RegExp(`${name}\\s*=\\s*PhraseMatcher\\(\\[([\\s\\S]*?)\\]\\)`))[1]);
const swiftCat = (cat) => {
  const m = swift.match(new RegExp(`\\.${cat}: CategoryRules\\(\\s*strong: PhraseMatcher\\(\\[([\\s\\S]*?)\\]\\),\\s*weak: PhraseMatcher\\(\\[([\\s\\S]*?)\\]\\)\\)`));
  return { strong: parse(m[1]), weak: parse(m[2]) };
};
const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
for (const cat of Object.keys(LISTS.RULES)) {
  const s = swiftCat(cat);
  check(same(s.strong, LISTS.RULES[cat].strong), `list ${cat}.strong matches Swift`, 'run: python3 extension/tools/sync_rules.py');
  check(same(s.weak, LISTS.RULES[cat].weak), `list ${cat}.weak matches Swift`, 'run: python3 extension/tools/sync_rules.py');
}
for (const [js, sw] of [['MUSIC_EXEMPT', 'musicExempt'], ['GORE_SEEKING', 'goreSeeking'], ['NEWS_CHANNELS', 'newsChannels'],
  ['NEWS_CUES', 'newsCues'], ['DISTRESSING', 'distressing'], ['FOOTAGE_WORDS', 'footageWords']]) {
  check(same(swiftList(sw), LISTS[js]), `list ${js} matches Swift ${sw}`, 'run: python3 extension/tools/sync_rules.py');
}
check(swift.includes(`"${NEWS_REASON}"`), 'news reason text matches Swift');

// 3. Extra behaviour.
check(isNews({ title: 'Anything', channel: 'Al Jazeera English' }), 'known news channel');
check(!isNews({ title: 'Minecraft speedrun', channel: 'Dream' }), 'not news');
check(classifyItem({ title: 'Missile strike kills 12', channel: 'Sky News' }, DEFAULT_CATEGORIES) === null, 'warn is not a block for older callers');
check(classifyItem({ title: 'Casino slots big win' }, DEFAULT_CATEGORIES)?.category === 'gambling', 'classifyItem block');
check(judgeItem({ title: 'my vlog', description: 'link to my onlyfans in bio' }, DEFAULT_CATEGORIES).category === 'sexual', 'description strong term');
check(judgeItem({ title: 'my day vlog', description: 'we had a beer' }, DEFAULT_CATEGORIES).level === 'allow', 'description weak term ignored');
check(judgeItem({ title: 'this game is f*cking hard' }, DEFAULT_CATEGORIES).category === 'profanity', 'obfuscated profanity');

const items = [
  { id: 'n', title: 'Missile strike on Kyiv kills 12', channel: 'Sky News' },
  { id: 'g', title: 'Casino slots big win' },
  { id: 'q', title: 'Surah Al-Kahf recitation' },
  { id: 'a', title: 'Gore warning', channel: 'Safe Kids TV' },
];
const cfg = { enabled: true, kidsMode: false, categories: DEFAULT_CATEGORIES, allowedChannels: ['safe kids tv'] };
const normal = classifyLocal(items, cfg);
check(same(normal.map((r) => r.level), ['warn', 'block', 'allow', 'allow']), 'classifyLocal levels', JSON.stringify(normal));
check(same(normal.map((r) => r.block), [false, true, false, false]), 'classifyLocal block flags (normal)');
check(normal[0].category === 'news' && normal[0].reason === NEWS_REASON, 'warn carries category + reason');
const kids = classifyLocal(items, { ...cfg, kidsMode: true });
check(same(kids.map((r) => r.block), [true, true, false, false]), 'kids mode: warn also blocks', JSON.stringify(kids));
check(kids[0].level === 'warn', 'kids mode keeps level warn');
check(classifyLocal(items, { ...cfg, enabled: false }).every((r) => r.level === 'allow' && !r.block), 'disabled shield allows all');

console.log(`${failed ? 'FAILED' : 'ok'}: ${passed} passed, ${failed} failed (${cases.length} shared cases)`);
process.exit(failed ? 1 : 0);
