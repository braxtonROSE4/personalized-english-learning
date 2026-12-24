// Shared example library. A phone asks for example sentences by word, interest and
// level. Sentences already in the library are returned with no model call. Missing
// ones are written by the model here, reviewed, stored, and served to everyone after.
// The server never receives the learner's profile, notes or answers.
import prompts from "./prompts.json" with { type: "json" };

const headers = { "Cache-Control": "private, no-store", "X-Content-Type-Options": "nosniff" };
const json = (body, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...headers, "Content-Type": "application/json; charset=utf-8" } });
const empty = status => new Response(null, { status, headers });

const BANDS = { A1: 1, A2: 1, B1: 2, B2: 2, C1: 3, C2: 3 };
const LEVELS = { 1: "A1-A2", 2: "B1-B2", 3: "C1-C2" };
// Two words wider than the prompt asks for, so a good sentence is not lost to a count.
const WORDS = { 1: [4, 16], 2: [6, 27], 3: [10, 32] };
const MAX_WORDS = 30;
// A meaning can cost four model calls, and the free plan allows 50 outgoing calls per request,
// database queries included. Six meanings leave room for a retry.
const MAX_FILL = 6;
const FIRST_FILL = 4;   // when the interest is new and has to be looked up first
const CALLS_PER_CELL = 4;
const REPORTS_PER_DAY = 20;
const bandOf = level => (typeof level === "string" && Object.hasOwn(BANDS, level) ? BANDS[level] : undefined);

export const norm = text => String(text).normalize("NFKC").trim().toLowerCase().replace(/\s+/g, " ");
const cjk = text => /[\u3400-\u9fff]/.test(text);
const escape = text => text.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
// Compiled once per cell. The free plan allows 10 ms of CPU per request, and building a
// pattern for every sentence and every avoided name used most of it.
const pattern = phrases => new RegExp(`(?<![a-z])(?:${phrases.map(p => escape(norm(p))).join("|")})(?![a-z])`, "i");
export const has = (sentence, phrase) => pattern([phrase]).test(norm(sentence));
const marks = n => Array.from({ length: n }, (_, i) => `?${i + 1}`).join(",");

async function sha(text) {
  const hash = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return Array.from(new Uint8Array(hash), b => b.toString(16).padStart(2, "0")).join("");
}

async function ask(env, meter, system, payload, temperature, maxTokens) {
  let last;
  for (let attempt = 0; attempt < 2; attempt++) {
    try {
      const response = await fetch(env.MODEL_URL || "https://api.deepseek.com/chat/completions", {
        method: "POST",
        headers: { Authorization: `Bearer ${env.DEEPSEEK_KEY}`, "Content-Type": "application/json" },
        body: JSON.stringify({
          model: prompts.model,
          thinking: { type: "disabled" },
          temperature,
          max_tokens: maxTokens,
          response_format: { type: "json_object" },
          messages: [
            { role: "system", content: system },
            { role: "user", content: JSON.stringify(payload) },
          ],
        }),
        signal: AbortSignal.timeout(90000),
      });
      meter.calls++;
      if (!response.ok) throw new Error(`model ${response.status}`);
      const data = await response.json();
      const usage = data.usage ?? {};
      meter.hit += usage.prompt_cache_hit_tokens ?? 0;
      meter.miss += usage.prompt_cache_miss_tokens ?? usage.prompt_tokens ?? 0;
      meter.out += usage.completion_tokens ?? 0;
      if (data.choices?.[0]?.finish_reason === "length") throw new Error("model answer cut off");
      return JSON.parse(data.choices[0].message.content);
    } catch (error) {
      // A parser message can quote the answer, which may hold a learner's sentence. Keep it out of the logs.
      last = /^model /.test(error?.message ?? "") ? error : new Error(`model call failed (${error?.name ?? "error"})`);
    }
  }
  throw last;
}

// Checks a program can do. The review call only sees sentences that pass these.
export function screen(sentences, sense, avoid, band, dropped = {}) {
  const seen = new Set();
  const [low, high] = WORDS[band];
  const drop = why => { dropped[why] = (dropped[why] ?? 0) + 1; return false; };
  const headword = pattern([sense.headword]);
  const names = avoid.length ? pattern(avoid) : null;
  return (Array.isArray(sentences) ? sentences : []).filter(row => {
    if (!row || typeof row.en !== "string" || typeof row.zh !== "string") return drop("shape");
    const en = row.en.trim(), zh = row.zh.trim();
    const count = en.split(/\s+/).length;
    const flat = norm(en);
    const key = flat.replace(/[^a-z0-9]/g, "");
    if (en.length > 300 || zh.length > 200 || count < low || count > high) return drop("length");
    if (!cjk(zh) || cjk(en)) return drop("translation");
    if (!headword.test(flat)) return drop("headword");
    if (seen.has(key)) return drop("repeat");
    if (names?.test(flat)) return drop("name");
    seen.add(key);
    row.en = en;
    row.zh = zh;
    return true;
  });
}

