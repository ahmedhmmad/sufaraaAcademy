// نص الكتاب الرسمي (D124، والتنسيق والصور D143): يُكتب سطراً لكل فقرة، ويُحوَّل إلى كتل يرسمها الـPDF والمعاينة:
//   «أولًا:» … «عاشرًا:» أو «## » ← عنوان قسم؛   «- » أو «1. » أو «١- » ← بند مرقّم؛   «• » ← بند نقطي؛
//   «>> » ← سطر في الوسط؛   «[صورة 2]» ← الصورة رقم 2 في مكانها؛   أسطر متتالية فيها «|» ← جدول (أول صف رأسه)؛
//   وداخل أي سطر: **عريض** و__تسطير__. وغير ذلك فقرة. النص يُهرَّب دائماً قبل التنسيق فلا HTML من الكاتب.
// التنسيق المتقدم (D202، spec/87) حقول اختيارية تُضاف إلى الكتل نفسها، فيبقى x نصاً بعريضه وتسطيره لمن لا يعرفها (التطبيق القديم):
//   r قطع النص بتنسيقها (مائل، شطب، حجم، لون وتظليل من ألوان الهوية)؛ align يمين/وسط/يسار/ضبط؛ ind إزاحة (والقوائم المتداخلة)؛
//   lh تباعد الأسطر؛ lv مستوى العنوان؛ hr خط فاصل وpb فاصل صفحة؛ وفي الجدول: m الخلايا المدموجة، وhd=0 بلا صف رأس، وcs تنسيق الخلايا.
import { BRAND } from './brand';
import { LETTER_FONTS, letterFontCss, type LetterFontKey } from './letter-fonts';

export type LetterAlign = 'center' | 'right' | 'left' | 'justify';
/** أحجام الخط المتاحة بالنقطة (pt) */
export const LETTER_SIZES = [10, 11, 12, 13, 14, 16, 18, 20, 24, 28, 32] as const;
/** ألوان النص: من الهوية البصرية فقط (CLAUDE.md) */
export const LETTER_COLORS = { navy: BRAND.navy, gold: BRAND.goldText, goldBright: BRAND.gold, ink: BRAND.ink, muted: BRAND.inkMuted } as const;
/** تظليل النص */
export const LETTER_HIGHLIGHTS = { goldSoft: BRAND.goldSoft, goldLight: BRAND.goldLight, navyLight: BRAND.navyLight } as const;
/** خلفية خلايا الجدول */
export const LETTER_CELL_BG = { gold: BRAND.gold, goldSoft: BRAND.goldSoft, navyLight: BRAND.navyLight, white: BRAND.white } as const;
export const LETTER_LINE_HEIGHTS = [1, 1.15, 1.5, 2] as const;
/**
 * ألوان قياسية في لوحة المحرّر (D218، بقرار المالك: لون النص وتظليله بأي لون في نص الكتاب وحده)، بعد ألوان الهوية.
 * اختصارات لا قيود: الكاتب يختار أي لون آخر من «لون مخصص».
 */
export const LETTER_STANDARD_TEXT_COLORS = ['#000000', '#404040', '#7f7f7f', '#c00000', '#ff0000', '#e36c09', '#ffc000', '#00b050', '#00875a', '#00b0f0', '#0070c0', '#002060', '#7030a0', '#c2185b'] as const;
export const LETTER_STANDARD_HIGHLIGHTS = ['#ffff00', '#fff59d', '#ffe0b2', '#ffcdd2', '#f8bbd0', '#e1bee7', '#c5cae9', '#b3e5fc', '#b2dfdb', '#c8e6c9', '#dcedc8', '#e0e0e0', '#00ff00', '#00ffff'] as const;
export const LETTER_MAX_INDENT = 4;
export type LetterColor = keyof typeof LETTER_COLORS;
export type LetterHighlight = keyof typeof LETTER_HIGHLIGHTS;
export type LetterCellBg = keyof typeof LETTER_CELL_BG;

