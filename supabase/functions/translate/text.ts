// Turns a typed note into HTML Google Translate can handle, and back.
// Names, URLs and file names are wrapped so that they come out as written.

// Matched in any capitalisation. Add a term and redeploy.
const NAMES = [
  "Barefoot Inc", "Barefoot Park", "Vibram FiveFingers", "FiveFingers", "Vibram", "VIVOBAREFOOT",
  "Central Chidlom", "Chidlom", "Central Ladprao", "Ladprao", "K Village", "Terminal 21", "Asok", "Rama 3", "Rama3",
  "Paradise Park", "Siam Discovery", "Pathwild", "OLENO", "Shopee", "Lazada",
];
// Ordinary words when written in lower case, so capitalisation has to match.
const EXACT = ["LINE", "VFF", "Vivo", "T21", "SHIMA", "EDV", "B2B"];

const edge = (s: string) => `(?<![A-Za-z0-9])(?:${s})(?![A-Za-z0-9])`;
const list = (a: string[]) => [...a].sort((x, y) => y.length - x.length).join("|");
const URLS = /https?:\/\/[^\s<>"'、。）)]+/g;
const FILES = /[A-Za-z0-9.-]*(?:_[A-Za-z0-9.-]+)+/g;
const KEEP = [URLS, FILES, new RegExp(edge(list(NAMES)), "gi"), new RegExp(edge(list(EXACT)), "g")];

export function detect(s: string): string {
  if (/[฀-๿]/.test(s)) return "th";
  if (/[぀-ヿ㐀-鿿]/.test(s)) return "ja";
  return "en";
}

const esc = (s: string) => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");

export function toHtml(s: string): string {
  const spans: [number, number][] = [];
  for (const re of KEEP) {
    for (const m of s.matchAll(re)) {
      const a = m.index!, b = a + m[0].length;
      if (!spans.some(([x, y]) => a < y && b > x)) spans.push([a, b]);
    }
  }
  spans.sort((x, y) => x[0] - y[0]);
  let out = "", at = 0;
  for (const [a, b] of spans) {
    out += esc(s.slice(at, a)) + `<span translate="no" class="notranslate">${esc(s.slice(a, b))}</span>`;
    at = b;
  }
  out += esc(s.slice(at));
  return out.replace(/\*\*([^*\n]+)\*\*/g, "<b>$1</b>").replace(/\r?\n/g, "<br>");
}

export function fromHtml(h: string): string {
  return h
    .replace(/\s*<br\s*\/?>\s*/gi, "\n")
    .replace(/<b>\s*/gi, "**").replace(/\s*<\/b>/gi, "**")
    .replace(/<\/?span[^>]*>/gi, "")
    .replace(/&#(\d+);/g, (_, n) => String.fromCodePoint(+n))
    .replace(/&#x([0-9a-f]+);/gi, (_, n) => String.fromCodePoint(parseInt(n, 16)))
    .replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&nbsp;/g, " ")
    .replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&amp;/g, "&")
    .replace(/[ \t]{2,}/g, " ").trim();
}

// True when the note is only names, numbers and symbols: nothing to translate.
export function nothingToTranslate(s: string): boolean {
  let r = s;
  for (const re of KEEP) r = r.replace(re, " ");
  return !/\p{L}/u.test(r);
}
