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

// ---------- wording ----------
// Google answers a short task note as if it were a letter: "Send the plan" comes back as a polite
// request (送付してください。), statements end in です/ます, and Thai and English gain a "please".
// polish() turns the result into what a person would jot on a to-do list. It only rewrites sentence
// endings it is sure of and leaves anything else as Google wrote it.

const END = "(?=\\s*(?:[。！!？?）)」』]|$))";
// one-kanji verbs that end in す; two-kanji compounds before して are otherwise する verbs (提出して → 提出する)
const SU1 = "探出渡話直返貸押消示残戻回移通試足許外流倒壊隠表現促冷乾起指差伸延増減動交";
const SU2 = ["見直", "引渡", "取消", "持出", "見出", "繰返", "思出", "取出", "書直", "見逃", "見渡", "引出", "貸出", "書出", "洗出", "差出", "呼出", "売出", "打出"];
const TE_U = "使買会言思払洗扱伺伝習歌笑違従整揃行合向誘問負担拾狙補";
const TE_TSU = "待持立打勝育保経";
const TE_RU = "送作取戻回終帰入切売乗残配守図測計減絞貼張塗練折上下移渡座走知参去釣割寄飾断謝祈探至語誇祭触光困握";
const NDE_BU = "呼選運並遊学飛喜結及";
// verbs whose stem ends in an い-row sound but which take る (見る, 借りる, できる …)
const ICHI_I = ["見", "借り", "起き", "降り", "落ち", "感じ", "信じ", "閉じ", "応じ", "過ぎ", "でき", "出来", "足り", "用い", "着", "生き", "似", "煮", "伸び", "浴び", "飽き", "尽き", "下り", "報じ", "命じ", "禁じ", "論じ", "講じ", "通じ", "生じ"];
const E_ROW = "えけげせぜてでねへべぺめれ";
const A_ROW = "かがさたなばまやらわ";
const KANJI = /[㐀-鿿々]/;

// "探し" → "探す", "確認し" → "確認する": what the し in front of て/ます belongs to
function suOrSuru(before: string): string {
  const c = before.slice(-1), p = before.slice(-2, -1);
  if (A_ROW.includes(c)) return "す"; // 動かして, 増やして
  if (SU1.includes(c) && (!KANJI.test(p) || SU2.includes(p + c))) return "す";
  return "する";
}

// Dictionary form for the stem in front of て/で ("" when unsure). mark is って, いて, いで, んで or て.
function fromTe(before: string, mark: string): string {
  const c = before.slice(-1);
  if (mark === "て") {
    if (c === "し") return before.slice(0, -1) + suOrSuru(before.slice(0, -1));
    if (E_ROW.includes(c) || ICHI_I.some((s) => before.endsWith(s))) return before + "る";
    if (c === "来") return before + "る";
    return "";
  }
  if (mark === "って") {
    if (c === "行") return before + (/[をが]$/.test(before.slice(0, -1)) ? "う" : "く");
    if (TE_U.includes(c)) return before + "う";
    if (TE_TSU.includes(c)) return before + "つ";
    if (TE_RU.includes(c)) return before + "る";
    for (const [te, d] of [["もら", "う"], ["しま", "う"], ["や", "る"], ["おこな", "う"], ["つか", "う"], ["つく", "る"], ["おく", "る"], ["と", "る"], ["あ", "う"]]) {
      if (before.endsWith(te)) return before + d;
    }
    return "";
  }
  if (mark === "いて") return KANJI.test(c) || before.endsWith("お") ? before + "く" : "";
  if (mark === "いで") return KANJI.test(c) ? before + "ぐ" : "";
  if (mark === "んで") return KANJI.test(c) ? before + (NDE_BU.includes(c) ? "ぶ" : c === "死" ? "ぬ" : "む") : "";
  return "";
}