function relatedOf(draft, sense) {
  return (Array.isArray(draft.related) ? draft.related : [])
    .filter(r => r && [r.term, r.zh, r.en].every(v => typeof v === "string" && v.trim()) && r.term.length <= 80
      && r.zh.length <= 120 && r.en.length <= 300 && cjk(r.zh) && norm(r.term) !== norm(sense.headword) && has(r.en, r.term))
    .slice(0, 2)
    .map(r => ({ term: r.term.trim(), zh: r.zh.trim(), en: r.en.trim() }));
}

// Writes one cell: draft, program checks, review. `object` is null for ordinary life.
async function compose(env, meter, sense, object, band, count) {
  const word = { word: sense.headword, pos: sense.pos, sense_zh: sense.zh, sense_en: sense.en };
  const draft = await ask(env, meter, object ? prompts.generate : prompts.generate_general,
    object ? { object: object.name, about: object.about, avoid: object.avoid, ...word, level: LEVELS[band], count }
      : { ...word, level: LEVELS[band], count },
    0.7, 400 + 120 * count);
  const fit = object ? draft.fit : "natural";
  if (!["natural", "stretched", "none"].includes(fit)) throw new Error("model gave no fit");
  const written = Array.isArray(draft.sentences) ? draft.sentences.length : 0;
  const dropped = {};
  let rows = fit === "none" ? [] : screen(draft.sentences, sense, object?.avoid ?? [], band, dropped).slice(0, count);
  if (rows.length) {
    const verdict = await ask(env, meter, prompts.judge,
      { object: object?.name ?? "", about: object?.about ?? "", ...word, sentences: rows.map(r => r.en) },
      0, 200 + 70 * rows.length);
    const marksByIndex = new Map((Array.isArray(verdict.rows) ? verdict.rows : []).map(v => [v?.i, v]));
    // A loose link to the object only earns a place when nothing sounds constructed.
    const floor = fit === "stretched" ? 5 : 4;
    const drop = why => { dropped[why] = (dropped[why] ?? 0) + 1; return false; };
    rows = rows.filter((row, i) => {
      const v = marksByIndex.get(i);
      row.score = v?.natural;
      if (!v || !Number.isInteger(v.natural) || v.natural > 5) return drop("unreviewed");
      if (v.sense_ok !== true) return drop("meaning");
      if (v.object_ok !== true) return drop("detail");
      if (v.dated !== false) return drop("dated");
      return v.natural >= floor || drop("stiff");
    });
  }
  return {
    fit, written, rows, dropped,
    reason: typeof draft.reason === "string" ? draft.reason.slice(0, 200) : "",
    related: rows.length ? relatedOf(draft, sense) : [],
  };
}

// Looks up a public English name. What the learner typed is never sent here.
async function wikidata(name) {
  try {
    const url = new URL("https://www.wikidata.org/w/api.php");
    url.search = new URLSearchParams({
      action: "wbsearchentities", search: name, language: "en", uselang: "en", format: "json", limit: "7", origin: "*",
    }).toString();
    const response = await fetch(url, {
      headers: { "User-Agent": "english-practice-example-library/1.0" }, signal: AbortSignal.timeout(8000),
    });
    if (!response.ok) return [];
    const data = await response.json();
    return (data.search ?? []).map(e => ({ id: e.id, label: e.label ?? "", description: e.description ?? "" }));
  } catch {
    // Without an entity the object is matched by its English name.
    return [];
  }
}

// Maps what the learner typed to a shared object. Only a hash of the text is stored.
async function resolve(env, meter, text, allowed) {
  const key = await sha(norm(text));
  const known = await env.DB.prepare(
    "SELECT a.object_id AS id, o.name, o.about, o.avoid FROM aliases a LEFT JOIN objects o ON o.id = a.object_id WHERE a.key = ?1"
  ).bind(key).first();
  const shape = row => ({ id: row.id, name: row.name, about: row.about, avoid: JSON.parse(row.avoid) });
  if (known) return known.id > 0 ? shape(known) : { id: known.id === -1 ? -1 : null };
  if (!allowed) throw new Error("budget");
  const answer = await ask(env, meter, prompts.resolve, { text }, 0, 700);
  const now = new Date().toISOString();
  const remember = id =>
    env.DB.prepare("INSERT OR IGNORE INTO aliases (key, object_id, created_at) VALUES (?1, ?2, ?3)").bind(key, id, now).run();
  const name = typeof answer.name === "string" ? answer.name.trim().slice(0, 120) : "";
  if (answer.kind !== "public" || !name) {
    const id = answer.kind === "blocked" ? -1 : null;
    await remember(id);
    return { id };
  }
  // Entities whose label is exactly this name. One that already has an object wins, so every
  // spelling of one thing lands on the same object.
  const entities = (await wikidata(name)).filter(e => norm(e.label) === norm(name)).map(e => e.id).slice(0, 5);
  const entity = entities[0] ?? null;
  const fields = "SELECT id, name, about, avoid, wikidata FROM objects";
  const find = async () =>
    (entities.length && await env.DB.prepare(`${fields} WHERE wikidata IN (${marks(entities.length)}) ORDER BY id LIMIT 1`).bind(...entities).first())
    // A name alone only matches when one side has no entity, so two things that share a name stay apart.
    || await env.DB.prepare(`${fields} WHERE lower(name) = lower(?1) AND (wikidata IS NULL OR ?2 IS NULL) ORDER BY id LIMIT 1`).bind(name, entity).first();
  let object = await find();
  if (!object) {
    const avoid = (Array.isArray(answer.avoid) ? answer.avoid : [])
      .filter(v => typeof v === "string" && v.trim().length >= 3 && v.length <= 60
        && !norm(name).includes(norm(v)) && !norm(v).includes(norm(name)))
      .slice(0, 30).map(v => v.trim());
    const about = typeof answer.about === "string" ? answer.about.trim().slice(0, 200) : "";
    try {
      await env.DB.prepare("INSERT INTO objects (name, about, wikidata, avoid, created_at) VALUES (?1, ?2, ?3, ?4, ?5)")
        .bind(name, about, entity, JSON.stringify(avoid), now).run();
    } catch {
      // Another request created the same object first.
    }
    object = await find();
    if (!object) throw new Error("object was not saved");
  }
  if (entity && !object.wikidata) {
    try {
      await env.DB.prepare("UPDATE objects SET wikidata = ?1 WHERE id = ?2 AND wikidata IS NULL").bind(entity, object.id).run();
    } catch {
      // Another object already holds this entity.
    }
  }
  await remember(object.id);
  return shape(object);
}

