// Runs the worker against an in-memory SQLite database and a scripted model.
// node --test worker.test.mjs   (Node 22.13 or later)
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { DatabaseSync } from "node:sqlite";
import { beforeEach, test } from "node:test";
import { createHash } from "node:crypto";
import worker, { has, screen } from "./worker.mjs";

const prompts = JSON.parse(readFileSync(new URL("./prompts.json", import.meta.url)));
const schema = readFileSync(new URL("./schema.sql", import.meta.url), "utf8");
const tokenA = "a".repeat(64), tokenB = "b".repeat(64);
const digest = t => createHash("sha256").update(t).digest("hex");

function d1(db) {
  const run = (sql, params) => {
    const statement = db.prepare(sql);
    if (/^\s*(SELECT|WITH)/i.test(sql) || /RETURNING/i.test(sql)) return statement.all(...params);
    statement.run(...params);
    return [];
  };
  const make = (sql, params) => ({
    bind: (...values) => make(sql, values),
    all: async () => ({ results: run(sql, params) }),
    first: async () => run(sql, params)[0] ?? null,
    run: async () => ({ results: run(sql, params) }),
    now: () => ({ results: run(sql, params) }),
  });
  return { prepare: sql => make(sql, []), batch: async list => list.map(s => s.now()) };
}

let db, env, calls, waits, lookups;
const ctx = { waitUntil: p => waits.push(p) };

function model(system, input) {
  if (system === prompts.resolve) {
    if (/piano/.test(input.text)) return { kind: "private", candidate: null, name: "", about: "", avoid: [] };
    if (/forbidden/.test(input.text)) return { kind: "blocked", candidate: null, name: "", about: "", avoid: [] };
    if (/racing/.test(input.text)) return { kind: "public", candidate: null, name: "formula one", about: "Motor racing", avoid: [] };
    if (/chess/.test(input.text)) return { kind: "public", candidate: null, name: "Chess", about: "Board game", avoid: [] };
    if (/lakers|湖人/i.test(input.text)) return { kind: "public", candidate: "Q121783", name: "Los Angeles Lakers", about: "NBA basketball team", avoid: ["Crypto.com Arena"] };
    return { kind: "public", candidate: "Q1968", name: "Formula One", about: "Top class of single-seater motor racing", avoid: ["Pirelli"] };
  }
  if (system === prompts.generate || system === prompts.generate_general) {
    const general = system === prompts.generate_general;
    if (!general && input.word === "nursery") return { fit: "none", reason: "no link", sentences: [], related: [] };
    const fit = input.word === "sandwich" ? "stretched" : "natural";
    const scene = general ? "in the office kitchen" : `near the ${input.object} paddock`;
    const sentences = Array.from({ length: input.count }, (_, i) => ({
      en: `Visitor number ${i + 1} noticed the ${input.word} ${scene} before the long afternoon began.`,
      zh: `第 ${i + 1} 位访客注意到了它。`,
    }));
    sentences[0].en = "This sentence forgot the headword completely and should never be stored anywhere.";
    if (!general) sentences[1].en = `The Pirelli truck carried the ${input.word} past the gate before the long afternoon began.`;
    sentences[2].en = `A stiff line about the ${input.word} ${scene} that nobody would really say out loud.`;
    if (!general && input.word === "scarce") {
      for (const row of sentences.slice(5)) row.en = row.en.replace("Visitor", "A stiff visitor");
    }
    return { fit, reason: "used often", sentences, related: [{ term: "long afternoon", zh: "漫长的下午", en: "It was a long afternoon at the track." }] };
  }
  if (system === prompts.judge) {
    return { rows: input.sentences.map((s, i) => ({ i, sense_ok: true, natural: /stiff/.test(s) ? 3 : /number 4/.test(s) ? 4 : 5, object_ok: true, dated: false, note: "" })) };
  }
  if (system === prompts.annotate) {
    if (input.sentences.some(s => /garbled/.test(s))) return { rows: "not a list" };
    return { rows: input.sentences.map((s, i) => ({ i, sense: /prisoner/.test(s) ? 2 : /peach/.test(s) ? 0 : input.senses[0].number, zh: `译文：${s.length}` })) };
  }
  if (system === prompts.translate) {
    return { translations: input.entries.map(e => ({ id: e.id, source: /shifted/.test(e.source) ? "another row" : e.source, chinese: `译：${e.word}${e.kind}${e.id}` })) };
  }
  if (system === prompts.explain) {
    return {
      usage: `表示${input.sense_zh}时使用，常见于正式的书面语和新闻报道。`, caution: "不要和形近词混用。",
      comparisons: [
        { term: "carry out", zh: "更口语，强调把事情做完。", en: "They will carry out the plan next week." },
        { term: "perform", zh: "多指完成一项任务或表演。", en: "The team will perform the test again tomorrow." },
      ],
    };
  }
  throw new Error("unexpected prompt");
}

