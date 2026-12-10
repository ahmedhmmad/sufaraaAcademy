// رسم الكتاب الرسمي PDF على الخادم (D124): ورق الأكاديمية الرسمي (A4 عمودي) بترويسته وذيله وسطر الاتصال من الإعدادات،
// وخط Times New Roman (وإن لم يكن على الخادم فـ Amiri أقرب الخطوط العربية الحرة إليه)، والرقم والتاريخ الميلادي والهجري،
// والموقّعون بأسمائهم وصفاتهم وصورة توقيع من اعتمد فقط، وباركود رمز التحقق في الزاوية. يُطبع بـ Chromium كما الشهادات.
import { readFile } from 'node:fs/promises';
import { signerDisplay } from '@/lib/honorific';
import path from 'node:path';
import { code128Svg } from '@/lib/barcode128';
import { BRAND } from '@/lib/brand';
import { footerItems, type AcademyContacts } from '@/lib/contacts';
import { CONTACT_ICON_D } from '@/lib/contact-icons';
import { hijriLine } from '@/lib/date-line';
import { readCertFile } from './cert-files';
import { readArchiveFile } from './archive-files';
import { LETTER_CONTENT_WIDTH_PX, LETTER_SIG_FIT_JS, LETTER_SIGS_WIDTH_PX, LETTER_TABLE_FIT_JS, letterBodyCss, letterBodyHtml, usedLetterFonts, isNoticeKind, viaLine, type LetterBlock, type LetterImageSrc, type NoticeKind, type NoticeMeta } from '@/lib/letters';
import { letterFontFaceCss, letterFontFiles } from '@/lib/letter-fonts';

export interface MinutesMeta {
  meeting_date?: string | null;
  start_time?: string | null;
  end_time?: string | null;
  place?: string | null;
  attendees?: { name: string; user_id?: string | null }[];
  absentees?: { name: string }[];
  agenda?: string[];
  decisions?: { x: string; owner?: string | null; due?: string | null }[];
}

export type { LetterBlock };
export interface LetterRenderData {
  id: string;
  kind: 'circular' | 'letter' | 'minutes' | NoticeKind;
  /** حقول المحضر (spec/43)، أو الموظف المعني في التنبيه ولفت النظر (D266) */
  meta?: (MinutesMeta & NoticeMeta) | null;
  title: string;
  subject: string | null;
  addressee: string | null;
  greeting: string | null;
  body: LetterBlock[];
  /** صور النص (D143): رقمها في النص ← ملفها */
  images?: { n: number; file_key: string; file_mime: string; width: 'full' | 'half'; caption: string | null }[];
  closing: string | null;
  issuer_line: string | null;
  ref_number: string;
  issued_on: string;
  verify_code: string;
  signers: { name: string; title: string; signed_at: string | null; signature_key: string | null; user_id?: string | null; honorific?: string | null }[];
  /** معاينة مسودة: علامة «مسودة» ولا باركود ولا رقم (D124) */
  preview?: boolean;
}

const esc = (s: unknown) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]!);
const dataUri = (b: Buffer, ext: string) => `data:image/${ext === 'jpg' ? 'jpeg' : ext};base64,${b.toString('base64')}`;

/** 18/11/2026م (سطر عربي: الصيغة بالشرطات المائلة لا تنقلب) */
export function gregorianLine(iso: string): string {
  const [y, m, d] = iso.slice(0, 10).split('-');
  return `${d}/${m}/${y}م`;
}
export { hijriLine };

function footerHtml(contacts: AcademyContacts | null): string {
  const items = footerItems(contacts);
  if (!items.length) return '';
  return `<div class="contacts">${items
    .map((it, i) => {
      const svg = `<svg viewBox="0 0 24 24" width="13" height="13" fill="#fff"><path d="${CONTACT_ICON_D[it.key]}"/></svg>`;
      return `${i ? '<span class="sep"></span>' : ''}<span class="ci"><span class="ic">${svg}</span><span dir="${it.ltr ? 'ltr' : 'rtl'}">${esc(it.value)}</span></span>`;
    })
    .join('')}</div>`;
}