// One row per cell holds its sentences, so a phone's request reads a handful of rows.
async function library(env, words, objectId, band) {
  const cells = new Map();
  if (!words.length) return cells;
  const a = words.length + 1, b = words.length + 2;
  const rows = (await env.DB.prepare(
    `SELECT word, rank, object_id, fit, related, examples, retired FROM cells
     WHERE band = ?${a} AND object_id IN (?${b}, 0) AND word IN (${marks(words.length)})`
  ).bind(...words, band, objectId).all()).results;
  for (const row of rows) {
    const retired = new Set(JSON.parse(row.retired));
    cells.set(`${row.word}#${row.rank}:${row.object_id}`, {
      fit: row.fit,
      related: JSON.parse(row.related),
      examples: JSON.parse(row.examples).filter(e => !retired.has(e.n))
        .map(e => ({ id: `${row.rank}:${row.object_id}:${band}:${e.n}:${row.word}`, en: e.en, zh: e.zh, general: row.object_id === 0 })),
    });
  }
  return cells;
}

// Which cell answers this meaning, or which cell still has to be written.
// Fewer than ENOUGH sentences set in the object are topped up with ordinary ones.
const ENOUGH = 3;
function plan(sense, objectId, cells) {
  const own = objectId > 0 ? cells.get(`${sense.key}:${objectId}`) : null;
  if (objectId > 0 && !own) return { need: "object" };
  const mine = own?.examples ?? [];
  if (mine.length >= ENOUGH) return { source: "object", examples: mine, related: own.related };
  const general = cells.get(`${sense.key}:0`);
  if (!general) return { need: "general" };
  return {
    source: mine.length ? "mixed" : "general",
    examples: [...mine, ...general.examples],
    related: mine.length ? own.related : general.related,
  };
}

// A cell another request wrote first keeps its own sentences.
async function store(env, made, band) {
  if (!made.length) return;
  const cells = made.map(c => ({
    w: c.sense.word, r: c.sense.rank, o: c.objectId, fit: c.fit, reason: c.reason,
    related: JSON.stringify(c.related), dropped: JSON.stringify(c.dropped), written: c.written, kept: c.rows.length,
    examples: JSON.stringify(c.rows.map((row, n) => ({ n, en: row.en, zh: row.zh, score: row.score }))),
  }));
  await env.DB.prepare(
    `INSERT OR IGNORE INTO cells (word, rank, object_id, band, fit, reason, related, examples, written, kept, dropped, prompt, created_at)
     SELECT json_extract(value, '$.w'), json_extract(value, '$.r'), json_extract(value, '$.o'), ?2,
            json_extract(value, '$.fit'), json_extract(value, '$.reason'), json_extract(value, '$.related'),
            json_extract(value, '$.examples'), json_extract(value, '$.written'), json_extract(value, '$.kept'),
            json_extract(value, '$.dropped'), ?3, ?4
     FROM json_each(?1) WHERE true`
  ).bind(JSON.stringify(cells), band, prompts.version, new Date().toISOString()).run();
}