beforeEach(() => {
  db = new DatabaseSync(":memory:");
  db.exec(schema);
  const sense = db.prepare("INSERT INTO senses (word, rank, headword, pos, zh, en) VALUES (?, ?, ?, ?, ?, ?)");
  sense.run("podium", 1, "podium", "n", "领奖台", "the raised place where the top three finishers stand");
  sense.run("nursery", 1, "nursery", "n", "托儿所", "a place where small children are cared for");
  sense.run("sandwich", 1, "sandwich", "n", "三明治", "two slices of bread with food between them");
  sense.run("execute", 1, "execute", "v", "执行，实施", "to carry out a plan or piece of work");
  sense.run("execute", 2, "execute", "v", "处死", "to kill someone as a legal punishment");
  sense.run("scarce", 1, "scarce", "adj", "稀缺的", "not easy to find or get");
  const device = db.prepare("INSERT INTO devices (digest, label, daily_cells, created_at) VALUES (?, ?, ?, ?)");
  device.run(digest(tokenA), "first", 300, "t");
  device.run(digest(tokenB), "second", 2, "t");
  env = { DB: d1(db), DEEPSEEK_KEY: "test", REPORT_LIMIT: "2" };
  calls = { model: 0, wikidata: 0 };
  waits = [];
  lookups = [];
  globalThis.fetch = async (url, init) => {
    if (String(url).includes("wikidata.org")) {
      calls.wikidata++;
      lookups.push(new URL(url).searchParams.get("search"));
      return Response.json({ search: [{ id: "Q1968", label: "Formula One" }, { id: "Q121783", label: "Los Angeles Lakers" }] });
    }
    calls.model++;
    const body = JSON.parse(init.body);
    const answer = model(body.messages[0].content, JSON.parse(body.messages[1].content));
    return Response.json({ choices: [{ finish_reason: "stop", message: { content: JSON.stringify(answer) } }], usage: { prompt_tokens: 100, completion_tokens: 50 } });
  };
});

async function post(path, body, token = tokenA) {
  const response = await worker.fetch(new Request("https://library.test" + path, {
    method: "POST", headers: { Authorization: "Bearer " + token }, body: JSON.stringify(body),
  }), env, ctx);
  await Promise.all(waits);
  return { status: response.status, body: response.status === 200 ? await response.json() : null };
}

test("rejects a missing or unknown device", async () => {
  const anonymous = await worker.fetch(new Request("https://library.test/v1/examples", { method: "POST", body: "{}" }), env, ctx);
  assert.equal(anonymous.status, 401);
  assert.equal((await post("/v1/examples", { words: [{ word: "podium" }] }, "c".repeat(64))).status, 401);
  assert.equal(calls.model, 0);
});

test("the second learner with the same interest gets stored sentences with no model call", async () => {
  const first = await post("/v1/examples", { interest: "F1", level: "B1", words: [{ word: "podium" }] });
  assert.equal(first.status, 200);
  assert.equal(first.body.object.name, "Formula One");
  assert.equal(first.body.generated, 1);
  const sense = first.body.words[0].senses[0];
  assert.equal(sense.source, "object");
  // 12 written: one without the headword, one naming an avoided sponsor, one the review marked stiff.
  assert.equal(sense.examples.length, 9);
  assert.ok(sense.examples.every(e => has(e.en, "podium") && !/Pirelli|stiff/.test(e.en) && e.general === false));
  assert.deepEqual(JSON.parse(db.prepare("SELECT dropped FROM cells").get().dropped), { headword: 1, name: 1, stiff: 1 });
  assert.deepEqual(sense.related.map(r => r.term), ["long afternoon"]);
  assert.equal(calls.model, 3);

  calls = { model: 0, wikidata: 0 };
  // Another device, another spelling of the same interest, another level in the same band.
  const second = await post("/v1/examples", { interest: "一级方程式", level: "B2", words: [{ word: "Podium" }] }, tokenB);
  assert.equal(second.body.generated, 0);
  assert.deepEqual(second.body.words[0].senses[0].examples, sense.examples);
  assert.equal(calls.model, 1, "only the new spelling is resolved");

  calls = { model: 0, wikidata: 0 };
  const third = await post("/v1/examples", { interest: "一级方程式", level: "B2", words: [{ word: "podium" }] }, tokenB);
  assert.deepEqual(third.body.words[0].senses[0].examples, sense.examples);
  assert.deepEqual(calls, { model: 0, wikidata: 0 });
  const usage = db.prepare("SELECT requests, served, generated, calls FROM usage ORDER BY device").all();
  assert.deepEqual(usage.map(u => [u.requests, u.served, u.generated, u.calls]).sort(), [[1, 0, 1, 3], [2, 2, 0, 1]]);
  assert.equal(db.prepare("SELECT COUNT(*) AS n FROM aliases").get().n, 2);
});