/** «من 16:00 إلى 18:00» (الصيغة بالشرطة تنقلب في سطر عربي) */
const timeRange = (a?: string | null, b?: string | null) => (a && b ? `من ${a} إلى ${b}` : a ? `الساعة ${a}` : '');

/** صدر المحضر: بيانات الاجتماع، والحاضرون والمعتذرون، وجدول الأعمال (والمناقشات بعده من نص الكتاب) */
function minutesTopHtml(m: MinutesMeta): string {
  const info: [string, string][] = [];
  if (m.meeting_date) info.push(['التاريخ', gregorianLine(m.meeting_date)]);
  const t = timeRange(m.start_time, m.end_time);
  if (t) info.push(['الوقت', t]);
  if (m.place) info.push(['المكان', m.place]);
  const names = (xs?: { name: string }[]) => (xs ?? []).map((x) => esc(x.name)).filter(Boolean).join('، ');
  return `${info.length ? `<table class="minfo"><tr>${info.map(([k, v]) => `<td><b>${k} : </b>${esc(v)}</td>`).join('')}</tr></table>` : ''}
  ${m.attendees?.length ? `<p><b class="lbl">الحاضرون (${m.attendees.length}) : </b>${names(m.attendees)}</p>` : ''}
  ${m.absentees?.length ? `<p><b class="lbl">المعتذرون : </b>${names(m.absentees)}</p>` : ''}
  ${m.agenda?.length ? `<h3>جدول الأعمال</h3><ol>${m.agenda.map((a) => `<li>${esc(a)}</li>`).join('')}</ol>` : ''}`;
}

/** القرارات والتوصيات: جدول برأس ذهبي ونص كحلي وتظليل متناوب (هوية الأكاديمية) */
function decisionsHtml(m: MinutesMeta): string {
  const ds = (m.decisions ?? []).filter((d) => d.x?.trim());
  if (!ds.length) return '';
  const withOwner = ds.some((d) => d.owner || d.due);
  return `<h3>القرارات والتوصيات</h3><table class="decisions"><thead><tr><th style="width:9mm">م</th><th>القرار أو التوصية</th>${withOwner ? '<th style="width:38mm">المسؤول</th><th style="width:26mm">الموعد</th>' : ''}</tr></thead><tbody>${ds
    .map((d, i) => `<tr><td class="c">${i + 1}</td><td>${esc(d.x)}</td>${withOwner ? `<td class="c">${esc(d.owner ?? '')}</td><td class="c">${d.due ? esc(gregorianLine(d.due)) : ''}</td>` : ''}</tr>`)
    .join('')}</tbody></table>`;
}

/** صور النص مضمَّنة في الملف نفسه (data URI)، فتصير جزءاً من بصمة PDF المختوم */
async function bodyImages(d: LetterRenderData): Promise<Map<number, LetterImageSrc>> {
  const m = new Map<number, LetterImageSrc>();
  for (const im of d.images ?? []) {
    try {
      const b = await readArchiveFile(im.file_key);
      m.set(im.n, { src: `data:${im.file_mime};base64,${b.toString('base64')}`, width: im.width, caption: im.caption });
    } catch {
      // ملف مفقود: يظهر مكانه تنبيه في المعاينة، والإصدار يرفضه في القاعدة إن لم يكن له صف
    }
  }
  return m;
}

export interface LetterFont { regular: { data: Buffer; ext: string } | null; bold: { data: Buffer; ext: string } | null }
const FONT_MIME: Record<string, string> = { ttf: 'font/ttf', otf: 'font/otf', woff: 'font/woff', woff2: 'font/woff2' };
const fontFace = (f: { data: Buffer; ext: string }, weight: number) =>
  `@font-face { font-family: 'LetterFont'; font-weight: ${weight}; src: url(data:${FONT_MIME[f.ext] ?? 'font/ttf'};base64,${f.data.toString('base64')}); }`;

/**
 * صفحات متعددة (طلب المالك 2026-11-18): الورق الرسمي والذيل والباركود عناصر ثابتة (position: fixed) فيكررها Chromium في كل
 * صفحة مطبوعة، والنص داخل جدول بصفّين فارغين في رأسه وذيله يتكرران في كل صفحة، فيبقى النص في المنطقة الآمنة بين ترويسة الورق وذيله.
 */
