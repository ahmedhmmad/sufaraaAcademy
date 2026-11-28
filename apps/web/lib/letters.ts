// نص الكتاب الرسمي (D124، والتنسيق والصور D143): يُكتب سطراً لكل فقرة، ويُحوَّل إلى كتل يرسمها الـPDF والمعاينة:
//   «أولًا:» … «عاشرًا:» أو «## » ← عنوان قسم؛   «- » أو «1. » أو «١- » ← بند مرقّم؛   «• » ← بند نقطي؛
//   «>> » ← سطر في الوسط؛   «[صورة 2]» ← الصورة رقم 2 في مكانها؛   أسطر متتالية فيها «|» ← جدول (أول صف رأسه)؛
//   وداخل أي سطر: **عريض** و__تسطير__. وغير ذلك فقرة. النص يُهرَّب دائماً قبل التنسيق فلا HTML من الكاتب.
export type LetterBlock =
  | { t: 'h' | 'p' | 'li' | 'ul'; x: string; align?: 'center' }
  | { t: 'tbl'; rows: string[][] }
  | { t: 'img'; n: number };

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
      return b.align === 'center' ? `>> ${b.x}` : b.x;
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

/** HTML كتل النص للـPDF والمعاينة؛ الصورة بمصدرها من images (رقمها ← مصدرها)، وصورة بلا ملف تظهر مكاناً فارغاً بتنبيه */
export function letterBodyHtml(blocks: LetterBlock[], images: Map<number, LetterImageSrc> = new Map()): string {
  let out = '';
  let list: { tag: 'ol' | 'ul'; items: string[] } | null = null;
  const flush = () => {
    if (list) out += `<${list.tag}>${list.items.map((x) => `<li>${x}</li>`).join('')}</${list.tag}>`;
    list = null;
  };
  for (const b of blocks) {
    if (b.t === 'li' || b.t === 'ul') {
      const tag = b.t === 'li' ? 'ol' : 'ul';
      if (list && list.tag !== tag) flush();
      list ??= { tag, items: [] };
      list.items.push(inlineHtml(b.x));
      continue;
    }
    flush();
    if (b.t === 'h') out += `<h3${b.align === 'center' ? ' class="lt-center"' : ''}>${inlineHtml(b.x)}</h3>`;
    else if (b.t === 'p') out += `<p${b.align === 'center' ? ' class="lt-center"' : ''}>${inlineHtml(b.x)}</p>`;
    else if (b.t === 'tbl') {
      const [head, ...rest] = b.rows;
      const width = Math.max(...b.rows.map((r) => r.length));
      const pad = (r: string[]) => [...r, ...Array(width - r.length).fill('')];
      // خط الجدول يُحسب عند الرسم (LETTER_TABLE_FIT_JS): أكبر خط يتسع به لعرض الصفحة
      out += `<table class="lt-tbl"><thead><tr>${pad(head ?? []).map((c) => `<th>${inlineHtml(c)}</th>`).join('')}</tr></thead><tbody>${rest
        .map((r) => `<tr>${pad(r).map((c) => `<td>${inlineHtml(c)}</td>`).join('')}</tr>`)
        .join('')}</tbody></table>`;
    } else if (b.t === 'img') {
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
.lt-missing { text-align: center; color: ${c.inkMuted}; border: 0.3mm dashed ${c.inkMuted}; padding: 3mm; }`;
}

export const LETTER_DEFAULTS = {
  title: 'تعميم إداري',
  greeting: 'السلام عليكم ورحمة الله وبركاته، وبعد:',
  closing: 'شاكرين لكم حسن تعاونكم.\nوالله ولي التوفيق.',
  issuer_line: 'إدارة أكاديمية سفراء القرآن',
};