// Dictionary or plain past form for the stem in front of ます/ました ("" when unsure).
function fromMasu(stem: string, past: boolean): string {
  const c = stem.slice(-1), head = stem.slice(0, -1);
  if (!stem) return "";
  if (c === "し") {
    const d = suOrSuru(head);
    return head + (past ? "した" : d);
  }
  if (E_ROW.includes(c) || ICHI_I.some((s) => stem.endsWith(s))) return stem + (past ? "た" : "る");
  if (stem === "い" || /[てで]い$/.test(stem)) return stem + (past ? "た" : "る");
  if (stem.endsWith("来")) return stem + (past ? "た" : "る");
  const row: Record<string, [string, string]> = {
    "い": ["う", "った"], "き": ["く", "いた"], "ぎ": ["ぐ", "いだ"], "ち": ["つ", "った"], "り": ["る", "った"],
    "み": ["む", "んだ"], "び": ["ぶ", "んだ"], "に": ["ぬ", "んだ"],
  };
  const r = row[c];
  if (!r) return "";
  if (past && stem.endsWith("行き")) return head + "った";
  return head + (past ? r[1] : r[0]);
}

function plainJa(line: string): string {
  let s = line;
  // spaces Google leaves around Japanese text
  s = s.replace(/([぀-ヿ㐀-鿿々、。（）「」・！？]) +(?=\S)/g, "$1").replace(/(\S) +(?=[぀-ヿ㐀-鿿々、。（）「」・！？])/g, "$1");
  // requests: 〜してください / ご確認ください / 〜てください
  s = s.replace(new RegExp("(?:ご|御)([㐀-鿿]{2,4})(?:を)?(?:ください|下さい|願います|をお願いします)" + END, "g"), "$1する");
  s = s.replace(new RegExp("([^\\s、。]*?)(って|いて|いで|んで|て)(?:ください|下さい)(?:ね|ますよう)?" + END, "g"), (m, before, mark) => {
    const d = fromTe(before, mark);
    return d || m;
  });
  s = s.replace(new RegExp("ないで(?:ください|下さい)(?:ね)?" + END, "g"), "ない");
  // statements: 〜ています / 〜ました / 〜ます / 〜です
  s = s.replace(new RegExp("([てで])い(ます|ました)" + END, "g"), (_m, te, e) => te + (e === "ます" ? "いる" : "いた"));
  s = s.replace(new RegExp("([^\\s、。]*?)(ました|ます)" + END, "g"), (m, stem, e) => {
    const d = fromMasu(stem, e === "ました");
    return d || m;
  });
  s = s.replace(new RegExp("でした" + END, "g"), "だった").replace(new RegExp("(?<=[^\\s、。])です" + END, "g"), "");
  // a note does not end in a full stop
  return s.replace(/。+(\s*[）)」』]?)\s*$/u, "$1");
}

const cap = (s: string) => s.replace(/^[a-z]/, (c) => c.toUpperCase());

function plainEn(line: string): string {
  let s = line.replace(/^\s*please,?\s+/i, "").replace(/,?\s+please([.!]?)\s*$/i, "$1");
  s = s.replace(/^\s*(?:I will|I'll|We will|We'll|I am going to|I'm going to|We are going to|We're going to|I need to|We need to|I have to|We have to|You (?:need|have) to|You should)\s+(?=[a-z])/i, "");
  return cap(s);
}

function plainTh(line: string): string {
  return line
    .replace(/^\s*(?:กรุณา|โปรด|ช่วย)\s*/u, "")
    .replace(/\s*(?:นะครับ|นะคะ|นะค่ะ|ด้วยครับ|ด้วยค่ะ|ครับ|ค่ะ|คะ)\s*([.!]?)\s*$/u, "")
    .replace(/(?<=[฀-๿])(?<![\s0-9]น)\.\s*$/u, ""); // "10.00 น." keeps its full stop
}

export function polish(text: string, lang: string): string {
  const fn = lang === "ja" ? plainJa : lang === "en" ? plainEn : lang === "th" ? plainTh : null;
  if (!fn) return text;
  // every line of a note is its own item; ** marks bold and must stay outside the rewriting
  return text.split("\n").map((l) => {
    const out = fn(l);
    return out.trim() ? out : l;
  }).join("\n");
}