/** قطعة نص بتنسيقها */
export interface LetterRun {
  x: string;
  b?: 1;
  u?: 1;
  i?: 1;
  s?: 1;
  z?: number;
  /** لون النص: لون من الهوية بمفتاحه، أو أي لون #rrggbb (D218) */
  c?: LetterColor | string;
  /** تظليل النص: من الهوية بمفتاحه، أو أي لون #rrggbb (D218) */
  hl?: LetterHighlight | string;
  /** الخط (D218): من قائمة ثابتة، والرسمي بلا مفتاح */
  f?: LetterFontKey;
}

/** لون حر بصيغة واحدة فقط (#rrggbb)، فلا يصل إلى style غير اللون */
export const isHexColor = (v: unknown): v is string => typeof v === 'string' && /^#[0-9a-fA-F]{6}$/.test(v);

/** الخطوط المستعملة في النص (تُضمَّن في ورقة الـPDF وحدها) */
export function usedLetterFonts(blocks: LetterBlock[]): LetterFontKey[] {
  const out = new Set<LetterFontKey>();
  const take = (runs?: LetterRun[]) => runs?.forEach((r) => r.f && Object.hasOwn(LETTER_FONTS, r.f) && out.add(r.f));
  for (const b of blocks) {
    if ('r' in b) take(b.r);
    if (b.t === 'tbl') b.cs?.forEach((c) => take(c.runs));
  }
  return [...out];
}
export interface LetterCellStyle {
  r: number;
  c: number;
  a?: 'right' | 'center' | 'left';
  bg?: LetterCellBg;
  /** نص الخلية المنسَّق (المائل واللون…)؛ rows يبقى نصها بعريضه وتسطيره */
  runs?: LetterRun[];
}
export type LetterTextBlock = { t: 'h' | 'p' | 'li' | 'ul'; x: string; align?: LetterAlign; r?: LetterRun[]; ind?: number; lh?: number; lv?: 1 | 2 | 3 };
export type LetterTableBlock = { t: 'tbl'; rows: string[][]; m?: [number, number, number, number][]; hd?: 0; cs?: LetterCellStyle[] };
export type LetterBlock = LetterTextBlock | LetterTableBlock | { t: 'img'; n: number } | { t: 'hr' | 'pb'; x: '' };

/** حدود النص (D143، ورُفعت مع الاستيراد من ملف spec/85): الجدول 300 صف و15 عموداً والخلية 500 حرف، و20 صورة للكتاب، و300 كتلة، والفقرة 4000 حرف */
export const LETTER_LIMITS = { rows: 300, cols: 15, cell: 500, images: 20, blocks: 300, text: 4000 } as const;

const ORDINALS = /^(أولاً|أولًا|اولا|ثانياً|ثانيًا|ثالثاً|ثالثًا|رابعاً|رابعًا|خامساً|خامسًا|سادساً|سادسًا|سابعاً|سابعًا|ثامناً|ثامنًا|تاسعاً|تاسعًا|عاشراً|عاشرًا)\s*[:：]/;
const IMG = /^\[\s*صورة\s*([0-9٠-٩]+)\s*\]$/;
const toLatin = (s: string) => s.replace(/[٠-٩]/g, (d) => String('٠١٢٣٤٥٦٧٨٩'.indexOf(d)));
const isRow = (l: string) => l.includes('|') && l.replace(/[|\s]/g, '').length > 0;
const cells = (l: string) => {
  const parts = l.split('|').map((c) => c.trim());
  if (l.trim().startsWith('|')) parts.shift();
  if (l.trim().endsWith('|')) parts.pop();
  return parts.slice(0, LETTER_LIMITS.cols);
};

