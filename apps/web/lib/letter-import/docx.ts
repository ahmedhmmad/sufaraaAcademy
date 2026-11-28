// Word (.docx) ← كتل نص الكتاب (spec/85 §3.1): الفقرات والعناوين والعريض والتسطير والتوسيط والقوائم والجداول والصور.
// الترويسة والتذييل والألوان والخطوط والحواشي وصناديق النص لا تُنقل: الكتاب على ورق الأكاديمية بخطه وألوانه.
import type JSZip from 'jszip';
import { cleanText, IMPORT_LIMITS, ImportError, type ImportBlock, type ImportImage, type ImportResult } from './types';
import { findAll, findDeep, kid, kids, parseXml, type XNode } from './xml';
import { openZip, unzippedSize, zipText } from './zip';

const OFF = new Set(['0', 'false', 'off', 'none']);
const on = (x: XNode | undefined) => !!x && !OFF.has(x.a['w:val'] ?? '');

interface Seg {
  x: string;
  b: boolean;
  u: boolean;
}
type Piece = { line: Seg[] } | { img: string };

interface Ctx {
  zip: JSZip;
  rels: Map<string, string>;
  styles: Map<string, { heading: boolean; numId?: string; ilvl?: string }>;
  /** numId ← (المستوى ← نقطي؟) */
  bullets: Map<string, Map<string, boolean>>;
  images: ImportImage[];
  imageKeys: Map<string, number>;
  warn: { unsupported: number; big: number; extra: number; inTables: number };
}

/** سطر بعلامات التنسيق: **عريض** و__تسطير__، والفراغات خارج العلامات */
export function inlineMarks(segs: Seg[]): string {
  const merged: Seg[] = [];
  for (const s of segs) {
    const last = merged[merged.length - 1];
    if (last && last.b === s.b && last.u === s.u) last.x += s.x;
    else merged.push({ ...s });
  }
  return merged
    .map((s) => {
      const core = s.x.trim();
      if (!core) return s.x;
      const lead = /^\s*/.exec(s.x)![0];
      const trail = /\s*$/.exec(s.x)![0];
      let x = core;
      if (s.u) x = `__${x}__`;
      if (s.b) x = `**${x}**`;
      return lead + x + trail;
    })
    .join('')
    .replace(/\s+/g, ' ')
    .trim();
}

const plain = (segs: Seg[]) => segs.map((s) => s.x).join('').replace(/\s+/g, ' ').trim();

function blipId(x: XNode): string | undefined {
  // mc:AlternateContent يحمل الصورة مرتين (Choice وFallback): الأول يكفي
  return findDeep(x, 'a:blip')?.a['r:embed'] ?? findDeep(x, 'v:imagedata')?.a['r:id'];
}

/** يجمع نصوص الفقرة وصورها بالترتيب: سطر جديد عند w:br، وصورة قطعة مستقلة */
function collect(x: XNode, pieces: Piece[], fmt: { b: boolean; u: boolean } | null) {
  const cur = () => {
    const last = pieces[pieces.length - 1];
    if (last && 'line' in last) return last.line;
    const line: Seg[] = [];
    pieces.push({ line });
    return line;
  };
  for (const c of x.c) {
    switch (c.n) {
      case 'w:r': {
        const pr = kid(c, 'w:rPr');
        const f = { b: on(kid(pr, 'w:b')) || on(kid(pr, 'w:bCs')), u: on(kid(pr, 'w:u')) };
        collect(c, pieces, f);
        break;
      }
      case 'w:t':
        if (fmt) cur().push({ x: cleanText(c.c.map((t) => t.t ?? '').join('')), ...fmt });
        break;
      case 'w:tab':
        if (fmt) cur().push({ x: ' ', ...fmt });
        break;
      case 'w:noBreakHyphen':
        if (fmt) cur().push({ x: '-', ...fmt });
        break;
      case 'w:br':
      case 'w:cr':
        if (fmt && !['page', 'column'].includes(c.a['w:type'] ?? '')) pieces.push({ line: [] });
        break;
      case 'w:drawing':
      case 'w:pict':
      case 'w:object':
      case 'mc:AlternateContent': {
        const id = blipId(c);
        if (id) pieces.push({ img: id });
        break;
      }
      case 'm:oMath':
      case 'm:oMathPara':
        cur().push({ x: cleanText(findAll(c, 'm:t').map((t) => t.c.map((y) => y.t ?? '').join('')).join('')), b: false, u: false });
        break;
      case 'w:hyperlink':
      case 'w:ins':
      case 'w:smartTag':
      case 'w:customXml':
      case 'w:fldSimple':
      case 'w:bdo':
      case 'w:dir':
        collect(c, pieces, fmt);
        break;
      case 'w:sdt':
        collect(kid(c, 'w:sdtContent') ?? c, pieces, fmt);
        break;
      default:
        // w:del (المحذوف في تتبع التغييرات) وw:instrText (رموز الحقول) وw:pPr وw:rPr وصناديق النص تُتجاهل
        break;
    }
  }
}