async function examples(request, env, ctx, device) {
  const started = Date.now();
  let body;
  try {
    body = await request.json();
  } catch {
    return json({ error: "body" }, 400);
  }
  const band = bandOf(body?.level ?? "B1");
  const interest = typeof body?.interest === "string" ? body.interest.trim() : "";
  const asked = Array.isArray(body?.words) ? body.words : null;
  if (!band || interest.length > 100 || !asked || !asked.length || asked.length > MAX_WORDS
    || !asked.every(w => w && typeof w.word === "string" && w.word.trim() && w.word.length <= 80)) {
    return json({ error: "request" }, 400);
  }
  const meter = { calls: 0, hit: 0, miss: 0, out: 0 };
  const day = new Date().toISOString().slice(0, 10);
  const perCell = Math.min(12, Math.max(3, Number(env.EXAMPLES_PER_CELL) || 12));
  let fillCap = Math.min(MAX_FILL, Math.max(0, Number.isInteger(body.fill) ? body.fill : MAX_FILL));

  const names = [...new Set(asked.map(w => norm(w.word)))];
  const [senseRows, spent] = await env.DB.batch([
    env.DB.prepare(
      `SELECT word, rank, headword, pos, zh, en FROM senses WHERE word IN (${marks(names.length)}) ORDER BY word, rank`
    ).bind(...names),
    env.DB.prepare("SELECT COALESCE(SUM(calls), 0) AS n FROM usage WHERE day = ?1 AND device = ?2").bind(day, device.digest),
  ]);
  // The daily allowance is counted in model calls, so lookups and failed drafts are charged too.
  const allowance = device.daily_cells * CALLS_PER_CELL - spent.results[0].n;

  let object = { id: 0 };
  if (interest) {
    try {
      object = await resolve(env, meter, interest, allowance > 0);
    } catch (error) {
      if (error.message === "budget") return json({ error: "budget" }, 429);
      console.error("resolve", error.message);
      return json({ error: "interest" }, 503);
    }
    if (meter.calls) fillCap = Math.min(fillCap, FIRST_FILL);
  }
  // A private interest is written for this device only. An unsuitable one gets ordinary sentences.
  const personal = object.id === null;
  const objectId = object.id > 0 ? object.id : 0;

  const byWord = new Map();
  for (const row of senseRows.results) {
    row.key = `${row.word}#${row.rank}`;
    byWord.set(row.word, [...(byWord.get(row.word) ?? []), row]);
  }
  // A learner's own card can give a built-in word another meaning. It is answered from the
  // card's definition, for this device only.
  for (const w of asked) {
    if (w.custom === true && [w.zh, w.en].some(v => typeof v === "string" && v.trim())) byWord.delete(norm(w.word));
  }
  let budget = Math.max(0, Math.min(fillCap, Math.floor(allowance / CALLS_PER_CELL)));

  const known = personal ? [] : names.filter(n => byWord.has(n));
  let cells = await library(env, known, objectId, band);
  const made = [], own = new Map();
  let pending = 0, privateCells = 0, served = 0;
  const jobs = [];
  for (const name of names) {
    const w = asked.find(a => norm(a.word) === name);
    const senses = byWord.get(name);
    if (senses && !personal) {
      for (const sense of senses) {
        const first = plan(sense, objectId, cells);
        if (!first.need) { served++; continue; }
        if (budget <= 0) { pending++; continue; }
        budget--;
        jobs.push((async () => {
          try {
            let need = first.need;
            if (need === "object") {
              const cell = await compose(env, meter, sense, object, band, perCell);
              made.push({ sense, objectId, ...cell });
              need = cell.rows.length >= ENOUGH || cells.has(`${sense.key}:0`) ? null : "general";
            }
            if (need === "general") {
              let cell = await compose(env, meter, sense, null, band, perCell);
              // An empty ordinary cell would leave this meaning without sentences for everyone.
              if (!cell.rows.length) cell = await compose(env, meter, sense, null, band, perCell);
              made.push({ sense, objectId: 0, ...cell });
            }
          } catch (error) {
            console.error("compose", error.message);
          }
        })());
      }
      continue;
    }
    // A word outside the built-in cards, or a private interest: written for this device, not stored.
    const zh = typeof w.zh === "string" ? w.zh.trim().slice(0, 240) : "";
    const en = typeof w.en === "string" ? w.en.trim().slice(0, 240) : "";
    const pos = typeof w.pos === "string" ? w.pos.slice(0, 12) : "";
    const meanings = senses ?? (zh || en ? [{ key: `${name}#0`, rank: 0, headword: w.word.trim(), pos, zh, en }] : []);
    for (const sense of meanings) {
      if (budget <= 0) { pending++; continue; }
      budget--;
      jobs.push((async () => {
        try {
          const scene = personal ? { name: interest, about: "", avoid: [] } : (objectId ? object : null);
          let cell = await compose(env, meter, sense, scene, band, 5);
          if (scene && cell.rows.length < ENOUGH) {
            // Too few sentences fit the interest: add ordinary ones, as the shared cells do.
            const plain = await compose(env, meter, sense, null, band, 5);
            cell = {
              ...cell, rows: [...cell.rows, ...plain.rows.map(r => ({ ...r, general: true }))],
              related: cell.rows.length ? cell.related : plain.related,
            };
          }
          own.set(sense.key, { sense, ...cell });
          privateCells++;
        } catch (error) {
          console.error("compose", error.message);
        }
      })());
    }
  }
  await Promise.all(jobs);
  if (made.length) {
    try {
      await store(env, made, band);
      cells = await library(env, known, objectId, band);
    } catch (error) {
      // The calls are still charged below; the meanings stay pending and are written again later.
      console.error("store", error.message);
      made.length = 0;
    }
  }

  const words = asked.map(w => {
    const name = norm(w.word);
    const senses = byWord.get(name);
    const out = { word: w.word, status: "ready", senses: [] };
    const describe = s => ({ rank: s.rank, pos: s.pos, zh: s.zh, en: s.en });
    if (senses && !personal) {
      for (const sense of senses) {
        const p = plan(sense, objectId, cells);
        if (p.need) { out.status = "pending"; continue; }
        const fit = objectId ? cells.get(`${sense.key}:${objectId}`)?.fit ?? "" : "";
        out.senses.push({ ...describe(sense), source: p.source, fit, examples: p.examples, related: p.related });
      }
      return out;
    }
    const mine = senses ? senses.map(s => s.key) : [`${name}#0`];
    const hasMeaning = senses || (typeof w.zh === "string" && w.zh.trim()) || (typeof w.en === "string" && w.en.trim());
    if (!hasMeaning) { out.status = "unknown"; return out; }
    for (const key of mine) {
      const cell = own.get(key);
      if (!cell) { out.status = "pending"; continue; }
      out.senses.push({
        ...describe(cell.sense), source: "private", fit: cell.fit,
        examples: cell.rows.map(r => ({ id: null, en: r.en, zh: r.zh, general: Boolean(r.general) })), related: cell.related,
      });
    }
    return out;
  });

  const generated = made.length;
  ctx.waitUntil(env.DB.prepare(
    `INSERT INTO usage (day, device, object_id, band, requests, senses, served, generated, private, pending, calls,
                        tokens_hit, tokens_miss, tokens_out, ms)
     VALUES (?1, ?2, ?3, ?4, 1, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14)
     ON CONFLICT (day, device, object_id, band) DO UPDATE SET
       requests = requests + 1, senses = senses + excluded.senses, served = served + excluded.served,
       generated = generated + excluded.generated, private = private + excluded.private, pending = pending + excluded.pending,
       calls = calls + excluded.calls, tokens_hit = tokens_hit + excluded.tokens_hit,
       tokens_miss = tokens_miss + excluded.tokens_miss, tokens_out = tokens_out + excluded.tokens_out, ms = ms + excluded.ms`
  ).bind(day, device.digest, personal ? -2 : objectId, band, served + pending + jobs.length, served, generated, privateCells,
    pending, meter.calls, meter.hit, meter.miss, meter.out, Date.now() - started).run());

  return json({
    object: objectId ? { id: object.id, name: object.name } : null,
    private: personal,
    band, words, pending, generated, calls: meter.calls,
  });
}

