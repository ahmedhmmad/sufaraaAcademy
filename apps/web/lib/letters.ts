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
      // الجدول الكثير الأعمدة بخط أصغر ليتسع لعرض الصفحة (spec/85 ق-3)
      const dense = width > 11 ? ' lt-dense2' : width > 7 ? ' lt-dense' : '';
      out += `<table class="lt-tbl${dense}"><thead><tr>${pad(head ?? []).map((c) => `<th>${inlineHtml(c)}</th>`).join('')}</tr></thead><tbody>${rest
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

/** أنماط الكتل الجديدة (الهوية البصرية): تُضاف إلى ورقة الـPDF والمعاينة */
export function letterBodyCss(c: { navy: string; gold: string; navyLight: string; inkMuted: string }): string {
  return `
.lt-center { text-align: center !important; }
ul { margin: 0 0 1.5mm; padding-inline-start: 8mm; list-style: disc; }
table.lt-tbl { width: 100%; border-collapse: collapse; margin: 1.5mm 0 2.5mm; font-size: 0.9em; }
table.lt-tbl th { background: ${c.gold}; color: ${c.navy}; font-weight: 700; border: 0.3mm solid ${c.navy}; padding: 1mm 2mm; text-align: center; }
table.lt-tbl td { border: 0.3mm solid ${c.navy}; padding: 1mm 2mm; text-align: center; color: ${c.navy}; }
table.lt-tbl.lt-dense { font-size: 0.78em; } table.lt-tbl.lt-dense2 { font-size: 0.66em; }
table.lt-tbl.lt-dense th, table.lt-tbl.lt-dense td, table.lt-tbl.lt-dense2 th, table.lt-tbl.lt-dense2 td { padding: 0.6mm 0.8mm; }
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
