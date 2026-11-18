// رسم الكتاب الرسمي PDF على الخادم (D124): ورق الأكاديمية الرسمي (A4 عمودي) بترويسته وذيله وسطر الاتصال من الإعدادات،
// وخط Times New Roman (وإن لم يكن على الخادم فـ Amiri أقرب الخطوط العربية الحرة إليه)، والرقم والتاريخ الميلادي والهجري،
// والموقّعون بأسمائهم وصفاتهم وصورة توقيع من اعتمد فقط، ورمز QR إلى صفحة التحقق. يُطبع بـ Chromium كما الشهادات.
import { readFile } from 'node:fs/promises';
import path from 'node:path';
import QRCode from 'qrcode';
import { BRAND } from '@/lib/brand';
import { footerItems, type AcademyContacts } from '@/lib/contacts';
import { CONTACT_ICON_D } from '@/lib/contact-icons';
import { readCertFile } from './cert-files';

export interface LetterBlock { t: 'h' | 'p' | 'li'; x: string }
export interface LetterRenderData {
  id: string;
  kind: 'circular' | 'letter';
  title: string;
  subject: string | null;
  addressee: string | null;
  greeting: string | null;
  body: LetterBlock[];
  closing: string | null;
  issuer_line: string | null;
  ref_number: string;
  issued_on: string;
  verify_code: string;
  signers: { name: string; title: string; signed_at: string | null; signature_key: string | null }[];
}

const esc = (s: unknown) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]!);
const dataUri = (b: Buffer, ext: string) => `data:image/${ext === 'jpg' ? 'jpeg' : ext};base64,${b.toString('base64')}`;

/** 18/11/2026م (سطر عربي: الصيغة بالشرطات المائلة لا تنقلب) */
export function gregorianLine(iso: string): string {
  const [y, m, d] = iso.slice(0, 10).split('-');
  return `${d}/${m}/${y}م`;
}
/** التاريخ الهجري (أم القرى): 28 جمادى الأولى 1448هـ */
export function hijriLine(iso: string): string {
  const dt = new Date(`${iso.slice(0, 10)}T12:00:00Z`);
  const parts = new Intl.DateTimeFormat('ar-SA-u-ca-islamic-umalqura-nu-latn', { day: 'numeric', month: 'long', year: 'numeric', timeZone: 'UTC' }).formatToParts(dt);
  const get = (t: string) => parts.find((p) => p.type === t)?.value ?? '';
  return `${get('day')} ${get('month')} ${get('year')}هـ`;
}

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

function bodyHtml(blocks: LetterBlock[]): string {
  let out = '';
  let list: string[] = [];
  const flush = () => {
    if (list.length) out += `<ol>${list.map((x) => `<li>${esc(x)}</li>`).join('')}</ol>`;
    list = [];
  };
  for (const b of blocks) {
    if (b.t === 'li') { list.push(b.x); continue; }
    flush();
    out += b.t === 'h' ? `<h3>${esc(b.x)}</h3>` : `<p>${esc(b.x)}</p>`;
  }
  flush();
  return out;
}

