// PDF ← فقرات نص الكتاب (spec/85 §3.3، ق-1 (أ)): يُستخرج النص من طبقة النص (pdfjs) ويُجمَّع أسطراً بموضعها ثم فقرات بالمسافات بينها.
// الأسطر المكررة في أغلب الصفحات (ترويسة الملف وتذييله) وأرقام الصفحات تُحذف. PDF المصوَّر بالماسح لا نص فيه فيُبلَّغ به.
// الاستخراج تقريبي (لا بنية فقرات وجداول في PDF)، فيُنبَّه الكاتب لمراجعة المعاينة.
import { cleanText, IMPORT_LIMITS, ImportError, type ImportBlock, type ImportResult } from './types';

interface Item {
  str: string;
  x: number;
  y: number;
  w: number;
  h: number;
}
interface Line {
  text: string;
  y: number;
  h: number;
  minX: number;
  maxX: number;
}

type PdfJs = typeof import('pdfjs-dist/legacy/build/pdf.mjs');
let lib: Promise<PdfJs> | null = null;
/** pdfjs بلا Worker منفصل: وحدة الـWorker تُحمَّل في الخيط نفسه (globalThis.pdfjsWorker)، فتُضمَّن في الحزمة المستقلة */
function pdfjs(): Promise<PdfJs> {
  lib ??= (async () => {
    const worker = await import('pdfjs-dist/legacy/build/pdf.worker.mjs');
    (globalThis as { pdfjsWorker?: unknown }).pdfjsWorker = worker;
    return import('pdfjs-dist/legacy/build/pdf.mjs');
  })();
  return lib;
}

const ARABIC = /[؀-ۿݐ-ݿﭐ-﷿ﹰ-﻿]/g;
const LATIN = /[A-Za-z]/g;

/** يجمع عناصر الصفحة أسطراً: بالموضع العمودي، ثم من اليمين لليسار إن غلب العربي */
export function toLines(items: Item[]): Line[] {
  const sorted = items.filter((i) => i.str.trim()).sort((a, b) => b.y - a.y);
  const groups: Item[][] = [];
  for (const it of sorted) {
    const g = groups[groups.length - 1];
    const ref = g?.[0];
    if (ref && Math.abs(ref.y - it.y) <= Math.max(2, Math.min(ref.h, it.h) * 0.5)) g.push(it);
    else groups.push([it]);
  }
  return groups.map((g) => {
    const all = g.map((i) => i.str).join('');
    const rtl = (all.match(ARABIC)?.length ?? 0) >= (all.match(LATIN)?.length ?? 0);
    g.sort((a, b) => (rtl ? b.x - a.x : a.x - b.x));
    let text = '';
    g.forEach((it, i) => {
      if (i > 0) {
        const prev = g[i - 1]!;
        const gap = rtl ? prev.x - (it.x + it.w) : it.x - (prev.x + prev.w);
        if (gap > Math.max(1, it.h * 0.15) && !text.endsWith(' ') && !it.str.startsWith(' ')) text += ' ';
      }
      text += it.str;
    });
    const h = Math.max(...g.map((i) => i.h), 1);
    return { text: cleanText(text, true).trim(), y: g[0]!.y, h, minX: Math.min(...g.map((i) => i.x)), maxX: Math.max(...g.map((i) => i.x + i.w)) };
  });
}

const PAGE_NO = /^(?:[-–—\s]*\d+[-–—\s]*|(?:صفحة|الصفحة|page)\s*\d+(?:\s*(?:من|of|\/)\s*\d+)?|\d+\s*\/\s*\d+)$/i;
const BULLET = /^[•●▪◦■□➢►–-]\s*/;

/** أسطر الصفحات ← كتل: فقرة جديدة عند مسافة عمودية واضحة أو سطر قصير منتهٍ بعلامة وقف، وبند نقطي لما يبدأ بنقطة */
export function toBlocks(pages: Line[][]): ImportBlock[] {
  // ترويسة الملف وتذييله: سطر قصير يتكرر في 60% من الصفحات (3 صفحات فأكثر)
  const repeated = new Set<string>();
  if (pages.length >= 3) {
    const freq = new Map<string, number>();
    for (const p of pages) for (const t of new Set(p.map((l) => l.text))) freq.set(t, (freq.get(t) ?? 0) + 1);
    for (const [t, n] of freq) if (n >= Math.ceil(pages.length * 0.6) && t.length <= 120) repeated.add(t);
  }
  const out: ImportBlock[] = [];
  for (const lines of pages) {
    const kept = lines.filter((l) => l.text && !repeated.has(l.text) && !PAGE_NO.test(l.text));
    const width = Math.max(1, ...kept.map((l) => l.maxX - l.minX));
    let cur: { t: 'p' | 'ul'; parts: string[] } | null = null;
    const flush = () => {
      if (cur?.parts.length) out.push({ t: cur.t, x: cur.parts.join(' ') });
      cur = null;
    };
    kept.forEach((l, i) => {
      const prev = kept[i - 1];
      const gap = prev ? prev.y - l.y : 0;
      const bullet = BULLET.test(l.text) && l.text.replace(BULLET, '').length > 0;
      const prevEnds = prev ? /[.:؟?!؛]$/.test(prev.text) && prev.maxX - prev.minX < width * 0.85 : false;
      if (!cur || bullet || gap > Math.max(prev!.h, l.h) * 1.8 || prevEnds) {
        flush();
        cur = { t: bullet ? 'ul' : 'p', parts: [] };
      }
      cur!.parts.push(bullet ? l.text.replace(BULLET, '') : l.text);
    });
    flush();
  }
  return out;
}

export async function importPdf(buf: Buffer): Promise<ImportResult> {
  const { getDocument } = await pdfjs();
  let doc;
  try {
    doc = await getDocument({ data: new Uint8Array(buf), verbosity: 0, isEvalSupported: false, disableFontFace: true, useSystemFonts: false, stopAtErrors: false })
      .promise;
  } catch (e) {
    const name = (e as { name?: string }).name;
    throw new ImportError(name === 'PasswordException' ? 'الملف محمي بكلمة مرور: احفظه بلا كلمة مرور ثم استورده' : 'ليس ملف PDF سليماً');
  }
  try {
    const warnings = ['استخراج النص من PDF تقريبي: راجع ترتيب الكلمات والجداول في المعاينة قبل الحفظ'];
    const count = Math.min(doc.numPages, IMPORT_LIMITS.pdfPages);
    if (doc.numPages > count) warnings.push(`قُرئت أول ${count} صفحة من ${doc.numPages}`);
    const pages: Line[][] = [];
    for (let n = 1; n <= count; n++) {
      const page = await doc.getPage(n);
      const tc = await page.getTextContent();
      const items: Item[] = [];
      for (const it of tc.items) {
        if (!('str' in it)) continue;
        items.push({ str: it.str, x: it.transform[4], y: it.transform[5], w: it.width, h: it.height || Math.abs(it.transform[3]) || 10 });
      }
      pages.push(toLines(items));
      page.cleanup();
    }
    const blocks = toBlocks(pages);
    if (!blocks.length) {
      return {
        kind: 'pdf',
        blocks: [],
        images: [],
        warnings: ['لا نص قابل للاستخراج في الملف (صفحات مصوّرة بالماسح): انسخ النص يدوياً، أو أدرج الصفحات صوراً بزر «إدراج صورة»'],
      };
    }
    return { kind: 'pdf', blocks, images: [], warnings };
  } finally {
    await doc.destroy();
  }
}