export function parseLetterBody(text: string): LetterBlock[] {
  const lines = text.split(/\r?\n/).map((l) => l.trim());
  const out: LetterBlock[] = [];
  for (let i = 0; i < lines.length; i++) {
    const l = lines[i]!;
    if (!l) continue;
    if (isRow(l)) {
      const rows: string[][] = [];
      while (i < lines.length && lines[i] && isRow(lines[i]!)) {
        // سطر الفاصل في جداول ماركداون (---|---) يُتجاهَل
        if (!/^[|\s:-]+$/.test(lines[i]!)) rows.push(cells(lines[i]!));
        i++;
      }
      i--;
      if (rows.length) out.push({ t: 'tbl', rows: rows.slice(0, LETTER_LIMITS.rows) });
      continue;
    }
    const img = IMG.exec(l);
    if (img) {
      out.push({ t: 'img', n: Number(toLatin(img[1]!)) });
      continue;
    }
    if (l.startsWith('>> ')) {
      out.push({ t: 'p', x: l.slice(3).trim(), align: 'center' });
      continue;
    }
    if (l.startsWith('## ')) {
      out.push({ t: 'h', x: l.slice(3).trim() });
      continue;
    }
    if (ORDINALS.test(l)) {
      out.push({ t: 'h', x: l });
      continue;
    }
    if (l.startsWith('• ')) {
      out.push({ t: 'ul', x: l.slice(2).trim() });
      continue;
    }
    const li = /^(?:[-*]|[0-9٠-٩]+\s*[-.)])\s+(.*)$/.exec(l);
    if (li) {
      out.push({ t: 'li', x: li[1]!.trim() });
      continue;
    }
    out.push({ t: 'p', x: l });
  }
  return out;
}

export function letterBodyText(blocks: LetterBlock[]): string {
  return blocks
    .map((b, i) => {
      // جدولان متتاليان يفصلهما سطر فارغ، وإلا قُرئا جدولاً واحداً
      if (b.t === 'tbl') return (blocks[i - 1]?.t === 'tbl' ? '\n' : '') + b.rows.map((r) => `| ${r.join(' | ')} |`).join('\n');
      if (b.t === 'img') return `[صورة ${b.n}]`;
      if (b.t === 'li') return `- ${b.x}`;
      if (b.t === 'ul') return `• ${b.x}`;
      if (b.t === 'h') return ORDINALS.test(b.x) ? b.x : `## ${b.x}`;
      if (b.t === 'p') return b.align === 'center' ? `>> ${b.x}` : b.x;
      // الخط الفاصل وفاصل الصفحة لا يُكتبان نصاً
      return '';
    })
    .join('\n');
}

const esc = (s: unknown) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]!);

/** سطر نصي بعد التهريب: **عريض** و__تسطير__ */
export function inlineHtml(x: string): string {
  return esc(x)
    .replace(/\*\*(.+?)\*\*/g, '<b>$1</b>')
    .replace(/__(.+?)__/g, '<u>$1</u>');
}

export interface LetterImageSrc {
  src: string;
  width: 'full' | 'half';
  caption: string | null;
}

/** قطع النص المنسَّقة ← HTML (النص مهرَّب، والتنسيق أصناف من قائمة ثابتة لا قيم من الكاتب) */
export function runsHtml(runs: LetterRun[], opts: { sizes?: boolean } = {}): string {
  return runs
    .map((r) => {
      let h = esc(r.x);
      if (r.s) h = `<s>${h}</s>`;
      if (r.i) h = `<i>${h}</i>`;
      if (r.u) h = `<u>${h}</u>`;
      if (r.b) h = `<b>${h}</b>`;
      const cls = [
        opts.sizes !== false && r.z && (LETTER_SIZES as readonly number[]).includes(r.z) ? `lt-z${r.z}` : '',
        r.c && Object.hasOwn(LETTER_COLORS, r.c) ? `lt-c-${r.c}` : '',
        r.hl && Object.hasOwn(LETTER_HIGHLIGHTS, r.hl) ? `lt-hl-${r.hl}` : '',
        r.f && Object.hasOwn(LETTER_FONTS, r.f) ? `lt-f-${r.f}` : '',
      ].filter(Boolean);
      // اللون الحر (D218) بصيغة #rrggbb وحدها بعد التحقق
      const style = [isHexColor(r.c) ? `color:${r.c}` : '', isHexColor(r.hl) ? `background:${r.hl}` : ''].filter(Boolean);
      if (!cls.length && !style.length) return h;
      return `<span${cls.length ? ` class="${cls.join(' ')}"` : ''}${style.length ? ` style="${style.join(';')}"` : ''}>${h}</span>`;
    })
    .join('');
}

const textHtml = (b: { x: string; r?: LetterRun[] }) => (b.r?.length ? runsHtml(b.r) : inlineHtml(b.x));