export async function letterHtml(d: LetterRenderData, verifyUrl: string, contacts: AcademyContacts | null): Promise<string> {
  const bg = dataUri(await readFile(path.join(process.cwd(), 'public', 'letterhead-a4-blank.webp')), 'webp');
  const qr = await QRCode.toString(verifyUrl, { type: 'svg', margin: 0, color: { dark: BRAND.navy, light: '#0000' } });
  const signers = await Promise.all(
    d.signers.map(async (s) => ({ ...s, img: s.signature_key ? dataUri(await readCertFile('sig', s.signature_key), s.signature_key.split('.').pop()!) : null })),
  );
  return `<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8">
<link href="https://fonts.googleapis.com/css2?family=Amiri:wght@400;700&display=block" rel="stylesheet">
<style>
@page { size: A4; margin: 0; }
* { box-sizing: border-box; -webkit-print-color-adjust: exact; print-color-adjust: exact; }
body { margin: 0; font-family: 'Times New Roman', Amiri, serif; color: ${BRAND.ink}; }
.page { position: relative; width: 210mm; min-height: 297mm; background: url('${bg}') top center / 210mm 297mm no-repeat; }
.safe { padding: 70mm 18mm 34mm; font-size: 14pt; line-height: 1.75; }
.meta { display: flex; justify-content: space-between; font-size: 11.5pt; font-weight: 700; color: ${BRAND.navy}; margin-bottom: 4mm; }
.meta b { color: ${BRAND.goldText}; }
h1 { text-align: center; font-size: 20pt; margin: 0; color: ${BRAND.navy}; }
.subject { text-align: center; font-size: 15pt; font-weight: 700; margin: 1mm 0 4mm; color: ${BRAND.navy}; }
.to { font-weight: 700; margin: 0 0 1mm; }
.greet { font-weight: 700; margin: 0 0 2mm; }
h3 { font-size: 14.5pt; margin: 3mm 0 1mm; color: ${BRAND.navy}; }
p { margin: 0 0 1.5mm; text-align: justify; }
ol { margin: 0 0 1.5mm; padding-inline-start: 8mm; } li { margin-bottom: 1mm; text-align: justify; }
.closing { margin-top: 3mm; white-space: pre-line; }
.issuer { text-align: center; font-weight: 700; margin-top: 4mm; color: ${BRAND.navy}; }
.sigs { display: flex; justify-content: space-around; gap: 6mm; margin-top: 6mm; text-align: center; break-inside: avoid; }
.sig { flex: 1; } .sig .t { font-weight: 700; color: ${BRAND.goldText}; } .sig .n { font-weight: 700; color: ${BRAND.navy}; }
.sig img { height: 18mm; max-width: 45mm; object-fit: contain; display: block; margin: 1mm auto; } .sig .gap { height: 18mm; }
.verify { position: absolute; bottom: 20mm; left: 18mm; display: flex; align-items: center; gap: 3mm; font-size: 8.5pt; color: ${BRAND.inkMuted}; }
.verify .qr { width: 20mm; height: 20mm; } .verify .qr svg { width: 100%; height: 100%; }
.contacts { position: absolute; top: 280mm; left: 10mm; right: 10mm; height: 10mm; display: flex; align-items: center; justify-content: center; gap: 2mm; font-family: Tajawal, Amiri, sans-serif; font-size: 8pt; font-weight: 700; color: ${BRAND.navy}; }
.contacts .ci { display: flex; align-items: center; gap: 1.5mm; } .contacts .sep { width: 1px; height: 5mm; background: ${BRAND.navy}; margin: 0 1.5mm; }
.contacts .ic { width: 6.5mm; height: 6.5mm; border-radius: 50%; display: flex; align-items: center; justify-content: center; background: linear-gradient(120deg, ${BRAND.goldLight}, ${BRAND.gold}, ${BRAND.goldDark}); }
</style></head><body><div class="page">
<div class="safe">
  <div class="meta"><span><b>الرقم : </b><bdi dir="ltr">${esc(d.ref_number)}</bdi></span><span><b>التاريخ : </b>${esc(gregorianLine(d.issued_on))} الموافق ${esc(hijriLine(d.issued_on))}</span></div>
  <h1>${esc(d.title)}</h1>
  ${d.subject ? `<div class="subject">${esc(d.subject)}</div>` : ''}
  ${d.addressee ? `<p class="to">${esc(d.addressee)}</p>` : ''}
  ${d.greeting ? `<p class="greet">${esc(d.greeting)}</p>` : ''}
  ${bodyHtml(d.body)}
  ${d.closing ? `<div class="closing">${esc(d.closing)}</div>` : ''}
  ${d.issuer_line ? `<div class="issuer">${esc(d.issuer_line)}</div>` : ''}
  <div class="sigs">${signers
    .map((s) => `<div class="sig"><div class="t">${esc(s.title)}</div>${s.img ? `<img src="${s.img}" alt="">` : '<div class="gap"></div>'}<div class="n">${esc(s.name)}</div></div>`)
    .join('')}</div>
</div>
<div class="verify"><div class="qr">${qr}</div><div>للتحقق من الكتاب<br><bdi dir="ltr">${esc(d.ref_number)}</bdi></div></div>
${footerHtml(contacts)}
</div></body></html>`;
}
