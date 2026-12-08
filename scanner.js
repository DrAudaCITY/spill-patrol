#!/usr/bin/env node
/*
 * Steam -> Roblox gap scanner
 *
 * 1. Pulls recently released Steam games from several Steam lists
 *    (popular new releases, newest releases, top sellers, most played).
 * 2. Keeps games released in the last N days and ranks them by live player count.
 * 3. Searches Roblox for each title: are there direct copies, and are people playing them?
 * 4. Scores each one as an opportunity (Steam heat x Roblox gap x Roblox audience fit)
 *    and writes output/report.html + output/results.json.
 *
 * Usage:  node scanner.js [--days 45] [--limit 30] [--min-players 100] [--out output]
 * Needs Node 18+ (built-in fetch). No API keys.
 */
'use strict';
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');

// ---------- options ----------
const argv = process.argv.slice(2);
const opt = (name, def) => {
  const i = argv.indexOf('--' + name);
  return i >= 0 && argv[i + 1] !== undefined ? argv[i + 1] : def;
};
const DAYS = Number(opt('days', 45));
const LIMIT = Number(opt('limit', 30));
const MIN_PLAYERS = Number(opt('min-players', 100));
const OUT = path.resolve(opt('out', path.join(__dirname, 'output')));
const CACHE_FILE = path.join(OUT, '.cache.json');
const UA = 'Mozilla/5.0 (compatible; trend-gap-scanner/1.0)';

// ---------- helpers ----------
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const log = (...a) => console.error(...a);

async function fetchText(url, { retries = 3, label = url } = {}) {
  for (let attempt = 0; ; attempt++) {
    try {
      const res = await fetch(url, { headers: { 'User-Agent': UA, 'Accept-Language': 'en-US' } });
      if (res.status === 429 || res.status >= 500) throw new Error('HTTP ' + res.status);
      if (!res.ok) return null;
      return await res.text();
    } catch (e) {
      if (attempt >= retries) {
        log(`  ! gave up on ${label}: ${e.message}`);
        return null;
      }
      await sleep(1500 * 2 ** attempt);
    }
  }
}
async function fetchJSON(url, o) {
  const t = await fetchText(url, o);
  if (!t) return null;
  try { return JSON.parse(t); } catch { return null; }
}

async function mapLimit(items, n, fn) {
  const out = new Array(items.length);
  let i = 0;
  await Promise.all(Array.from({ length: Math.min(n, items.length) }, async () => {
    while (i < items.length) {
      const idx = i++;
      out[idx] = await fn(items[idx], idx);
    }
  }));
  return out;
}