/** أصناف الكتلة النصية: المحاذاة والإزاحة وتباعد الأسطر ومستوى العنوان */
function blockClass(b: LetterTextBlock, withIndent = true): string {
  const cls = [
    b.align && ['center', 'right', 'left', 'justify'].includes(b.align) ? `lt-${b.align}` : '',
    withIndent && b.ind && b.ind > 0 ? `lt-ind${Math.min(b.ind, LETTER_MAX_INDENT)}` : '',
    b.lh && (LETTER_LINE_HEIGHTS as readonly number[]).includes(b.lh) ? `lt-lh${String(b.lh).replace('.', '')}` : '',
    b.t === 'h' && b.lv && b.lv < 3 ? `lt-h${b.lv}` : '',
  ].filter(Boolean);
  return cls.length ? ` class="${cls.join(' ')}"` : '';
}

/** جدول الكتاب: الخلايا المدموجة (m) والرأس (hd) وتنسيق الخلايا (cs)؛ الخلية المغطاة بدمج لا تُرسم */
function tableHtml(b: LetterTableBlock): string {
  const width = Math.max(1, ...b.rows.map((r) => r.length));
  const covered = new Set<string>();
  const span = new Map<string, [number, number]>();
  for (const [r, c, rs, cs] of b.m ?? []) {
    if (rs < 1 || cs < 1 || (rs === 1 && cs === 1)) continue;
    span.set(`${r},${c}`, [rs, cs]);
    for (let i = r; i < r + rs; i++) for (let j = c; j < c + cs; j++) if (i !== r || j !== c) covered.add(`${i},${j}`);
  }
  const style = new Map((b.cs ?? []).map((s) => [`${s.r},${s.c}`, s]));
  const head = b.hd !== 0;
  const row = (cells: string[], r: number, tag: 'th' | 'td') =>
    `<tr>${Array.from({ length: width }, (_, c) => {
      const k = `${r},${c}`;
      if (covered.has(k)) return '';
      const [rs, cs] = span.get(k) ?? [1, 1];
      const st = style.get(k);
      const cls = [st?.a && ['right', 'center', 'left'].includes(st.a) ? `lt-${st.a}` : '', st?.bg && Object.hasOwn(LETTER_CELL_BG, st.bg) ? `lt-bg-${st.bg}` : ''].filter(Boolean);
      // حجم الخط في الجدول للملاءمة (LETTER_TABLE_FIT_JS) لا للكاتب
      const inner = st?.runs?.length ? runsHtml(st.runs, { sizes: false }) : inlineHtml(cells[c] ?? '');
      return `<${tag}${rs > 1 ? ` rowspan="${rs}"` : ''}${cs > 1 ? ` colspan="${cs}"` : ''}${cls.length ? ` class="${cls.join(' ')}"` : ''}>${inner}</${tag}>`;
    }).join('')}</tr>`;
  const [first, ...rest] = b.rows;
  // خط الجدول يُحسب عند الرسم (LETTER_TABLE_FIT_JS): أكبر خط يتسع به لعرض الصفحة
  return head
    ? `<table class="lt-tbl"><thead>${row(first ?? [], 0, 'th')}</thead><tbody>${rest.map((r, i) => row(r, i + 1, 'td')).join('')}</tbody></table>`
    : `<table class="lt-tbl lt-nohead"><tbody>${b.rows.map((r, i) => row(r, i, 'td')).join('')}</tbody></table>`;
}