test("every spelling of one thing lands on the same object", async () => {
  const first = await post("/v1/examples", { interest: "F1", words: [{ word: "podium" }] });
  const racing = await post("/v1/examples", { interest: "f1 racing", words: [{ word: "podium" }] }, tokenB);
  assert.equal(racing.body.object.id, first.body.object.id);
  assert.equal(racing.body.generated, 0);
  // A thing Wikidata does not return is matched by its English name.
  const chess = await post("/v1/examples", { interest: "chess", fill: 0, words: [{ word: "podium" }] });
  const again = await post("/v1/examples", { interest: "playing chess", fill: 0, words: [{ word: "podium" }] });
  assert.equal(again.body.object.id, chess.body.object.id);
  assert.equal(db.prepare("SELECT COUNT(*) AS n FROM objects").get().n, 2);
});

test("a word with no believable link to the object falls back to ordinary sentences, stored once", async () => {
  const first = await post("/v1/examples", { interest: "F1", words: [{ word: "nursery" }] });
  const sense = first.body.words[0].senses[0];
  assert.equal(sense.source, "general");
  assert.equal(sense.fit, "none");
  assert.equal(sense.examples.length, 10);
  assert.ok(sense.examples.every(e => e.general === true));
  assert.equal(first.body.generated, 2);
  calls = { model: 0, wikidata: 0 };
  // A different object reuses the ordinary sentences after its own cell says none.
  const lakers = await post("/v1/examples", { interest: "Lakers", words: [{ word: "nursery" }] });
  assert.deepEqual(lakers.body.words[0].senses[0].examples, sense.examples);
  assert.equal(calls.model, 2, "resolve the object and write its own cell, no second ordinary cell");
});

test("fewer than three sentences in the object are topped up with ordinary ones", async () => {
  const answer = await post("/v1/examples", { interest: "F1", words: [{ word: "scarce" }] });
  const sense = answer.body.words[0].senses[0];
  assert.equal(sense.source, "mixed");
  assert.equal(answer.body.generated, 2);
  assert.deepEqual(sense.examples.map(e => e.general), [false, false, ...Array(10).fill(true)]);
  calls = { model: 0, wikidata: 0 };
  const again = await post("/v1/examples", { interest: "F1", words: [{ word: "scarce" }] }, tokenB);
  assert.deepEqual(again.body.words[0].senses[0].examples, sense.examples);
  assert.equal(calls.model, 0);
});

test("a loose link keeps only top-marked sentences", async () => {
  const answer = await post("/v1/examples", { interest: "F1", words: [{ word: "sandwich" }] });
  const sense = answer.body.words[0].senses[0];
  assert.equal(sense.fit, "stretched");
  assert.equal(sense.examples.length, 8);
  assert.ok(sense.examples.every(e => !/number 4/.test(e.en)));
});

test("a private interest is written for this device and nothing is stored", async () => {
  const answer = await post("/v1/examples", { interest: "my daughter's piano recital", words: [{ word: "podium" }] });
  assert.equal(answer.body.private, true);
  assert.equal(answer.body.object, null);
  assert.equal(answer.body.words[0].senses[0].source, "private");
  assert.ok(answer.body.words[0].senses[0].examples.length > 0);
  assert.equal(db.prepare("SELECT COUNT(*) AS n FROM cells").get().n, 0);
  assert.equal(db.prepare("SELECT COUNT(*) AS n FROM objects").get().n, 0);
  assert.equal(db.prepare("SELECT private FROM usage WHERE object_id = -2").get().private, 1);
  const alias = db.prepare("SELECT key, object_id FROM aliases").get();
  assert.match(alias.key, /^[a-f0-9]{64}$/);
  assert.equal(alias.object_id, null);
});