async function imageFor(ctx: Ctx, rid: string): Promise<number | null> {
  const known = ctx.imageKeys.get(rid);
  if (known) return known;
  const target = ctx.rels.get(rid);
  if (!target) return null;
  const path = target.startsWith('/') ? target.slice(1) : `word/${target}`.replace(/[^/]+\/\.\.\//g, '');
  const ext0 = path.split('.').pop()!.toLowerCase();
  const ext = ext0 === 'jpeg' ? 'jpg' : ext0;
  if (ext !== 'png' && ext !== 'jpg' && ext !== 'webp') {
    ctx.warn.unsupported++;
    return null;
  }
  const f = ctx.zip.file(path);
  if (!f) return null;
  if (unzippedSize(f) > IMPORT_LIMITS.image) {
    ctx.warn.big++;
    return null;
  }
  if (ctx.images.length >= IMPORT_LIMITS.images) {
    ctx.warn.extra++;
    return null;
  }
  const k = ctx.images.length + 1;
  ctx.images.push({ k, ext, mime: ext === 'jpg' ? 'image/jpeg' : ext === 'png' ? 'image/png' : 'image/webp', data: await f.async('base64') });
  ctx.imageKeys.set(rid, k);
  return k;
}

async function paragraph(p: XNode, ctx: Ctx, out: ImportBlock[]) {
  const pr = kid(p, 'w:pPr');
  const style = ctx.styles.get(kid(pr, 'w:pStyle')?.a['w:val'] ?? '');
  const numPr = kid(pr, 'w:numPr');
  const numId = kid(numPr, 'w:numId')?.a['w:val'] ?? style?.numId;
  const ilvl = kid(numPr, 'w:ilvl')?.a['w:val'] ?? style?.ilvl ?? '0';
  const list = numId && numId !== '0' ? (ctx.bullets.get(numId)?.get(ilvl) ? 'ul' : 'li') : null;
  const center = kid(pr, 'w:jc')?.a['w:val'] === 'center';

  const pieces: Piece[] = [];
  collect(p, pieces, null);
  const lines = pieces.filter((x): x is { line: Seg[] } => 'line' in x && plain(x.line).length > 0);
  const single = lines.length === 1 && pieces.every((x) => 'line' in x);
  for (const piece of pieces) {
    if ('img' in piece) {
      const k = await imageFor(ctx, piece.img);
      if (k) out.push({ t: 'img', k });
      continue;
    }
    const text = plain(piece.line);
    if (!text) continue;
    const allBold = piece.line.filter((s) => s.x.trim()).every((s) => s.b);
    if (style?.heading || (!list && !center && single && allBold && text.length <= 80)) out.push({ t: 'h', x: text });
    else if (list) out.push({ t: list, x: inlineMarks(piece.line) });
    else out.push(center ? { t: 'p', x: inlineMarks(piece.line), align: 'center' } : { t: 'p', x: inlineMarks(piece.line) });
  }
}

/** نص الخلية بلا تنسيق (الجدول برأس ذهبي موحّد)؛ الجداول المتداخلة تُسطَّح نصاً */
function cellText(tc: XNode, ctx: Ctx): string {
  const parts: string[] = [];
  const walk = (x: XNode) => {
    for (const c of x.c) {
      if (c.n === 'w:p') {
        const pieces: Piece[] = [];
        collect(c, pieces, null);
        if (pieces.some((y) => 'img' in y)) ctx.warn.inTables++;
        const t = pieces.map((y) => ('line' in y ? plain(y.line) : '')).filter(Boolean).join(' ');
        if (t) parts.push(t);
      } else if (c.n === 'w:tbl' || c.n === 'w:tr' || c.n === 'w:tc' || c.n === 'w:sdt' || c.n === 'w:sdtContent' || c.n === 'w:customXml') walk(c);
    }
  };
  walk(tc);
  return parts.join(' ');
}

function table(tbl: XNode, ctx: Ctx): ImportBlock | null {
  const rows: string[][] = [];
  const trs = kids(tbl, 'w:tr').concat(kids(tbl, 'w:sdt').flatMap((s) => kids(kid(s, 'w:sdtContent'), 'w:tr')));
  for (const tr of trs) {
    const row: string[] = [];
    const tcs = tr.c.flatMap((c) => (c.n === 'w:tc' ? [c] : c.n === 'w:sdt' ? kids(kid(c, 'w:sdtContent'), 'w:tc') : []));
    for (const tc of tcs) {
      const pr = kid(tc, 'w:tcPr');
      const span = Math.max(1, Math.min(60, Number(kid(pr, 'w:gridSpan')?.a['w:val'] ?? 1) || 1));
      const vm = kid(pr, 'w:vMerge');
      // الخلية المدمجة عمودياً تُترك فارغة تحت أولاها، والمدمجة أفقياً تملأ أعمدتها بخلايا فارغة
      row.push(vm && vm.a['w:val'] !== 'restart' ? '' : cellText(tc, ctx));
      for (let i = 1; i < span; i++) row.push('');
    }
    if (row.some((c) => c)) rows.push(row);
  }
  // سطر عنوان فوق الجدول (خلية واحدة مدمجة على عرضه) يصير عنوانه، وسطر الرؤوس بعده رأسَ الجدول
  const titles: string[] = [];
  while (rows.length > 1 && rows[0]!.length > 1 && rows[0]!.filter((c) => c).length === 1 && rows[1]!.filter((c) => c).length >= 2) {
    titles.push(rows.shift()!.find((c) => c)!);
  }
  if (!rows.length) return null;
  return titles.length ? { t: 'tbl', rows, title: titles.join(' — '), heading: true } : { t: 'tbl', rows };
}

async function body(x: XNode, ctx: Ctx, out: ImportBlock[]) {
  for (const c of x.c) {
    if (c.n === 'w:p') await paragraph(c, ctx, out);
    else if (c.n === 'w:tbl') {
      const t = table(c, ctx);
      if (t) out.push(t);
    } else if (c.n === 'w:sdt') await body(kid(c, 'w:sdtContent') ?? c, ctx, out);
    else if (c.n === 'w:customXml') await body(c, ctx, out);
  }
}

export async function importDocx(buf: Buffer): Promise<ImportResult> {
  const zip = await openZip(buf);
  const docXml = await zipText(zip, 'word/document.xml');
  if (!docXml) throw new ImportError('ليس ملف Word سليماً');
  const doc = parseXml(docXml);

  const rels = new Map<string, string>();
  const relXml = await zipText(zip, 'word/_rels/document.xml.rels');
  if (relXml) for (const r of findAll(parseXml(relXml), 'Relationship')) if (r.a.TargetMode !== 'External' && r.a.Id && r.a.Target) rels.set(r.a.Id, r.a.Target);

  const styles: Ctx['styles'] = new Map();
  const stylesXml = await zipText(zip, 'word/styles.xml');
  if (stylesXml) {
    for (const s of findAll(parseXml(stylesXml), 'w:style')) {
      if (s.a['w:type'] !== 'paragraph' || !s.a['w:styleId']) continue;
      const name = (kid(s, 'w:name')?.a['w:val'] ?? '').toLowerCase();
      const pPr = kid(s, 'w:pPr');
      const lvl = kid(pPr, 'w:outlineLvl')?.a['w:val'];
      const numPr = kid(pPr, 'w:numPr');
      styles.set(s.a['w:styleId'], {
        heading: /^(heading [1-3]|title)$/.test(name) || lvl === '0' || lvl === '1' || lvl === '2',
        numId: kid(numPr, 'w:numId')?.a['w:val'],
        ilvl: kid(numPr, 'w:ilvl')?.a['w:val'],
      });
    }
  }

  const bullets: Ctx['bullets'] = new Map();
  const numXml = await zipText(zip, 'word/numbering.xml');
  if (numXml) {
    const n = parseXml(numXml);
    const abstract = new Map<string, Map<string, boolean>>();
    for (const a of findAll(n, 'w:abstractNum')) {
      const lv = new Map<string, boolean>();
      for (const l of kids(a, 'w:lvl')) lv.set(l.a['w:ilvl'] ?? '0', kid(l, 'w:numFmt')?.a['w:val'] === 'bullet');
      abstract.set(a.a['w:abstractNumId'] ?? '', lv);
    }
    for (const num of findAll(n, 'w:num')) {
      const lv = abstract.get(kid(num, 'w:abstractNumId')?.a['w:val'] ?? '');
      if (lv && num.a['w:numId']) bullets.set(num.a['w:numId'], lv);
    }
  }

  const ctx: Ctx = { zip, rels, styles, bullets, images: [], imageKeys: new Map(), warn: { unsupported: 0, big: 0, extra: 0, inTables: 0 } };
  const blocks: ImportBlock[] = [];
  const b = findDeep(doc, 'w:body');
  if (b) await body(b, ctx, blocks);

  const warnings: string[] = [];
  if (ctx.warn.unsupported) warnings.push(`${ctx.warn.unsupported} صورة بصيغة غير مدعومة (المدعوم JPG وPNG وWEBP) لم تُستورد`);
  if (ctx.warn.big) warnings.push(`${ctx.warn.big} صورة أكبر من 8 ميجابايت لم تُستورد`);
  if (ctx.warn.extra) warnings.push(`${ctx.warn.extra} صورة فوق الحد (${IMPORT_LIMITS.images}) لم تُستورد`);
  if (ctx.warn.inTables) warnings.push('صور داخل خلايا الجداول لا تُستورد');
  if (!blocks.length) warnings.push('لم يوجد نص في الملف');
  return { kind: 'docx', blocks, images: ctx.images, warnings };
}