// The study note for one meaning of a word. The note, the ordinary sentences and the
// translations of a built-in card's own sentences are each written once and shared.
async function lesson(request, env, ctx, device) {
  const started = Date.now();
  let body;
  try {
    body = await request.json();
  } catch {
    return json({ error: "body" }, 400);
  }
  const band = bandOf(body?.level ?? "B1");
  const text = v => (typeof v === "string" ? v.trim() : "");
  const headword = text(body?.word), name = norm(headword);
  const given = Array.isArray(body?.lines) ? body.lines : [];
  if (!band || !headword || headword.length > 80 || given.length > 3
    || !given.every(l => typeof l === "string" && l.trim() && l.length <= 360)) return json({ error: "request" }, 400);
  const sentences = [...new Set(given.map(l => l.trim()))];
  const meter = { calls: 0, hit: 0, miss: 0, out: 0 };
  const day = new Date().toISOString().slice(0, 10);
  const now = new Date().toISOString();

  const keys = await Promise.all(sentences.map(l => sha(`${name}\n${norm(l)}`)));
  const [senseRows, spent, lineRows] = await env.DB.batch([
    env.DB.prepare("SELECT word, rank, headword, pos, zh, en FROM senses WHERE word = ?1 ORDER BY rank").bind(name),
    env.DB.prepare("SELECT COALESCE(SUM(calls), 0) AS n FROM usage WHERE day = ?1 AND device = ?2").bind(day, device.digest),
    env.DB.prepare(`SELECT key, rank, zh FROM lines WHERE key IN (${marks(Math.max(1, keys.length))})`).bind(...(keys.length ? keys : [""])),
  ]);
  // The card's own definition, for a word or a meaning the table does not list.
  const card = { word: name, rank: 0, headword, pos: text(body.pos).slice(0, 12), zh: text(body.zh).slice(0, 240), en: text(body.en).slice(0, 240) };
  const described = Boolean(card.zh || card.en);
  // A learner's own card keeps its own meaning even when the word is in the table.
  const builtIn = senseRows.results.length > 0 && !(body.custom === true && described);
  const senses = builtIn ? senseRows.results : [card];
  if (!builtIn && !described) return json({ status: "unknown" });
  const room = device.daily_cells * CALLS_PER_CELL - spent.results[0].n > 0;
  let generated = 0;

  // Which meaning each supplied sentence uses, and its translation.
  const known = new Map(lineRows.results.map(r => [r.key, r]));
  const missing = sentences.map((l, i) => ({ l, key: keys[i] })).filter(m => !known.has(m.key));
  if (missing.length && room) {
    try {
      const answer = await ask(env, meter, prompts.annotate, {
        word: headword, senses: senses.map(s => ({ number: s.rank, pos: s.pos, zh: s.zh, en: s.en })), sentences: missing.map(m => m.l),
      }, 0, 200 + 120 * missing.length);
      const fresh = [];
      for (const row of Array.isArray(answer.rows) ? answer.rows : []) {
        const target = missing[row?.i];
        const zh = text(row?.zh);
        if (!target || !cjk(zh) || zh.length > 240 || !(row.sense === 0 || senses.some(s => s.rank === row.sense))) continue;
        known.set(target.key, { key: target.key, rank: row.sense, zh });
        fresh.push({ k: target.key, r: row.sense, zh });
      }
      // Only sentences the phone marks as coming from a built-in card are kept.
      if (builtIn && body.share === true && fresh.length) {
        await env.DB.prepare(
          `INSERT OR IGNORE INTO lines (key, rank, zh, created_at)
           SELECT json_extract(value, '$.k'), json_extract(value, '$.r'), json_extract(value, '$.zh'), ?2 FROM json_each(?1) WHERE true`
        ).bind(JSON.stringify(fresh), now).run();
        generated += fresh.length;
      }
    } catch (error) {
      console.error("annotate", error.message);
    }
  }
  // The first sentence decides the meaning. A meaning outside the table is explained from the
  // card's own definition, for this device only.
  const picked = known.get(keys[0])?.rank;
  // Guessing the meaning of the learner's sentence would put a wrong note on the phone.
  if (sentences.length && senses.length > 1 && picked === undefined) {
    return json({ error: room ? "model" : "budget", detail: "meaning" }, room ? 503 : 429);
  }
  const sense = picked === 0 && described ? card : senses.find(s => s.rank === picked) ?? senses[0];
  sense.key = `${sense.word}#${sense.rank}`;
  const listed = builtIn && sense.rank > 0;

  const [noteRow, cells] = await Promise.all([
    listed ? env.DB.prepare("SELECT usage, caution, comparisons FROM lessons WHERE word = ?1 AND rank = ?2").bind(name, sense.rank).first() : null,
    listed ? library(env, [name], 0, band) : new Map(),
  ]);
  let note = noteRow && { usage: noteRow.usage, caution: noteRow.caution, comparisons: JSON.parse(noteRow.comparisons) };
  let lines = cells.get(`${sense.key}:0`)?.examples;
  if ((!note || !lines) && !room) return json({ error: "budget" }, 429);
  const jobs = [];
  let failure = "";
  if (!note) jobs.push((async () => {
    // The model sometimes inflects a compared term in its sentence. A second draft usually fixes it.
    for (let attempt = 0; attempt < 2 && !note; attempt++) {
      const draft = await ask(env, meter, prompts.explain,
        { word: sense.headword, pos: sense.pos, sense_zh: sense.zh, sense_en: sense.en }, attempt ? 0.7 : 0.3, 900);
      const usage = text(draft.usage), caution = text(draft.caution);
      // Three are asked for and the first two that pass are kept.
      const comparisons = relatedOf({ related: draft.comparisons }, sense);
      const why = !cjk(usage) || usage.length < 12 || usage.length > 120 ? "usage" : caution.length > 120 ? "caution"
        : comparisons.length !== 2 || norm(comparisons[0].term) === norm(comparisons[1].term) ? "comparisons" : "";
      if (why) failure = `note ${why}`;
      else note = { usage, caution: cjk(caution) ? caution : "", comparisons };
    }
    if (!note) throw new Error(failure);
    if (listed) {
      await env.DB.prepare(
        "INSERT OR IGNORE INTO lessons (word, rank, usage, caution, comparisons, prompt, created_at) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)"
      ).bind(name, sense.rank, note.usage, note.caution, JSON.stringify(note.comparisons), prompts.version, now).run();
      generated++;
    }
  })());
  if (!lines) jobs.push((async () => {
    const cell = await compose(env, meter, sense, null, band, listed ? 12 : 4);
    lines = cell.rows.map(r => ({ en: r.en, zh: r.zh }));
    if (listed) {
      await store(env, [{ sense, objectId: 0, ...cell }], band);
      generated++;
    }
  })());
  for (const result of await Promise.allSettled(jobs)) {
    if (result.status === "rejected") failure = String(result.reason?.message ?? result.reason).slice(0, 80);
  }
  ctx.waitUntil(env.DB.prepare(
    `INSERT INTO usage (day, device, object_id, band, requests, senses, served, generated, private, pending, calls,
                        tokens_hit, tokens_miss, tokens_out, ms)
     VALUES (?1, ?2, -3, ?3, 1, 1, ?4, ?5, ?6, 0, ?7, ?8, ?9, ?10, ?11)
     ON CONFLICT (day, device, object_id, band) DO UPDATE SET
       requests = requests + 1, senses = senses + 1, served = served + excluded.served,
       generated = generated + excluded.generated, private = private + excluded.private,
       calls = calls + excluded.calls, tokens_hit = tokens_hit + excluded.tokens_hit,
       tokens_miss = tokens_miss + excluded.tokens_miss, tokens_out = tokens_out + excluded.tokens_out, ms = ms + excluded.ms`
  ).bind(day, device.digest, band, meter.calls ? 0 : 1, generated, listed ? 0 : 1, meter.calls, meter.hit, meter.miss, meter.out,
    Date.now() - started).run());
  if (!note || !lines) return json({ error: "model", detail: failure }, 503);
  const asked = new Set(sentences.map(norm));
  return json({
    status: "ready",
    sense: { rank: sense.rank, pos: sense.pos, zh: sense.zh, en: sense.en },
    usage: note.usage, caution: note.caution, comparisons: note.comparisons,
    examples: lines.filter(e => !asked.has(norm(e.en))).slice(0, 8).map(e => ({ en: e.en, zh: e.zh })),
    originals: sentences.map((l, i) => ({ sentence: l, translation: known.get(keys[i])?.zh ?? "" })).filter(o => o.translation),
    calls: meter.calls,
  });
}