export async function letterHtml(d: LetterRenderData, verifyUrl: string, contacts: AcademyContacts | null, font: LetterFont | null = null, size = 14, barcodePage: number | null = null): Promise<string> {
  const bg = dataUri(await readFile(path.join(process.cwd(), 'public', 'letterhead-a4-blank.webp')), 'webp');
  const barcode = d.preview ? '' : code128Svg(d.verify_code, { module: 0.24, height: 9, color: BRAND.navy });
  const signers = await Promise.all(
    d.signers.map(async (s) => ({ ...s, img: s.signature_key ? dataUri(await readCertFile('sig', s.signature_key), s.signature_key.split('.').pop()!) : null })),
  );
  // خطوط النص المختارة (D218): ملفات الخطوط المستعملة وحدها مضمَّنة في الورقة، فلا تعتمد الطباعة على الشبكة
  const usedFonts = usedLetterFonts(d.body);
  // D266: اسم الموظف المعني (أو المخاطَب المكتوب) وتحته «بواسطة مدير مركزه»، وخانة توقيعه بعد الموقّعين بالشكل نفسه
  const notice = isNoticeKind(d.kind) ? d.meta : null;
  const addressee = d.addressee || (notice?.target_name ? `الأخ/ ${notice.target_name}` : null);
  const fontFiles = new Map<string, string>();
  for (const k of usedFonts)
    for (const f of letterFontFiles(k)) fontFiles.set(f.file, `data:font/woff2;base64,${(await readFile(path.join(process.cwd(), 'public', 'fonts', 'letter', f.file))).toString('base64')}`);
  const faces = [
    font?.regular ? fontFace(font.regular, 400) : '',
    font?.bold ? fontFace(font.bold, 700) : '',
    letterFontFaceCss(usedFonts, (file) => fontFiles.get(file)!),
  ].join('\n');
  return `<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8">
<link href="https://fonts.googleapis.com/css2?family=Amiri:wght@400;700&display=block" rel="stylesheet">
<style>
${faces}
@page { size: A4; margin: 0; }
* { box-sizing: border-box; -webkit-print-color-adjust: exact; print-color-adjust: exact; }
html, body { margin: 0; }
body { font-family: ${font?.regular ? "'LetterFont', " : ''}'Times New Roman', Amiri, serif; color: ${BRAND.ink}; font-size: ${size}pt; line-height: 1.7; }
.bg { position: fixed; top: 0; left: 0; width: 210mm; height: 297mm; z-index: -1; }
table.flow { width: 100%; border-collapse: collapse; }
table.flow > tbody > tr > td, table.flow > thead > tr > td, table.flow > tfoot > tr > td { padding: 0 18mm; }
.top-space { height: 70mm; } .bottom-space { height: 42mm; }
.meta { display: flex; justify-content: space-between; font-size: 11.5pt; font-weight: 700; color: ${BRAND.navy}; margin-bottom: 3mm; }
.meta b { color: ${BRAND.goldText}; }
h1 { text-align: center; font-size: 20pt; margin: 0; color: ${BRAND.navy}; }
.subject { text-align: center; font-size: 15pt; font-weight: 700; margin: 1mm 0 4mm; color: ${BRAND.navy}; }
.to { font-weight: 700; margin: 0 0 1mm; }
.greet { font-weight: 700; margin: 0 0 2mm; }
h3 { font-size: ${size + 0.5}pt; margin: 3mm 0 1mm; color: ${BRAND.navy}; break-after: avoid; }
p { margin: 0 0 1.5mm; text-align: justify; }
ol { margin: 0 0 1.5mm; padding-inline-start: 8mm; } li { margin-bottom: 1mm; text-align: justify; }
.closing { margin-top: 3mm; white-space: pre-line; }
.issuer { text-align: center; font-weight: 700; margin-top: 4mm; color: ${BRAND.navy}; }
${letterBodyCss({ navy: BRAND.navy, gold: BRAND.gold, navyLight: BRAND.navyLight, inkMuted: BRAND.inkMuted })}
table.minfo { width: 100%; border-collapse: collapse; margin: 0 0 2mm; font-size: 12.5pt; } table.minfo td { border: 0.3mm solid ${BRAND.navy}; padding: 1mm 2mm; text-align: center; color: ${BRAND.navy}; }
table.minfo b, .lbl { color: ${BRAND.goldText}; }
table.decisions { width: 100%; border-collapse: collapse; margin: 1mm 0 2mm; font-size: 12.5pt; }
table.decisions th { background: ${BRAND.gold}; color: ${BRAND.navy}; font-weight: 700; border: 0.3mm solid ${BRAND.navy}; padding: 1mm 2mm; }
table.decisions td { border: 0.3mm solid ${BRAND.navy}; padding: 1mm 2mm; vertical-align: top; } table.decisions td.c { text-align: center; }
table.decisions tbody tr:nth-child(even) td { background: ${BRAND.navyLight}; } table.decisions tr { break-inside: avoid; }
/* اسم الموقّع وصفته سطر واحد دائماً (طلب المالك 2026-11-30): الجدول يتمدد 10mm في كل هامش، وما بقي أعرض من خانته يُصغَّر خطه بـLETTER_SIG_FIT_JS */
table.sigs { width: calc(100% + 20mm); margin: 5mm -10mm 0; border-collapse: collapse; table-layout: fixed; }
table.sigs .t, table.sigs .n { white-space: nowrap; }
table.sigwrap { width: 100%; border-collapse: collapse; } table.sigwrap > tbody > tr > td { padding: 0; }
table.sigwrap tr, table.sigs tr { break-inside: avoid; page-break-inside: avoid; }
table.sigs td { padding: 0 2mm; text-align: center; vertical-align: top; line-height: 1.4; }
table.sigs .t { font-weight: 700; color: ${BRAND.goldText}; } table.sigs .n { font-weight: 700; color: ${BRAND.navy}; }
table.sigs img { height: 16mm; max-width: 45mm; object-fit: contain; display: block; margin: 0.5mm auto; } table.sigs .gap { height: 7mm; }
.verify { position: absolute; left: 14mm; text-align: center; font-family: Tajawal, Amiri, sans-serif; font-size: 7pt; line-height: 1.3; color: ${BRAND.inkMuted}; }
.verify svg { display: block; margin: 0 auto 0.5mm; }
.draftmark { position: fixed; top: 140mm; left: 0; width: 210mm; text-align: center; transform: rotate(-30deg); font-size: 44pt; font-weight: 700; color: rgba(185, 28, 28, 0.13); pointer-events: none; }
.contacts { position: fixed; top: 280mm; left: 10mm; right: 10mm; height: 10mm; display: flex; align-items: center; justify-content: center; gap: 2mm; font-family: Tajawal, Amiri, sans-serif; font-size: 8pt; font-weight: 700; line-height: 1; color: ${BRAND.navy}; }
.contacts .ci { display: flex; align-items: center; gap: 1.5mm; } .contacts .sep { width: 1px; height: 5mm; background: ${BRAND.navy}; margin: 0 1.5mm; }
.contacts .ic { width: 6.5mm; height: 6.5mm; border-radius: 50%; display: flex; align-items: center; justify-content: center; background: linear-gradient(120deg, ${BRAND.goldLight}, ${BRAND.gold}, ${BRAND.goldDark}); }
</style></head><body>
<img class="bg" src="${bg}" alt="">
<table class="flow">
<thead><tr><td><div class="top-space"></div></td></tr></thead>
<tfoot><tr><td><div class="bottom-space"></div></td></tr></tfoot>
<tbody><tr><td>
  <div class="meta"><span><b>الرقم : </b><bdi dir="ltr">${esc(d.ref_number)}</bdi></span><span><b>التاريخ : </b>${esc(gregorianLine(d.issued_on))} الموافق ${esc(hijriLine(d.issued_on))}</span></div>
  <h1>${esc(d.title)}</h1>
  ${d.subject ? `<div class="subject">${esc(d.subject)}</div>` : ''}
  ${addressee ? `<p class="to">${esc(addressee)}</p>` : ''}
  ${notice?.via_center_name ? `<p class="to">${esc(viaLine(notice.via_center_name))}</p>` : ''}
  ${d.greeting ? `<p class="greet">${esc(d.greeting)}</p>` : ''}
  ${d.kind === 'minutes' && d.meta ? minutesTopHtml(d.meta) : ''}
  ${d.kind === 'minutes' && d.body.length ? '<h3>المناقشات</h3>' : ''}${letterBodyHtml(d.body, await bodyImages(d))}
  ${d.kind === 'minutes' && d.meta ? decisionsHtml(d.meta) : ''}
  <div>
    <table class="sigwrap"><tr><td>${d.closing ? `<div class="closing">${esc(d.closing)}</div>` : ''}${d.issuer_line ? `<div class="issuer">${esc(d.issuer_line)}</div>` : ''}
    <table class="sigs"><tr>${notice?.target_name ? `<td><div class="t">للعلم والاستلام</div><div class="n">${esc(notice.target_name)}</div><div class="gap"></div></td>` : ''}${signers
      .map((s) => `<td><div class="t">${esc(s.title)}</div><div class="n">${esc(signerDisplay(s.name, s.honorific))}</div>${s.img ? `<img src="${s.img}" alt="">` : '<div class="gap"></div>'}</td>`)
      .join('')}</tr></table></td></tr></table>
  </div>
</td></tr></tbody>
</table>
${d.preview ? `<div class="draftmark">مسودة للمعاينة — غير معتمدة</div>` : ''}
${barcodePage && !d.preview ? `<div class="verify" style="top: ${(barcodePage - 1) * 297 + 259}mm">${barcode}<bdi dir="ltr">${esc(d.verify_code)}</bdi></div>` : ''}
${footerHtml(contacts)}
<script>${LETTER_TABLE_FIT_JS}
${LETTER_SIG_FIT_JS}
(function () { var f = function () { sufraaFitTables(document, ${LETTER_CONTENT_WIDTH_PX}); sufraaFitSigs(document, ${LETTER_SIGS_WIDTH_PX}); }; f(); if (document.fonts) document.fonts.ready.then(f); })();</script>
</body></html>`;
}