/** HTML كتل النص للـPDF والمعاينة؛ الصورة بمصدرها من images (رقمها ← مصدرها)، وصورة بلا ملف تظهر مكاناً فارغاً بتنبيه */
export function letterBodyHtml(blocks: LetterBlock[], images: Map<number, LetterImageSrc> = new Map()): string {
  let out = '';
  // القوائم المتداخلة: البند بمستوى ind يفتح قائمة داخل البند الذي قبله
  const stack: { tag: 'ol' | 'ul'; open: boolean }[] = [];
  const closeTop = () => {
    const top = stack.pop()!;
    out += `${top.open ? '</li>' : ''}</${top.tag}>`;
  };
  const flush = () => {
    while (stack.length) closeTop();
  };
  for (const b of blocks) {
    if (b.t === 'li' || b.t === 'ul') {
      const tag = b.t === 'li' ? 'ol' : 'ul';
      const level = Math.min(Math.max(0, b.ind ?? 0), LETTER_MAX_INDENT);
      while (stack.length > level + 1) closeTop();
      if (stack.length === level + 1 && stack[stack.length - 1]!.tag !== tag) closeTop();
      while (stack.length < level + 1) {
        out += `<${tag}>`;
        stack.push({ tag, open: false });
      }
      const top = stack[stack.length - 1]!;
      if (top.open) out += '</li>';
      out += `<li${blockClass(b, false)}>${textHtml(b)}`;
      top.open = true;
      continue;
    }
    flush();
    if (b.t === 'h') out += `<h3${blockClass(b)}>${textHtml(b)}</h3>`;
    else if (b.t === 'p') out += `<p${blockClass(b)}>${textHtml(b)}</p>`;
    else if (b.t === 'hr') out += '<hr class="lt-hr">';
    else if (b.t === 'pb') out += '<div class="lt-pb"></div>';
    else if (b.t === 'tbl') out += tableHtml(b);
    else if (b.t === 'img') {
      const im = images.get(b.n);
      out += im
        ? `<figure class="lt-img lt-${im.width}"><img src="${esc(im.src)}" alt="">${im.caption ? `<figcaption>${esc(im.caption)}</figcaption>` : ''}</figure>`
        : `<p class="lt-missing">[صورة ${b.n} غير مرفوعة]</p>`;
    }
  }
  flush();
  return out;
}

/**
 * ملاءمة جداول نص الكتاب لعرض الصفحة (ملاحظة المالك 2026-11-28، على نهج D134): كل خلية بسطر واحد بلا التفاف،
 * والرأس سطران على الأكثر، بأكبر خط يتسع به الجدول لعرض الصفحة: يبدأ من خط الجدول (0.9 من خط الكتاب) وينزل ربع بكسل حتى 7px،
 * وإن لم يتسع حتى عندها التفّت خلاياه (lt-wrap) فلا يتجاوز الصفحة أبداً. كل جدول بخطه (الجدول القليل الأعمدة لا يصغر بسبب غيره).
 * نص JS عادي يُضمَّن في ورقة الـPDF (Chromium عبر Playwright) ويُشغَّل في المعاينة؛ width: عرض المنطقة الآمنة بالبكسل (يُقاس من أب الجدول إن غاب).
 * يُقاس كل جدول بعرض الصفحة نفسه (width ثابت أثناء القياس): نافذة Playwright عرضها 1280px لا عرض A4، فكان الجدول بعرض 100% منها
 * أعرض من الصفحة دائماً فينزل كل جدول إلى أصغر خط (ملاحظة المالك 2026-11-29 على معاينة كشف الرواتب).
 */
export const LETTER_TABLE_FIT_JS = `function sufraaFitTables(root, width) {
  var MIN = 7, STEP = 0.25;
  var tables = Array.prototype.slice.call(root.querySelectorAll('table.lt-tbl'));
  // عدد الأسطر: مواضع رؤوس المقاطع، وما تقارب منها (أقل من نصف الخط) سطر واحد (خطان مختلفان في سطر لا يُعدّان سطرين)
  function lines(el) {
    var r = document.createRange(); r.selectNodeContents(el);
    var rects = r.getClientRects(), tops = [], half = parseFloat(getComputedStyle(el).fontSize) / 2;
    for (var i = 0; i < rects.length; i++) if (rects[i].width > 0) tops.push(rects[i].top);
    tops.sort(function (a, b) { return a - b; });
    var n = tops.length ? 1 : 0;
    for (var j = 1; j < tops.length; j++) if (tops[j] - tops[j - 1] > half) n++;
    return n;
  }
  function fits(t, w) {
    if (t.getBoundingClientRect().width > w + 0.5) return false;
    var ths = t.querySelectorAll('th');
    for (var i = 0; i < ths.length; i++) if (lines(ths[i]) > 2) return false;
    return true;
  }
  // الجداول التالية مخفية أثناء القياس: جدول عريض لم يُضبط بعد يمطّ الخلية الحاوية فيُفسد قياس غيره
  tables.forEach(function (t) { t.style.fontSize = ''; t.classList.remove('lt-wrap'); t.style.display = 'none'; });
  tables.forEach(function (t) {
    t.style.display = '';
    var w = width || t.parentElement.clientWidth;
    var max = parseFloat(getComputedStyle(t).fontSize);
    t.style.width = w + 'px';
    var s = max;
    for (; s >= MIN; s -= STEP) { t.style.fontSize = s + 'px'; if (fits(t, w)) break; }
    if (s < MIN) { t.style.fontSize = MIN + 'px'; t.classList.add('lt-wrap'); }
    t.style.width = '';
  });
  // الجداول المتشابهة (العدد نفسه من الأعمدة، ككشوف المراكز) بخط واحد: أصغر ما احتاجه أحدها، فلا تختلف بين جدول وآخر
  var group = {};
  tables.forEach(function (t) { var k = t.rows[0] ? t.rows[0].cells.length : 0; var s = parseFloat(t.style.fontSize); if (!(k in group) || s < group[k]) group[k] = s; });
  tables.forEach(function (t) { var k = t.rows[0] ? t.rows[0].cells.length : 0; t.style.fontSize = group[k] + 'px'; });
}`;