// Chinese for the dictionary senses and example sentences on a word's page. A unit the phone
// marks as shared (dictionary text, or a sentence printed on a built-in card) is kept for
// everyone; any other unit is translated for this request only.
const MAX_UNITS = 14;
const echo = value => String(value).split(/\s+/).filter(Boolean).join(" ");
const chinese = value => typeof value === "string" && value.trim().length >= 1 && value.trim().length <= 500
  && cjk(value) && !value.includes("http") && !value.includes("```");
async function translate(request, env, ctx, device) {
  const started = Date.now();
  let body;
  try {
    body = await request.json();
  } catch {
    return json({ error: "body" }, 400);
  }
  const units = Array.isArray(body?.units) ? body.units : null;
  const short = (v, n) => typeof v === "string" && v.length <= n;
  if (!units || !units.length || units.length > MAX_UNITS || !units.every(u => u && short(u.word, 80) && u.word.trim()
    && (u.kind === "sense" || u.kind === "sentence") && short(u.text, 600) && u.text.trim() && short(u.part ?? "", 20)
    && Array.isArray(u.context ?? []) && (u.context ?? []).length <= 4 && (u.context ?? []).every(x => short(x, 300)))) {
    return json({ error: "request" }, 400);
  }
  const meter = { calls: 0, hit: 0, miss: 0, out: 0 };
  const day = new Date().toISOString().slice(0, 10);
  const keys = await Promise.all(units.map(u => sha(JSON.stringify([u.word, u.kind, u.text, u.part ?? "", ...(u.context ?? [])]))));
  const [spent, stored] = await env.DB.batch([
    env.DB.prepare("SELECT COALESCE(SUM(calls), 0) AS n FROM usage WHERE day = ?1 AND device = ?2").bind(day, device.digest),
    env.DB.prepare(`SELECT key, zh FROM translations WHERE key IN (${marks(keys.length)})`).bind(...keys),
  ]);
  const known = new Map(stored.results.map(r => [r.key, r.zh]));
  const missing = units.map((u, i) => ({ u, i })).filter(m => !known.has(keys[m.i]));
  const served = units.length - missing.length;
  let generated = 0;
  if (missing.length && device.daily_cells * CALLS_PER_CELL - spent.results[0].n > 0) {
    try {
      const answer = await ask(env, meter, prompts.translate, {
        entries: missing.map((m, id) => ({
          id, word: m.u.word, kind: m.u.kind, source: echo(m.u.text), part: m.u.part ?? "",
          [m.u.kind === "sense" ? "examples" : "lessonTopicAndMeaning"]: m.u.context ?? [],
        })),
      }, 0.2, 400 + 200 * missing.length);
      const fresh = [];
      for (const row of Array.isArray(answer.translations) ? answer.translations : []) {
        const target = missing[row?.id];
        // The echoed source shows the row was not shifted onto another entry.
        if (!target || echo(row.source ?? "") !== echo(target.u.text) || !chinese(row.chinese) || known.has(keys[target.i])) continue;
        known.set(keys[target.i], row.chinese.trim());
        if (target.u.share === true) fresh.push({ k: keys[target.i], zh: row.chinese.trim() });
      }
      if (fresh.length) {
        await env.DB.prepare(
          `INSERT OR IGNORE INTO translations (key, zh, created_at)
           SELECT json_extract(value, '$.k'), json_extract(value, '$.zh'), ?2 FROM json_each(?1) WHERE true`
        ).bind(JSON.stringify(fresh), new Date().toISOString()).run();
        generated = fresh.length;
      }
    } catch (error) {
      console.error("translate", error.message);
    }
  }
  ctx.waitUntil(env.DB.prepare(
    `INSERT INTO usage (day, device, object_id, band, requests, senses, served, generated, private, pending, calls,
                        tokens_hit, tokens_miss, tokens_out, ms)
     VALUES (?1, ?2, -4, 0, 1, ?3, ?4, ?5, 0, 0, ?6, ?7, ?8, ?9, ?10)
     ON CONFLICT (day, device, object_id, band) DO UPDATE SET
       requests = requests + 1, senses = senses + excluded.senses, served = served + excluded.served,
       generated = generated + excluded.generated, calls = calls + excluded.calls, tokens_hit = tokens_hit + excluded.tokens_hit,
       tokens_miss = tokens_miss + excluded.tokens_miss, tokens_out = tokens_out + excluded.tokens_out, ms = ms + excluded.ms`
  ).bind(day, device.digest, units.length, served, generated, meter.calls, meter.hit, meter.miss, meter.out, Date.now() - started).run());
  return json({
    translations: units.map((_, i) => ({ i, zh: known.get(keys[i]) })).filter(r => r.zh),
    calls: meter.calls,
  });
}

