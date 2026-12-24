import {test} from "node:test";
import assert from "node:assert/strict";
import {createHash,randomBytes} from "node:crypto";
import worker from "./worker.mjs";

test("Only an authorized GET can read a single card", async () => {
  const token = randomBytes(32).toString("hex");
  const fp = "a".repeat(24), bytes = randomBytes(96);
  const keys = [];
  const env = {
    DEVICE_DIGEST: createHash("sha256").update(token).digest("hex"),
    CARDS: {get(key){
      keys.push(key);
      return key === "cards/"+fp ? {size: bytes.length, body: bytes} : null;
    }}
  };
  const run = (path, auth=token, method="GET") => worker.fetch(new Request("https://example.org/cards/"+path,
    {method,headers:{Authorization:"Bearer "+auth}}),env);
  assert.equal((await run(fp, "")).status,401);
  assert.equal((await run(fp, "f".repeat(64))).status,401);
  for (const path of ["", "../",fp+"?list",fp+"/more"]) assert.equal((await run(path)).status,404);
  assert.equal((await run(fp, token, "POST")).status,404);
  assert.deepEqual(keys,[]);
  assert.equal((await run("b".repeat(24))).status,404);
  const result = await run(fp);
  assert.equal(result.status,200);
  assert.match(result.headers.get("Cache-Control"), /no-store/);
  assert.deepEqual(Buffer.from(await result.arrayBuffer()),bytes);
  assert.deepEqual(keys,["cards/"+"b".repeat(24),"cards/"+fp]);
});

test("Private KV reads once, fails closed on quota, never contacts R2", async () => {
  const token = randomBytes(32).toString("hex");
  const fp = "e".repeat(24), bytes = randomBytes(128);
  let calls = 0, r2 = 0, fail = false;
  const env = {
    DEVICE_DIGEST: createHash("sha256").update(token).digest("hex"),
    PRIVATE_KV: {async get(key, type) {
      calls++;
      assert.equal(type, "arrayBuffer");
      if (fail) throw new Error("quota");
      return key === "cards/" + fp ? Uint8Array.from(bytes).buffer : null;
    }},
    CARDS: {get() { r2++; }}
  };
  const run = (path, auth=token) => worker.fetch(new Request("https://example.org/cards/" + path,
    {headers:{Authorization:"Bearer " + auth}}), env);
  assert.equal((await run(fp, "")).status, 401);
  assert.equal((await run("")).status, 404);
  assert.equal(calls, 0);
  const ok = await run(fp);
  assert.equal(ok.status, 200);
  assert.deepEqual(Buffer.from(await ok.arrayBuffer()), bytes);
  assert.equal((await run("c".repeat(24))).status, 404);
  fail = true;
  assert.equal((await run(fp)).status, 503);
  assert.equal(calls, 3);
  assert.equal(r2, 0);
});