test("an unsuitable interest gets ordinary sentences", async () => {
  const answer = await post("/v1/examples", { interest: "forbidden topic", words: [{ word: "podium" }] });
  assert.equal(answer.body.object, null);
  assert.equal(answer.body.private, false);
  assert.equal(answer.body.words[0].senses[0].source, "general");
});

test("a word outside the built-in cards needs a definition and is not stored", async () => {
  const bare = await post("/v1/examples", { interest: "F1", words: [{ word: "dirty air" }] });
  assert.equal(bare.body.words[0].status, "unknown");
  const defined = await post("/v1/examples", { interest: "F1", words: [{ word: "dirty air", zh: "乱流", en: "turbulent air behind a car" }] });
  assert.equal(defined.body.words[0].senses[0].source, "private");
  assert.equal(db.prepare("SELECT COUNT(*) AS n FROM cells").get().n, 0);
});

test("what the learner typed never reaches Wikidata", async () => {
  await post("/v1/examples", { interest: "my daughter's piano contest", fill: 0, words: [{ word: "podium" }] });
  assert.deepEqual(lookups, [], "a private interest is not looked up at all");
  await post("/v1/examples", { interest: "一级方程式赛车", fill: 0, words: [{ word: "podium" }] });
  assert.deepEqual(lookups, ["Formula One"], "a public interest is looked up by its English name");
  // Two things with one English name stay apart when Wikidata tells them apart.
  db.prepare("INSERT INTO objects (name, about, wikidata, avoid, created_at) VALUES ('Formula One', 'a film', 'Q999', '[]', 't')").run();
  const answer = await post("/v1/examples", { interest: "formula 1", fill: 0, words: [{ word: "podium" }] });
  assert.equal(db.prepare("SELECT wikidata FROM objects WHERE id = ?").get(answer.body.object.id).wikidata, "Q1968");
});

test("an odd level or a failed sentence reading is refused, not guessed", async () => {
  assert.equal((await post("/v1/examples", { level: "constructor", words: [{ word: "podium" }] })).status, 400);
  assert.equal((await post("/v1/lesson", { level: "toString", word: "podium" })).status, 400);
  // execute has two meanings; without a reading of the sentence no note is returned.
  assert.equal((await post("/v1/lesson", { word: "execute", level: "B1", lines: ["A garbled execute sentence."] })).status, 503);
  // podium has one meaning, so the note is safe to return.
  assert.equal((await post("/v1/lesson", { word: "podium", level: "B1", lines: ["A garbled podium sentence."] })).status, 200);
});

test("the daily allowance leaves the rest pending for that device", async () => {
  const words = [{ word: "podium" }, { word: "execute" }, { word: "sandwich" }];
  const first = await post("/v1/examples", { interest: "F1", words }, tokenB);
  assert.equal(first.body.pending, 2);
  assert.deepEqual(first.body.words.map(w => w.status), ["ready", "pending", "pending"]);
  assert.equal(first.body.words[1].senses.length, 1, "the first meaning of execute was written");
  const again = await post("/v1/examples", { interest: "F1", words }, tokenB);
  assert.equal(again.body.generated, 0, "the allowance is used up for today");
  // A new interest is a model call, so it is refused once the allowance is gone. A known one is not.
  db.prepare("UPDATE usage SET calls = 8 WHERE device = ?").run(digest(tokenB));
  assert.equal((await post("/v1/examples", { interest: "F1", words }, tokenB)).status, 200);
  assert.equal((await post("/v1/examples", { interest: "chess", words }, tokenB)).status, 429);
  assert.equal((await post("/v1/lesson", { word: "sandwich", level: "B1" }, tokenB)).status, 429);
  // Another device writes what is left.
  const other = await post("/v1/examples", { interest: "F1", words });
  assert.equal(other.body.pending, 0);
  assert.deepEqual(other.body.words.map(w => w.senses.length), [1, 2, 1]);
});