const decodeHtml = (s) => String(s)
  .replace(/&amp;/g, '&').replace(/&quot;/g, '"').replace(/&#0?39;/g, "'")
  .replace(/&lt;/g, '<').replace(/&gt;/g, '>');
const esc = (s) => String(s ?? '')
  .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
const fmt = (n) => (n == null ? '–' : Number(n).toLocaleString('en-US'));

// ---------- cache ----------
let cache = {};
try { cache = JSON.parse(fs.readFileSync(CACHE_FILE, 'utf8')); } catch {}
const cacheGet = (key, maxAgeH) => {
  const e = cache[key];
  return e && Date.now() - e.t < maxAgeH * 3600e3 ? e.v : undefined;
};
const cacheSet = (key, v) => { cache[key] = { t: Date.now(), v }; };

// ---------- Steam ----------
const SEARCH_RE = /data-ds-appid="(\d+)"[\s\S]*?<span class="title">([^<]+)<\/span>[\s\S]*?search_released[^>]*>\s*([^<]*)</g;

async function steamSearch(params, pages) {
  const found = [];
  for (let p = 0; p < pages; p++) {
    const url = `https://store.steampowered.com/search/results/?query&start=${p * 50}&count=50` +
      `&infinite=1&cc=us&l=english&category1=998&${params}`;
    const j = await fetchJSON(url, { label: `steam search ${params} p${p}` });
    if (!j || !j.results_html) break;
    let m;
    SEARCH_RE.lastIndex = 0;
    while ((m = SEARCH_RE.exec(j.results_html))) {
      found.push({ appid: Number(m[1]), name: decodeHtml(m[2]).trim(), released: m[3].trim() });
    }
    if ((p + 1) * 50 >= (j.total_count || 0)) break;
    await sleep(300);
  }
  return found;
}

// appid -> today's peak concurrent players, for games on Steam's top-100 most-played chart
async function steamMostPlayed() {
  const j = await fetchJSON('https://api.steampowered.com/ISteamChartsService/GetMostPlayedGames/v1/');
  return new Map((j?.response?.ranks || []).map((r) => [r.appid, r.peak_in_game || 0]));
}

async function steamAppDetails(appid) {
  const key = 'app:' + appid;
  const hit = cacheGet(key, 24 * 7);
  if (hit !== undefined) return hit;
  const j = await fetchJSON(`https://store.steampowered.com/api/appdetails?appids=${appid}&cc=us&l=english`,
    { label: `appdetails ${appid}` });
  const d = j?.[appid]?.success ? j[appid].data : null;
  const v = d && {
    type: d.type,
    name: d.name,
    released: d.release_date?.date || '',
    comingSoon: !!d.release_date?.coming_soon,
    short: decodeHtml(d.short_description || ''),
    header: d.header_image || '',
    requiredAge: Number(d.required_age) || 0,
    descriptors: d.content_descriptors?.ids || [],
    genres: (d.genres || []).map((g) => g.description),
    categories: (d.categories || []).map((c) => c.description),
    isFree: !!d.is_free,
    price: d.price_overview?.final_formatted || (d.is_free ? 'Free' : ''),
  };
  if (v) cacheSet(key, v);
  await sleep(250);
  return v;
}

async function steamPlayers(appid) {
  const j = await fetchJSON(
    `https://api.steampowered.com/ISteamUserStats/GetNumberOfCurrentPlayers/v1/?appid=${appid}`,
    { retries: 1, label: `players ${appid}` });
  return j?.response?.result === 1 ? j.response.player_count : 0;
}

async function steamTags(appid) {
  const key = 'tags:' + appid;
  const hit = cacheGet(key, 24);
  if (hit !== undefined) return hit;
  const j = await fetchJSON(`https://steamspy.com/api.php?request=appdetails&appid=${appid}`,
    { retries: 1, label: `steamspy ${appid}` });
  const tags = j && j.tags && !Array.isArray(j.tags)
    ? Object.entries(j.tags).sort((a, b) => b[1] - a[1]).map(([t]) => t).slice(0, 15)
    : [];
  cacheSet(key, tags);
  await sleep(1100); // SteamSpy asks for <= 1 request/second
  return tags;
}

function parseDate(s) {
  if (!s) return NaN;
  const t = Date.parse(s.replace(/(\d+)(st|nd|rd|th)/, '$1'));
  return t;
}

// ---------- Roblox ----------
const SESSION = crypto.randomUUID();

async function robloxSearch(query) {
  const key = 'rbx:' + query.toLowerCase();
  const hit = cacheGet(key, 6);
  if (hit !== undefined) return hit;
  const url = 'https://apis.roblox.com/search-api/omni-search?searchQuery=' +
    encodeURIComponent(query) + `&sessionId=${SESSION}&pageType=all`;
  const j = await fetchJSON(url, { label: `roblox "${query}"` });
  const games = [];
  for (const g of j?.searchResults || []) {
    if (g.contentGroupType !== 'Game') continue;
    for (const c of g.contents || []) {
      games.push({
        name: c.name,
        players: c.playerCount || 0,
        up: c.totalUpVotes || 0,
        down: c.totalDownVotes || 0,
        creator: c.creatorName || '',
        url: `https://www.roblox.com/games/${c.rootPlaceId}`,
        sponsored: !!c.isSponsored,
      });
    }
  }
  if (j) cacheSet(key, games);
  await sleep(400);
  return games;
}

// ---------- title matching ----------
const STOP = new Set(['the', 'a', 'an', 'and', 'of', 'to', 'in', 'on', 'for', 'vs', 'n']);
const EDITION = new Set(['remastered', 'remaster', 'remake', 'retold', 'enhanced', 'edition', 'definitive',
  'deluxe', 'complete', 'hd', 'goty', 'ultimate', 'reloaded', 'demo', 'playtest', 'early', 'access']);
const ROMAN = /^(i{1,3}|iv|v|vi{0,3}|ix|x)$/;

const norm = (s) => decodeHtml(s).toLowerCase().normalize('NFKD').replace(/[̀-ͯ]/g, '')
  .replace(/[™®©]/g, '').replace(/&/g, ' and ').replace(/[^a-z0-9]+/g, ' ').trim();
const tokens = (s) => norm(s).split(' ').filter((t) => t && !STOP.has(t));

function coreTitle(name) {
  const clean = decodeHtml(name).replace(/[™®©]/g, '');
  const head = clean.split(/\s*:\s+|\s+[-–—]\s+/)[0];
  return tokens(head).length ? head.trim() : clean.trim();
}
function coreTokens(name) {
  const t = tokens(coreTitle(name)).filter((x) => !EDITION.has(x) && !/^\d+$/.test(x) && !ROMAN.test(x));
  return t.length ? t : tokens(coreTitle(name));
}

function matchStrength(core, robloxName) {
  const rt = new Set(tokens(robloxName));
  // also allow joined tokens ("robrun" for "rob run")
  const joined = norm(robloxName).replace(/ /g, '');
  let hit = 0;
  for (const t of core) if (rt.has(t) || (t.length >= 4 && rt.has(t + 's'))) hit++;
  if (hit < core.length && core.length > 1 && joined.includes(core.join(''))) hit = core.length;
  return hit / core.length;
}

// ---------- Roblox audience fit ----------
const FIT_PLUS = {
  'Co-op': 'co-op', 'Online Co-Op': 'co-op', 'Multiplayer': 'multiplayer', 'Massively Multiplayer': 'multiplayer',
  'PvP': 'PvP', 'Physics': 'physics', 'Funny': 'funny', 'Comedy': 'funny', 'Party Game': 'party game',
  'Simulation': 'sim', 'Casual': 'casual', 'Horror': 'horror', 'Survival': 'survival', 'Sandbox': 'sandbox',
  'Building': 'building', 'Base-Building': 'building', 'Crafting': 'crafting', 'Platformer': 'platformer/obby',
  '3D Platformer': 'platformer/obby', 'Parkour': 'parkour/obby', 'Idler': 'idle', 'Clicker': 'idle',
  'Tower Defense': 'tower defense', 'Battle Royale': 'battle royale', 'Social Deduction': 'social deduction',
  'Driving': 'driving', 'Racing': 'racing', 'Fishing': 'fishing', 'Farming Sim': 'farming', 'Life Sim': 'life sim',
  'Cute': 'cute', 'Creature Collector': 'collecting', 'Extraction Shooter': 'extraction', 'Open World': 'open world',
  'Roguelite': 'roguelite', 'Management': 'tycoon', 'Automation': 'tycoon', 'Heist': 'heist', 'Pets': 'pets',
  'Hero Shooter': 'hero shooter', 'Arena Shooter': 'arena shooter', 'Online PvP': 'PvP', 'Online Co-op': 'co-op',
};
const FIT_MINUS = {
  'Story Rich': 'story-driven', 'Visual Novel': 'visual novel', 'Turn-Based Strategy': 'turn-based strategy',
  'Grand Strategy': 'grand strategy', '4X': '4X', 'Point & Click': 'point & click', 'Card Game': 'card game',
  'Real-Time Strategy': 'RTS', 'RTS': 'RTS', 'Sexual Content': 'sexual content', 'Nudity': 'nudity',
  'Mature': 'mature', 'Gore': 'gore', 'Dating Sim': 'dating sim', 'Interactive Fiction': 'interactive fiction',
  'JRPG': 'JRPG', 'Turn-Based Combat': 'turn-based', 'Hidden Object': 'hidden object', 'Text-Based': 'text-based',
  'Wargame': 'wargame', 'Flight': 'flight sim', 'Puzzle': 'puzzle',
};

function robloxFit(tags, app) {
  let s = 0.5;
  const plus = new Set();
  const minus = new Set();
  for (const t of tags) {
    if (FIT_PLUS[t]) plus.add(FIT_PLUS[t]);
    if (FIT_MINUS[t]) minus.add(FIT_MINUS[t]);
  }
  const cats = app?.categories || [];
  const multi = cats.some((c) => /multi-player|co-op|pvp/i.test(c)) || plus.has('co-op') || plus.has('multiplayer');
  if (!multi && (tags.includes('Singleplayer') || cats.includes('Single-player'))) minus.add('single-player only');
  s += Math.min(plus.size, 5) * 0.08 - Math.min(minus.size, 4) * 0.1;
  const d = app?.descriptors || [];
  if ((app?.requiredAge || 0) >= 17 || d.includes(3) || d.includes(4) || d.includes(1)) {
    s -= 0.25;
    minus.add('mature rating');
  }
  return { score: Math.max(0, Math.min(1, s)), plus: [...plus], minus: [...minus] };
}

// ---------- main ----------
async function main() {
  fs.mkdirSync(path.join(OUT, 'history'), { recursive: true });
  const now = Date.now();
  const cutoff = now - DAYS * 86400e3;

  log(`Steam: gathering games released in the last ${DAYS} days...`);
  const [popular, newest, top, mostPlayed] = await Promise.all([
    steamSearch('filter=popularnew', 8),
    steamSearch('filter=popularnew&sort_by=Released_DESC', 6),
    steamSearch('filter=topsellers', 3),
    steamMostPlayed(),
  ]);
  const pool = new Map();
  for (const g of [...popular, ...newest, ...top]) {
    if (!pool.has(g.appid)) pool.set(g.appid, g);
  }
  // most-played chart gives appids only; look up release dates (cached for a week)
  await mapLimit([...mostPlayed.keys()].filter((id) => !pool.has(id)), 4, async (id) => {
    const d = await steamAppDetails(id);
    if (d) pool.set(id, { appid: id, name: d.name, released: d.released });
  });

  let recent = [...pool.values()].filter((g) => {
    const t = parseDate(g.released);
    return !Number.isNaN(t) && t >= cutoff && t <= now + 86400e3;
  });
  log(`  ${pool.size} Steam games pooled, ${recent.length} released in window. Checking live player counts...`);

  await mapLimit(recent, 8, async (g) => {
    g.players = await steamPlayers(g.appid);
    // Steam's live count sometimes reads 0 for a busy game: retry, then use today's chart peak
    if (!g.players) { await sleep(1000); g.players = await steamPlayers(g.appid); }
    if (!g.players && mostPlayed.get(g.appid)) {
      g.players = mostPlayed.get(g.appid);
      g.playersIsPeak = true;
    }
  });
  recent = recent.filter((g) => g.players >= MIN_PLAYERS).sort((a, b) => b.players - a.players).slice(0, LIMIT);
  log(`  ${recent.length} hot games (>= ${MIN_PLAYERS} players now). Fetching details + tags...`);

  for (const g of recent) {
    g.app = await steamAppDetails(g.appid);
    g.tags = await steamTags(g.appid);
    if (!g.tags.length && g.app) g.tags = [...g.app.genres, ...g.app.categories].slice(0, 12);
  }

  log('Roblox: searching for copies...');
  for (const g of recent) {
    const core = coreTitle(g.name);
    const ct = coreTokens(g.name);
    const results = await robloxSearch(core);
    const scored = results.map((r) => ({ ...r, match: matchStrength(ct, r.name) }));
    const copies = scored.filter((r) => r.match >= (ct.length >= 3 ? 0.67 : 1))
      .sort((a, b) => b.players - a.players || b.up - a.up);
    const neighbours = scored.filter((r) => !copies.includes(r)).sort((a, b) => b.players - a.players);
    const bestCopy = copies[0];
    let verdict = 'OPEN';
    if (bestCopy) verdict = bestCopy.players >= 500 ? 'TAKEN' : 'WEAK';
    const fit = robloxFit(g.tags, g.app);
    const heat = Math.min(1, Math.log10(g.players + 1) / Math.log10(500000));
    // gap: 1 = nobody has made it; shrinks as the best copy's live player count grows
    const gap = verdict === 'OPEN' ? 1
      : verdict === 'WEAK' ? 0.9 - 0.4 * Math.min(1, Math.log10(bestCopy.players + 1) / Math.log10(500))
        : 0.15;
    const score = Math.round(100 * (0.5 * heat + 0.3 * gap + 0.2 * fit.score));
    // one-word titles ("HOOD", "CRACK") match lots of unrelated Roblox games
    const generic = ct.length === 1 && copies.length > 0;
    Object.assign(g, {
      query: core, coreTokens: ct, verdict, generic, gap, copies: copies.slice(0, 5), copyCount: copies.length,
      nearby: neighbours.slice(0, 3), fit, heat, score,
      daysOld: Math.max(0, Math.round((now - parseDate(g.released)) / 86400e3)),
      url: `https://store.steampowered.com/app/${g.appid}`,
    });
    log(`  ${verdict.padEnd(5)} ${g.name}  (${copies.length} copies, best ${bestCopy ? fmt(bestCopy.players) + ' playing' : '-'})`);
  }

  recent.sort((a, b) => b.score - a.score);
  const result = {
    generatedAt: new Date(now).toISOString(), days: DAYS, minPlayers: MIN_PLAYERS,
    pooled: pool.size, games: recent.map(({ app, ...g }) => ({
      ...g, header: app?.header, short: app?.short, price: app?.price, requiredAge: app?.requiredAge,
    })),
  };
  fs.writeFileSync(path.join(OUT, 'results.json'), JSON.stringify(result, null, 2));
  fs.writeFileSync(path.join(OUT, 'history', new Date(now).toISOString().slice(0, 10) + '.json'),
    JSON.stringify(result, null, 2));
  fs.writeFileSync(path.join(OUT, 'report.html'), renderReport(result));
  fs.writeFileSync(CACHE_FILE, JSON.stringify(cache));

  console.log('\nScore  Verdict  Steam now   Copies  Game');
  for (const g of result.games) {
    console.log(`${String(g.score).padStart(5)}  ${g.verdict.padEnd(7)}  ${fmt(g.players).padStart(9)}  ` +
      `${String(g.copyCount).padStart(6)}  ${g.name}`);
  }
  console.log(`\nReport: ${path.join(OUT, 'report.html')}`);
}

// ---------- report ----------
function renderReport(r) {
  const counts = { OPEN: 0, WEAK: 0, TAKEN: 0 };
  for (const g of r.games) counts[g.verdict]++;
  const when = new Date(r.generatedAt).toLocaleString('en-US', { dateStyle: 'medium', timeStyle: 'short' });
  const verdictText = {
    OPEN: 'No Roblox copy found',
    WEAK: 'Copies exist, few players',
    TAKEN: 'Copy already popular',
  };
  const rows = r.games.map((g, i) => {
    const copies = g.copies.length
      ? g.copies.slice(0, 3).map((c) => `<li><a href="${esc(c.url)}">${esc(c.name)}</a>
          <span class="muted">${fmt(c.players)} playing · ${fmt(c.up)} likes</span></li>`).join('')
      : '<li class="muted">None found for “' + esc(g.query) + '”</li>';
    const more = g.copyCount > 3 ? `<li class="muted">+${g.copyCount - 3} more</li>` : '';
    const near = g.nearby[0]
      ? `<a href="${esc(g.nearby[0].url)}">${esc(g.nearby[0].name)}</a><br><span class="muted">${fmt(g.nearby[0].players)} playing</span>`
      : '<span class="muted">–</span>';
    const fitBits = [
      ...g.fit.plus.map((p) => `<span class="chip plus">${esc(p)}</span>`),
      ...g.fit.minus.map((m) => `<span class="chip minus">${esc(m)}</span>`),
    ].join('');
    return `<tr data-v="${g.verdict}">
      <td class="num rank">${i + 1}</td>
      <td><div class="game">
        ${g.header ? `<img src="${esc(g.header)}" alt="" loading="lazy" onerror="this.remove()">` : ''}
        <div><a class="title" href="${esc(g.url)}">${esc(g.name)}</a>
        <div class="muted">${esc(g.released)} · ${g.daysOld === 0 ? 'today' : g.daysOld + 'd ago'}${g.price ? ' · ' + esc(g.price) : ''}</div>
        <div class="tags">${esc(g.tags.slice(0, 6).join(' · '))}</div></div>
      </div></td>
      <td class="num"><strong>${fmt(g.players)}</strong>${g.playersIsPeak ? '<div class="muted">today’s peak</div>' : ''}</td>
      <td><span class="pill ${g.verdict}">${verdictText[g.verdict]}</span>${g.generic
        ? '<div class="warn">One-word title: these may be unrelated games</div>' : ''}<ul class="copies">${copies}${more}</ul></td>
      <td class="near">${near}</td>
      <td class="fit"><div class="bar"><i style="width:${Math.round(g.fit.score * 100)}%"></i></div>${fitBits}</td>
      <td class="num"><span class="score">${g.score}</span></td>
    </tr>`;
  }).join('\n');

  return `<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Steam → Roblox gap report</title>
<style>
:root{--bg:#f7f7f5;--card:#fff;--fg:#1d1d1b;--muted:#6b6b66;--line:#e4e4df;--accent:#2f6fde;
  --open:#1f8a4c;--open-bg:#e3f4ea;--weak:#9a6a00;--weak-bg:#fbf0d6;--taken:#b23a3a;--taken-bg:#f8e2e2}
@media (prefers-color-scheme:dark){:root{--bg:#161615;--card:#1f1f1d;--fg:#ececea;--muted:#9a9a94;--line:#2f2f2c;
  --accent:#7aa7ff;--open:#6fd39a;--open-bg:#183526;--weak:#f0c25a;--weak-bg:#3a2f12;--taken:#f08a8a;--taken-bg:#3d1c1c}}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--fg);
  font:14px/1.45 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif}
main{max-width:1280px;margin:0 auto;padding:32px 24px 64px}
h1{font-size:24px;margin:0 0 4px}a{color:var(--accent);text-decoration:none}a:hover{text-decoration:underline}
.muted{color:var(--muted);font-size:12.5px}.sub{color:var(--muted);margin:0 0 24px}
.stats{display:flex;gap:12px;flex-wrap:wrap;margin-bottom:20px}
.stat{background:var(--card);border:1px solid var(--line);border-radius:10px;padding:12px 16px;min-width:150px;
  cursor:pointer;text-align:left;color:inherit;font:inherit}
.stat b{display:block;font-size:22px;font-variant-numeric:tabular-nums}.stat.on{outline:2px solid var(--accent)}
.wrap{background:var(--card);border:1px solid var(--line);border-radius:12px;overflow-x:auto}
table{border-collapse:collapse;width:100%;min-width:1050px}
th{font-size:11.5px;text-transform:uppercase;letter-spacing:.04em;color:var(--muted);text-align:left;
  padding:10px 12px;border-bottom:1px solid var(--line);font-weight:600}
td{padding:12px;border-bottom:1px solid var(--line);vertical-align:top}tr:last-child td{border-bottom:0}
.num{text-align:right;font-variant-numeric:tabular-nums;white-space:nowrap}th.num{text-align:right}
.rank{color:var(--muted)}.game{display:flex;gap:12px;min-width:300px}
.game img{width:120px;height:56px;object-fit:cover;border-radius:6px;flex:none}
.title{font-weight:600}.tags{font-size:12px;color:var(--muted);margin-top:2px}
.pill{display:inline-block;font-size:12px;font-weight:600;padding:2px 8px;border-radius:999px;white-space:nowrap}
.pill.OPEN{color:var(--open);background:var(--open-bg)}.pill.WEAK{color:var(--weak);background:var(--weak-bg)}
.pill.TAKEN{color:var(--taken);background:var(--taken-bg)}
.copies{list-style:none;margin:6px 0 0;padding:0;max-width:300px}.copies li{margin-bottom:4px}
.copies li .muted{display:block}.near{max-width:180px}
.fit{min-width:170px;max-width:220px}.bar{height:6px;background:var(--line);border-radius:3px;margin:6px 0 8px}
.bar i{display:block;height:100%;background:var(--accent);border-radius:3px}
.chip{display:inline-block;font-size:11.5px;padding:1px 6px;border-radius:4px;margin:0 4px 4px 0}
.chip.plus{background:var(--open-bg);color:var(--open)}.chip.minus{background:var(--taken-bg);color:var(--taken)}
.score{font-size:20px;font-weight:700}.warn{font-size:12px;color:var(--weak);margin-top:4px}
.notes{margin-top:24px;color:var(--muted);font-size:13px;max-width:820px}.notes li{margin-bottom:4px}
</style></head><body><main>
<h1>Steam → Roblox gap report</h1>
<p class="sub">${esc(when)} · Steam games released in the last ${r.days} days with ≥ ${fmt(r.minPlayers)} players right now (${fmt(r.pooled)} pooled) · ranked by opportunity score</p>
<div class="stats">
  <button class="stat on" data-f="ALL"><b>${r.games.length}</b>Hot new Steam games</button>
  <button class="stat" data-f="OPEN"><b style="color:var(--open)">${counts.OPEN}</b>No Roblox copy</button>
  <button class="stat" data-f="WEAK"><b style="color:var(--weak)">${counts.WEAK}</b>Copies, few players</button>
  <button class="stat" data-f="TAKEN"><b style="color:var(--taken)">${counts.TAKEN}</b>Copy already popular</button>
</div>
<div class="wrap"><table>
<thead><tr><th class="num">#</th><th>Steam game</th><th class="num">Steam players now</th>
<th>Roblox copies (by name)</th><th>Biggest similar Roblox game</th><th>Roblox audience fit</th><th class="num">Score</th></tr></thead>
<tbody>${rows}</tbody></table></div>
<ul class="notes">
<li><b>Score</b> = 50% Steam heat (live players, log scale) + 30% Roblox gap (no copy, or how few people play the copies) + 20% Roblox audience fit (from Steam tags and age rating).</li>
<li><b>Copies</b> are Roblox games whose name contains the Steam title. “Taken” means a copy has 500+ players right now. Short or generic titles can match unrelated games, so check the names.</li>
<li><b>Biggest similar Roblox game</b> is the most-played non-copy in the same search. It shows how crowded that space already is.</li>
<li>Build an original take on the mechanic, not a clone: new name, art and characters. Copying a game's name or assets gets Roblox experiences taken down.</li>
</ul>
</main>
<script>
document.querySelectorAll('.stat').forEach(b=>b.addEventListener('click',()=>{
  document.querySelectorAll('.stat').forEach(x=>x.classList.toggle('on',x===b));
  const f=b.dataset.f;document.querySelectorAll('tbody tr').forEach(tr=>{
    tr.style.display=f==='ALL'||tr.dataset.v===f?'':'none'});}));
</script>
</body></html>`;
}

main().catch((e) => { console.error(e); process.exit(1); });