/** عدد صفحات ملف PDF */
export function pdfPageCount(pdf: Uint8Array): number {
  return (Buffer.from(pdf).toString('latin1').match(/\/Type\s*\/Page(?![s\w])/g) ?? []).length;
}

/** كشف توقيعات الاطلاع (D131): على ورق الأكاديمية نفسه، بعنوان الكتاب ورقمه، وجدول (م، الاسم، الصفة، تاريخ الاطلاع، التوقيع) */
export interface AckSheetData {
  kind: string; title: string; subject: string | null; ref_number: string | null; issued_on: string | null; verify_code: string | null;
  rows: { name: string; title: string; acknowledged_at: string | null; opened_at: string | null; signature_key: string | null }[];
}
export async function ackSheetHtml(d: AckSheetData, contacts: AcademyContacts | null, font: LetterFont | null = null): Promise<string> {
  const bg = dataUri(await readFile(path.join(process.cwd(), 'public', 'letterhead-a4-blank.webp')), 'webp');
  const rows = await Promise.all(
    d.rows.map(async (r) => ({ ...r, img: r.acknowledged_at && r.signature_key ? dataUri(await readCertFile('sig', r.signature_key).catch(() => Buffer.alloc(0)), r.signature_key.split('.').pop()!) : null })),
  );
  const kind = ({ minutes: 'محضر الاجتماع', letter: 'الكتاب', warning: 'التنبيه', attention: 'لفت النظر' } as Record<string, string>)[d.kind] ?? 'التعميم';
  const day = (iso: string | null) => (iso ? gregorianLine(iso.slice(0, 10)) : '');
  const faces = [font?.regular ? fontFace(font.regular, 400) : '', font?.bold ? fontFace(font.bold, 700) : ''].join('\n');
  const done = rows.filter((r) => r.acknowledged_at).length;
  return `<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8">
<link href="https://fonts.googleapis.com/css2?family=Amiri:wght@400;700&display=block" rel="stylesheet">
<style>
${faces}
@page { size: A4; margin: 0; }
* { box-sizing: border-box; -webkit-print-color-adjust: exact; print-color-adjust: exact; }
html, body { margin: 0; }
body { font-family: ${font?.regular ? "'LetterFont', " : ''}'Times New Roman', Amiri, serif; color: ${BRAND.ink}; font-size: 12.5pt; line-height: 1.6; }
.bg { position: fixed; top: 0; left: 0; width: 210mm; height: 297mm; z-index: -1; }
table.flow { width: 100%; border-collapse: collapse; }
table.flow > tbody > tr > td, table.flow > thead > tr > td, table.flow > tfoot > tr > td { padding: 0 18mm; }
.top-space { height: 70mm; } .bottom-space { height: 42mm; }
h1 { text-align: center; font-size: 18pt; margin: 0 0 1mm; color: ${BRAND.navy}; }
.sub { text-align: center; font-weight: 700; color: ${BRAND.navy}; margin-bottom: 1mm; }
.meta { text-align: center; font-size: 11pt; color: ${BRAND.inkMuted}; margin-bottom: 4mm; } .meta b { color: ${BRAND.goldText}; }
table.acks { width: 100%; border-collapse: collapse; }
table.acks th { background: ${BRAND.gold}; color: ${BRAND.navy}; font-weight: 700; border: 0.3mm solid ${BRAND.navy}; padding: 1.5mm 2mm; }
table.acks td { border: 0.3mm solid ${BRAND.navy}; padding: 1mm 2mm; vertical-align: middle; color: ${BRAND.navy}; height: 15mm; }
table.acks td.c { text-align: center; } table.acks tbody tr:nth-child(even) td { background: ${BRAND.navyLight}; } table.acks tr { break-inside: avoid; }
table.acks img { height: 12mm; max-width: 40mm; object-fit: contain; display: block; margin: 0 auto; }
.e { font-size: 9pt; color: ${BRAND.inkMuted}; }
.contacts { position: fixed; top: 280mm; left: 10mm; right: 10mm; height: 10mm; display: flex; align-items: center; justify-content: center; gap: 2mm; font-family: Tajawal, Amiri, sans-serif; font-size: 8pt; font-weight: 700; line-height: 1; color: ${BRAND.navy}; }
.contacts .ci { display: flex; align-items: center; gap: 1.5mm; } .contacts .sep { width: 1px; height: 5mm; background: ${BRAND.navy}; margin: 0 1.5mm; }
.contacts .ic { width: 6.5mm; height: 6.5mm; border-radius: 50%; display: flex; align-items: center; justify-content: center; background: linear-gradient(120deg, ${BRAND.goldLight}, ${BRAND.gold}, ${BRAND.goldDark}); }
</style></head><body>
<img class="bg" src="${bg}" alt="">
<table class="flow">
<thead><tr><td><div class="top-space"></div></td></tr></thead>
<tfoot><tr><td><div class="bottom-space"></div></td></tr></tfoot>
<tbody><tr><td>
  <h1>كشف الاطلاع على ${kind}</h1>
  <div class="sub">«${esc(d.title)}»${d.subject ? ` ${esc(d.subject)}` : ''}</div>
  <div class="meta"><b>الرقم : </b><bdi dir="ltr">${esc(d.ref_number ?? '')}</bdi>${d.issued_on ? ` · <b>تاريخه : </b>${esc(gregorianLine(d.issued_on))}` : ''} · <b>أقرّ </b>${done} من ${rows.length}</div>
  <table class="acks">
    <thead><tr><th style="width:9mm">م</th><th>الاسم</th><th style="width:40mm">الصفة</th><th style="width:30mm">تاريخ الاطلاع</th><th style="width:44mm">التوقيع</th></tr></thead>
    <tbody>${rows
      .map((r, i) => `<tr><td class="c">${i + 1}</td><td><b>${esc(r.name)}</b></td><td class="c">${esc(r.title)}</td><td class="c">${r.acknowledged_at ? esc(day(r.acknowledged_at)) : r.opened_at ? '<span class="e">فتحه ولم يُقرّ</span>' : '<span class="e">لم يطّلع</span>'}</td><td class="c">${r.img ? `<img src="${r.img}" alt="">` : r.acknowledged_at ? '<span class="e">أقرّ إلكترونياً</span>' : ''}</td></tr>`)
      .join('')}</tbody>
  </table>
</td></tr></tbody>
</table>
${footerHtml(contacts)}
</body></html>`;
}