test("one request writes at most six meanings, four when the interest is new", async () => {
  const sense = db.prepare("INSERT INTO senses (word, rank, headword, pos, zh, en) VALUES (?, 1, ?, 'n', '词', 'a thing used in the test')");
  const words = Array.from({ length: 8 }, (_, i) => `gadget${"abcdefgh"[i]}`);
  for (const w of words) sense.run(w, w);
  const body = { interest: "F1", words: words.map(word => ({ word })) };
  const first = await post("/v1/examples", body);
  assert.equal(first.body.generated, 4);
  assert.equal(first.body.pending, 4);
  const second = await post("/v1/examples", body);
  assert.equal(second.body.generated, 4);
  assert.equal(second.body.pending, 0);
  const plain = await post("/v1/examples", { words: words.map(word => ({ word })) });
  assert.equal(plain.body.generated, 6);
  assert.equal(plain.body.pending, 2);
});

test("reports from two devices retire a sentence", async () => {
  const first = await post("/v1/examples", { interest: "F1", words: [{ word: "podium" }] });
  const id = first.body.words[0].senses[0].examples[0].id;
  assert.deepEqual((await post("/v1/report", { id })).body, { reports: 1, live: true });
  assert.deepEqual((await post("/v1/report", { id })).body, { reports: 1, live: true });
  assert.deepEqual((await post("/v1/report", { id }, tokenB)).body, { reports: 2, live: false });
  const after = await post("/v1/examples", { interest: "F1", words: [{ word: "podium" }] });
  assert.ok(after.body.words[0].senses[0].examples.every(e => e.id !== id));
  assert.equal((await post("/v1/report", { id: "1:1:2:99:podium" })).status, 404);
  assert.equal((await post("/v1/report", { id: 7 })).status, 400);
  // One device cannot retire sentences without limit.
  const many = db.prepare("INSERT INTO reports (word, rank, object_id, band, n, device, created_at) VALUES ('podium', 1, 1, 2, ?, ?, ?)");
  for (let n = 100; n < 120; n++) many.run(n, digest(tokenA), new Date().toISOString());
  assert.equal((await post("/v1/report", { id })).status, 429);
});

test("program checks", () => {
  const sense = { headword: "pit stop" };
  const rows = screen([
    { en: "The crew practised the pit stop again and again before the race weekend.", zh: "车队反复练习进站。" },
    { en: "The crew practised the pit stops again and again before the race weekend.", zh: "变形。" },
    { en: "The crew practised the pit stop again and again before the race weekend!", zh: "重复。" },
    { en: "A pit stop.", zh: "太短。" },
    { en: "The crew practised the pit stop again and again before that race weekend.", zh: "no Chinese" },
  ], sense, [], 2);
  assert.equal(rows.length, 1);
  assert.ok(has("Box now for a Pit Stop!", "pit stop"));
  assert.ok(!has("He stopped in the pits", "pit"));
});

test("a study note is written once and then shared", async () => {
  const body = { word: "execute", level: "B1", share: true, lines: ["They will execute the prisoner at dawn.", "We must execute the plan."] };
  const first = await post("/v1/lesson", body);
  assert.equal(first.status, 200);
  assert.equal(first.body.status, "ready");
  // The first sentence decides which meaning is explained.
  assert.equal(first.body.sense.rank, 2);
  assert.match(first.body.usage, /处死/);
  assert.equal(first.body.comparisons.length, 2);
  assert.equal(first.body.originals.length, 2);
  assert.ok(first.body.examples.length >= 3);
  assert.equal(first.body.calls, 4);
  const again = await post("/v1/lesson", body, tokenB);
  assert.equal(again.body.calls, 0);
  assert.deepEqual(again.body.originals, first.body.originals);
  assert.equal(again.body.usage, first.body.usage);
  // A kept sentence is a hash, the number of its meaning and its Chinese translation.
  const kept = db.prepare("SELECT * FROM lines").all();
  assert.equal(kept.length, 2);
  assert.deepEqual(Object.keys(kept[0]).sort(), ["created_at", "key", "rank", "zh"]);
  assert.ok(kept.every(row => /^[0-9a-f]{64}$/.test(row.key)));
  // A meaning the table does not list is explained from the card's definition and not stored.
  const other = await post("/v1/lesson", { word: "podium", zh: "桃核", level: "B1", share: true, lines: ["A peach podium is hard to remove."] });
  assert.equal(other.body.sense.rank, 0);
  assert.match(other.body.usage, /桃核/);
  assert.equal(db.prepare("SELECT COUNT(*) AS n FROM lessons WHERE word = 'podium'").get().n, 0);
  // Without a sentence the most common meaning is explained.
  const plain = await post("/v1/lesson", { word: "execute", level: "B1" });
  assert.equal(plain.body.sense.rank, 1);
});