// A learner marks a sentence as wrong. Enough distinct devices retire it for everyone.
async function report(request, env, device) {
  let body;
  try {
    body = await request.json();
  } catch {
    return json({ error: "body" }, 400);
  }
  const match = /^(\d+):(\d+):([123]):(\d+):(.{1,80})$/.exec(typeof body?.id === "string" ? body.id : "");
  if (!match) return json({ error: "request" }, 400);
  const [rank, objectId, band, n] = match.slice(1, 5).map(Number);
  const where = "word = ?1 AND rank = ?2 AND object_id = ?3 AND band = ?4";
  const cell = await env.DB.prepare(`SELECT examples, retired FROM cells WHERE ${where}`).bind(match[5], rank, objectId, band).first();
  if (!cell || !JSON.parse(cell.examples).some(e => e.n === n)) return empty(404);
  const limit = Math.max(1, Number(env.REPORT_LIMIT) || 2);
  const today = await env.DB.prepare("SELECT COUNT(*) AS n FROM reports WHERE device = ?1 AND created_at >= ?2")
    .bind(device.digest, new Date().toISOString().slice(0, 10)).first();
  if (today.n >= REPORTS_PER_DAY) return json({ error: "budget" }, 429);
  const [, count] = await env.DB.batch([
    env.DB.prepare(`INSERT OR IGNORE INTO reports (word, rank, object_id, band, n, device, created_at) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)`)
      .bind(match[5], rank, objectId, band, n, device.digest, new Date().toISOString()),
    env.DB.prepare(`SELECT COUNT(*) AS n FROM reports WHERE ${where} AND n = ?5`).bind(match[5], rank, objectId, band, n),
  ]);
  const reports = count.results[0].n;
  const retired = new Set(JSON.parse(cell.retired));
  if (reports >= limit && !retired.has(n)) {
    retired.add(n);
    await env.DB.prepare(`UPDATE cells SET retired = ?5 WHERE ${where}`).bind(match[5], rank, objectId, band, JSON.stringify([...retired])).run();
  }
  return json({ reports, live: !retired.has(n) });
}