/** عرض المنطقة الآمنة في ورقة الكتاب: A4 ناقص هامشي 18mm (letter-render) */
export const LETTER_CONTENT_WIDTH_PX = ((210 - 36) * 96) / 25.4;
/** جدول التوقيعات يتمدد 10mm في كل هامش (letter-render: table.sigs) */
export const LETTER_SIGS_WIDTH_PX = LETTER_CONTENT_WIDTH_PX + (20 * 96) / 25.4;

/**
 * اسم الموقّع وصفته سطر واحد دائماً (طلب المالك 2026-11-30): يُصغَّر خط الأسماء (ثم الصفات) بحجم موحّد للصف كله
 * حتى يتسع أطولها لخانته، لا أقل من 8pt. يُقاس الجدول بعرضه في الصفحة المطبوعة (width) لا بعرض نافذة Playwright.
 */
export const LETTER_SIG_FIT_JS = `function sufraaFitSigs(root, width) {
  var MIN = 8 * 96 / 72, STEP = 0.25;
  Array.prototype.slice.call(root.querySelectorAll('table.sigs')).forEach(function (t) {
    t.style.width = width + 'px';
    ['n', 't'].forEach(function (c) {
      var els = Array.prototype.slice.call(t.querySelectorAll('.' + c));
      if (!els.length) return;
      els.forEach(function (e) { e.style.fontSize = ''; });
      var s = parseFloat(getComputedStyle(els[0]).fontSize);
      var over = function () { return els.some(function (e) { return e.scrollWidth > e.clientWidth + 0.5; }); };
      while (s > MIN && over()) { s = Math.max(MIN, s - STEP); els.forEach(function (e) { e.style.fontSize = s + 'px'; }); }
    });
    t.style.width = '';
  });
}`;

/** أنماط الكتل الجديدة (الهوية البصرية): تُضاف إلى ورقة الـPDF والمعاينة */
export function letterBodyCss(c: { navy: string; gold: string; navyLight: string; inkMuted: string }): string {
  return `
.lt-center { text-align: center !important; }
ul { margin: 0 0 1.5mm; padding-inline-start: 8mm; list-style: disc; }
table.lt-tbl { width: 100%; border-collapse: collapse; margin: 1.5mm 0 2.5mm; font-size: 0.9em; line-height: 1.35; table-layout: auto; }
table.lt-tbl th { background: ${c.gold}; color: ${c.navy}; font-weight: 700; border: 0.3mm solid ${c.navy}; padding: 0.3em 0.35em; text-align: center; vertical-align: middle; line-height: 1.2; }
table.lt-tbl td { border: 0.3mm solid ${c.navy}; padding: 0.3em 0.35em; text-align: center; vertical-align: middle; color: ${c.navy}; font-weight: 400; white-space: nowrap; }
table.lt-tbl.lt-wrap td { white-space: normal; }
table.lt-tbl thead { display: table-header-group; }
table.lt-tbl tbody tr:nth-child(even) td { background: ${c.navyLight}; } table.lt-tbl tr { break-inside: avoid; }
figure.lt-img { margin: 2mm auto 3mm; text-align: center; break-inside: avoid; }
figure.lt-img img { max-width: 100%; max-height: 120mm; object-fit: contain; display: block; margin: 0 auto; }
figure.lt-half { width: 50%; } figure.lt-full { width: 100%; }
figure.lt-img figcaption { font-size: 0.8em; color: ${c.inkMuted}; margin-top: 1mm; }
.lt-missing { text-align: center; color: ${c.inkMuted}; border: 0.3mm dashed ${c.inkMuted}; padding: 3mm; }
${letterRichCss()}`;
}