test("a private card gets a study note that is not stored", async () => {
  const body = { word: "Kubernetes", zh: "容器编排系统", level: "B1", lines: ["Our Kubernetes cluster restarted last night."] };
  const first = await post("/v1/lesson", body);
  assert.equal(first.body.status, "ready");
  assert.equal(first.body.originals.length, 1);
  const again = await post("/v1/lesson", body);
  assert.ok(again.body.calls > 0);
  for (const table of ["lessons", "lines", "cells"]) assert.equal(db.prepare(`SELECT COUNT(*) AS n FROM ${table}`).get().n, 0);
  // The learner's own card for a built-in word keeps its own meaning and stores nothing.
  const own = await post("/v1/lesson", { word: "podium", zh: "讲台", custom: true, level: "B1" });
  assert.equal(own.body.sense.rank, 0);
  assert.match(own.body.usage, /讲台/);
  // A private card that does not fit the interest still gets ordinary sentences.
  const plain = await post("/v1/examples", { interest: "F1", words: [{ word: "nursery", zh: "苗圃", custom: true }] });
  assert.ok(plain.body.words[0].senses[0].examples.length >= 3);
  assert.ok(plain.body.words[0].senses[0].examples.every(e => e.general));
  const lines = await post("/v1/examples", { interest: "F1", words: [{ word: "podium", zh: "讲台", custom: true }] });
  assert.equal(lines.body.words[0].senses[0].source, "private");
  assert.equal(lines.body.words[0].senses[0].zh, "讲台");
  for (const table of ["lessons", "lines", "cells"]) assert.equal(db.prepare(`SELECT COUNT(*) AS n FROM ${table}`).get().n, 0);
  // A sentence from a built-in word is not kept unless the phone says it comes from a built-in card.
  await post("/v1/lesson", { word: "podium", level: "B1", lines: ["My sister stood on the podium."] });
  assert.equal(db.prepare("SELECT COUNT(*) AS n FROM lines").get().n, 0);
  assert.equal((await post("/v1/lesson", { word: "zzzz", level: "B1" })).body.status, "unknown");
});

test("page translations are kept only for units marked as shared", async () => {
  const units = [
    { word: "yield", kind: "sense", text: "produce or provide", part: "v", context: ["The field yielded ten tons."], share: true },
    { word: "yield", kind: "sentence", text: "The field  yielded ten tons.", part: "", context: [], share: true },
    { word: "yield", kind: "sentence", text: "My landlord will not yield on the rent.", part: "", context: [] },
    { word: "yield", kind: "sentence", text: "A shifted row.", part: "", context: [], share: true },
  ];
  const first = await post("/v1/translate", { units });
  assert.equal(first.status, 200);
  assert.deepEqual(first.body.translations.map(r => r.i), [0, 1, 2], "the row whose source came back changed is left out");
  assert.equal(first.body.calls, 1);
  const kept = db.prepare("SELECT * FROM translations").all();
  assert.equal(kept.length, 2);
  assert.deepEqual(Object.keys(kept[0]).sort(), ["created_at", "key", "zh"]);
  calls = { model: 0, wikidata: 0 };
  const again = await post("/v1/translate", { units: units.slice(0, 2) }, tokenB);
  assert.deepEqual(again.body.translations, first.body.translations.slice(0, 2));
  assert.equal(calls.model, 0);
  // The learner's own sentence is translated again next time, because it was never kept.
  const own = await post("/v1/translate", { units: units.slice(2, 3) }, tokenB);
  assert.equal(own.body.calls, 1);
  assert.equal((await post("/v1/translate", { units: [] })).status, 400);
  assert.equal((await post("/v1/translate", { units: [{ word: "x", kind: "note", text: "y" }] })).status, 400);
});

test("every prompt names JSON, which the model's JSON mode requires", () => {
  for (const [name, text] of Object.entries(prompts)) {
    if (name === "model" || name === "version") continue;
    assert.match(text, /json/i, name);
  }
});