async function stats(env) {
  const day = new Date().toISOString().slice(0, 10);
  const [counts, today] = await env.DB.batch([
    env.DB.prepare(
      `SELECT (SELECT COUNT(*) FROM senses) AS senses, (SELECT COUNT(*) FROM objects) AS objects,
              (SELECT COUNT(*) FROM cells) AS cells, (SELECT COALESCE(SUM(kept), 0) FROM cells) AS examples,
              (SELECT COUNT(*) FROM lessons) AS lessons, (SELECT COUNT(*) FROM lines) AS lines,
              (SELECT COUNT(*) FROM translations) AS translations`
    ),
    env.DB.prepare(
      `SELECT COALESCE(SUM(requests), 0) AS requests, COALESCE(SUM(senses), 0) AS senses, COALESCE(SUM(served), 0) AS served,
              COALESCE(SUM(generated), 0) AS generated, COALESCE(SUM(private), 0) AS private,
              COALESCE(SUM(calls), 0) AS calls, COALESCE(SUM(tokens_hit), 0) AS tokens_hit,
              COALESCE(SUM(tokens_miss), 0) AS tokens_miss, COALESCE(SUM(tokens_out), 0) AS tokens_out
       FROM usage WHERE day = ?1`
    ).bind(day),
  ]);
  return json({ library: counts.results[0], today: today.results[0] });
}

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    if ((url.protocol !== "https:" && !env.LOCAL) || url.search) return empty(404);
    const token = request.headers.get("Authorization") ?? "";
    if (!/^Bearer [a-f0-9]{64}$/.test(token)) return empty(401);
    try {
      const digest = await sha(token.slice(7));
      const device = await env.DB.prepare("SELECT digest, daily_cells FROM devices WHERE digest = ?1 AND active = 1").bind(digest).first();
      if (!device) return empty(401);
      if (request.method === "POST" && url.pathname === "/v1/examples") return await examples(request, env, ctx, device);
      if (request.method === "POST" && url.pathname === "/v1/lesson") return await lesson(request, env, ctx, device);
      if (request.method === "POST" && url.pathname === "/v1/translate") return await translate(request, env, ctx, device);
      if (request.method === "POST" && url.pathname === "/v1/report") return await report(request, env, device);
      if (request.method === "GET" && url.pathname === "/v1/stats") return await stats(env);
      return empty(404);
    } catch (error) {
      console.error("request", error.message);
      return json({ error: "server" }, 503);
    }
  },
};
