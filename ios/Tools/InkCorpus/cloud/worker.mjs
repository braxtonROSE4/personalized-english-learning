// A single-device library. No list, write, public preview, or anonymous route.
const headers = {
  "Cache-Control": "private, no-store",
  "X-Content-Type-Options": "nosniff",
};
const empty = status => new Response(null, { status, headers });

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.protocol !== "https:" || request.method !== "GET" || url.search) return empty(404);
    const token = request.headers.get("Authorization") ?? "";
    if (!/^Bearer [a-f0-9]{64}$/.test(token) || !env.DEVICE_DIGEST) return empty(401);
    const hash = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(token.slice(7)));
    const hex = Array.from(new Uint8Array(hash), b => b.toString(16).padStart(2, "0")).join("");
    if (hex !== env.DEVICE_DIGEST) return empty(401);
    const match = /^\/cards\/([a-f0-9]{24})$/.exec(url.pathname);
    if (!match) return empty(404);
    // Select one binding per deployment. Never retry against another store.
    const key = "cards/" + match[1];
    let card;
    try {
      if (env.PRIVATE_KV) {
        const body = await env.PRIVATE_KV.get(key, "arrayBuffer");
        if (body === null) return empty(404);
        card = {body, size: body.byteLength};
      } else {
        card = await env.CARDS.get(key);
      }
    } catch {
      // Includes exhausted free quotas. No paid fallback or remote fetch.
      return empty(503);
    }
    if (!card) return empty(404);
    if (card.size < 73 || card.size > 3020000) return empty(502);
    return new Response(card.body, {headers: {
      ...headers, "Content-Type": "application/octet-stream", "Content-Length": String(card.size),
    }});
  },
};
