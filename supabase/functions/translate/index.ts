// Display-only translation of what members typed on the Team Weekly To-Do board.
// The translating is done by google/translate.gs, a web app on a Google account (free).
// Needs two secrets, set in the Supabase dashboard: WTODO_TR_URL and WTODO_TR_KEY.
import { createClient } from "npm:@supabase/supabase-js@2.120.0";
import { detect, fromHtml, nothingToTranslate, polish, toHtml } from "./text.ts";

const DAILY_CHARS = 100000; // keeps one person from using up the day's Google allowance
const MAX_TEXTS = 40, MAX_TEXT = 3000, MAX_TOTAL = 6000;
const LANGS = ["ja", "en", "th"];

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const reply = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

function serviceKey(): string {
  try {
    const k = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") || "{}").default;
    if (k) return k;
  } catch { /* fall through to the legacy key */ }
  return Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
}
const db = createClient(Deno.env.get("SUPABASE_URL")!, serviceKey(), { auth: { persistSession: false } });

// Codes the page knows: bad_key (wrong key, URL or access setting), daily_limit, failed.
class Fail extends Error {
  code: string;
  constructor(code: string) { super(code); this.code = code; }
}

async function google(url: string, key: string, to: string, texts: string[]): Promise<{ html: unknown[]; error?: string }> {
  const items = texts.map((t) => ({ from: detect(t), html: toHtml(t) }));
  const res = await fetch(url, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ key, to, items }),
    signal: AbortSignal.timeout(100_000),
  });
  const raw = await res.text();
  let j: { html?: unknown; error?: string };
  // A sign-in or "not found" page comes back as HTML when the URL or the access setting is wrong.
  try { j = JSON.parse(raw); } catch { throw new Fail(res.status >= 500 ? "failed" : "bad_key"); }
  if (j.error === "bad_key") throw new Fail("bad_key");
  return { html: Array.isArray(j.html) ? j.html : [], error: j.error };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return reply(405, { message: "method" });

  let b: { member?: unknown; pin?: unknown; lang?: unknown; texts?: unknown };
  try { b = await req.json(); } catch { return reply(400, { message: "bad_request" }); }
  const lang = String(b?.lang), texts = b?.texts;
  if (
    !LANGS.includes(lang) || !Array.isArray(texts) || !texts.length || texts.length > MAX_TEXTS ||
    texts.some((t) => typeof t !== "string" || !t.trim() || t.length > MAX_TEXT) ||
    texts.reduce((n, t) => n + t.length, 0) > MAX_TOTAL
  ) return reply(400, { message: "bad_request" });

  // Checks the member's PIN (or the admin PIN) before anything else happens.
  const found = await db.rpc("wtodo_tr_lookup", {
    p_member: String(b.member ?? ""), p_pin: String(b.pin ?? ""), p_lang: lang, p_texts: texts,
  });
  if (found.error) {
    if (found.error.message === "forbidden") return reply(403, { message: "forbidden" });
    console.error("lookup", found.error.message);
    return reply(500, { message: "failed" });
  }
  // Stored translations are kept as Google gave them; the wording is tidied on the way out,
  // so a better rule also reaches notes that were translated before it existed.
  const out = (found.data as (string | null)[]).map((t) => t == null ? t : polish(t, lang));
  (texts as string[]).forEach((t, i) => {
    if (out[i] == null && (detect(t) === lang || nothingToTranslate(t))) out[i] = t;
  });
  const todo = [...new Set((texts as string[]).filter((_, i) => out[i] == null))];
  if (!todo.length) return reply(200, { texts: out });

  const url = Deno.env.get("WTODO_TR_URL")?.trim(), key = Deno.env.get("WTODO_TR_KEY")?.trim();
  if (!url || !key) return reply(503, { message: "not_configured" });

  const room = await db.rpc("wtodo_tr_reserve", { p_chars: todo.reduce((n, t) => n + t.length, 0), p_cap: DAILY_CHARS });
  if (room.error) { console.error("reserve", room.error.message); return reply(500, { message: "failed" }); }
  if (!room.data) return reply(429, { message: "daily_limit" });

  try {
    const got = await google(url, key, lang, todo);
    const rows = todo.flatMap((src, i) => {
      const h = got.html[i], t = typeof h === "string" ? fromHtml(h) : "";
      return t ? [{ s: src, t }] : [];
    });
    if (rows.length) {
      const stored = await db.rpc("wtodo_tr_store", { p_lang: lang, p_rows: rows });
      if (stored.error) console.error("store", stored.error.message);
    }
    if (got.error) throw new Fail(got.error === "daily_limit" ? "daily_limit" : "failed");
    const map = new Map(rows.map((r) => [r.s, polish(r.t, lang)]));
    return reply(200, { texts: (texts as string[]).map((t, i) => out[i] ?? map.get(t) ?? null) });
  } catch (e) {
    // The code only: the note itself must not end up in the logs.
    const code = e instanceof Fail ? e.code : "failed";
    console.error("translate", e instanceof Error ? e.name : "error", code);
    return reply(code === "bad_key" ? 503 : code === "daily_limit" ? 429 : 502, { message: code });
  }
});