/** أنماط التنسيق المتقدم (D202): أصناف ثابتة من قوائم الأحجام والألوان، لا قيم من الكاتب */
export function letterRichCss(): string {
  const rules = [
    '.lt-right { text-align: right !important; } .lt-left { text-align: left !important; } .lt-justify { text-align: justify !important; }',
    'h3.lt-h1 { font-size: 1.45em; } h3.lt-h2 { font-size: 1.2em; }',
    letterFontCss(),
    ...Array.from({ length: LETTER_MAX_INDENT }, (_, i) => `.lt-ind${i + 1} { padding-inline-start: ${(i + 1) * 8}mm; }`),
    ...LETTER_LINE_HEIGHTS.map((h) => `.lt-lh${String(h).replace('.', '')} { line-height: ${h + 0.3}; }`),
    ...LETTER_SIZES.map((z) => `.lt-z${z} { font-size: ${z}pt; }`),
    ...Object.entries(LETTER_COLORS).map(([k, v]) => `.lt-c-${k} { color: ${v}; }`),
    ...Object.entries(LETTER_HIGHLIGHTS).map(([k, v]) => `.lt-hl-${k} { background: ${v}; }`),
    ...Object.entries(LETTER_CELL_BG).map(([k, v]) => `table.lt-tbl td.lt-bg-${k}, table.lt-tbl th.lt-bg-${k} { background: ${v} !important; }`),
    `table.lt-tbl td.lt-right, table.lt-tbl th.lt-right { text-align: right; } table.lt-tbl td.lt-left, table.lt-tbl th.lt-left { text-align: left; }`,
    `table.lt-tbl.lt-nohead tbody tr:nth-child(even) td { background: ${BRAND.navyLight}; } table.lt-tbl.lt-nohead tbody tr:nth-child(odd) td { background: ${BRAND.white}; }`,
    `hr.lt-hr { border: 0; border-top: 0.4mm solid ${BRAND.navy}; margin: 3mm 0; }`,
    '.lt-pb { break-after: page; height: 0; }',
    // الترقيم بالأرقام في كل المستويات (الإزاحة تُظهر التفرّع)، والنقاط بأشكال مختلفة
    'ol ol, ol ol ol { list-style: decimal; } ul ul { list-style: circle; } ul ul ul { list-style: square; }',
    'ol, ul { margin-bottom: 1.5mm; } li > ol, li > ul { margin: 1mm 0 0; }',
  ];
  return rules.join('\n');
}

/** D266 (spec/111): «تنبيه» و«لفت نظر» لموظف؛ بياناته في meta تبنيها القاعدة */
export const NOTICE_KINDS = ['warning', 'attention'] as const;
export type NoticeKind = (typeof NOTICE_KINDS)[number];
export const NOTICE_TITLE: Record<NoticeKind, string> = { warning: 'تنبيه', attention: 'لفت نظر' };
export const isNoticeKind = (k: string): k is NoticeKind => (NOTICE_KINDS as readonly string[]).includes(k);
export interface NoticeMeta { target_user_id?: string | null; target_name?: string | null; center_id?: string | null; via_center_name?: string | null }
/** السطر تحت اسم الموظف؛ اسم المركز قد يبدأ بكلمة «مركز» فلا تُكرَّر */
export const viaLine = (center: string) => `بواسطة مدير ${/^(مركز|مراكز)\s/.test(center.trim()) ? '' : 'مركز '}${center.trim()}`;

export const LETTER_DEFAULTS = {
  title: 'تعميم إداري',
  greeting: 'السلام عليكم ورحمة الله وبركاته، وبعد:',
  closing: 'شاكرين لكم حسن تعاونكم.\nوالله ولي التوفيق.',
  issuer_line: 'إدارة أكاديمية سفراء القرآن',
};
