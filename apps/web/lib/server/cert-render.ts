// رسم الشهادة PDF على الخادم (D91-1، D91-2): HTML بهوية الأكاديمية (أفقي A4، إطار ذهبي، كحلي، الشعار، Tajawal)
// يُطبع بـ Chromium خفي (playwright-core). صور التوقيعات تُقرأ من مجلدها على الخادم وتُضمَّن في الملف وحده (AC-8.6).
import { readFile } from 'node:fs/promises';
import { signerDisplay } from '@/lib/honorific';
import path from 'node:path';
import QRCode from 'qrcode';
import { BRAND } from '@/lib/brand';
import { readCertFile } from './cert-files';

export interface RenderData {
  id: string;
  serial: string;
  verify_code: string;
  student: string;
  center: string;
  center_code: string;
  created_at: string;
  template: { kind: string; title: string; body: string; background_key: string | null };
  data: Record<string, string | number | null>;
  signatures: { title: string; name: string; signature_key: string | null; signed_at: string | null; user_id?: string | null; honorific?: string | null }[];
}

const esc = (s: unknown) =>
  String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]!);

/** اللقب الافتراضي قبل اسم الموقّع في الشهادة (طلب المالك 2026-12-08)؛ ومن ضبط لقبه بنفسه (D127) يُطبع لقبه */
export const DEFAULT_HONORIFIC = 'أ.';

const KIND_AR: Record<string, string> = { course_completion: 'إتمام دورة', khatm: 'ختم القرآن الكريم', juz_pass: 'اجتياز جزء', honor: 'تكريم', ijazah: 'إجازة', program_completion: 'إنهاء برنامج' };

/** سطر النوع تحت العنوان، ويُحذف إن كان العنوان يذكره («شهادة إتمام دورة» لا يُتبع بـ«إتمام دورة») */
export function kindLine(title: string, kind: string): string {
  const label = KIND_AR[kind] ?? '';
  const norm = (s: string) => s.replace(/[ًٌٍَُِّْـ]/g, '').replace(/[أإآ]/g, 'ا');
  return !label || norm(title).includes(norm(label)) ? '' : `<div class="kind">${esc(label)}</div>`;
}

/** يملأ متغيرات النص: {student} {course} {exam} {program} {next_program} {juz} {grade} {score} {center} {date} {reason} {birth_place}
 *  وصيغ الجنس (spec/104): {student_word} الطالب/الطالبة، {born} المولود/المولودة، {completed} أتمّ/أتمّت، {passed} اجتاز/اجتازت، {got} حصل/حصلت.
 *  إن غاب مكان الميلاد يُحذف مقطع «و{born} في {birth_place}» كله */
export function fillBody(body: string, d: RenderData, issuedAt: Date): string {
  const female = d.data.gender === 'f';
  const birthPlace = String(d.data.birth_place ?? '').trim();
  const vars: Record<string, string> = {
    student: d.student,
    course: String(d.data.course ?? ''),
    exam: String(d.data.exam ?? ''),
    program: String(d.data.program ?? ''),
    next_program: String(d.data.next_program ?? ''),
    juz: d.data.juz === null || d.data.juz === undefined ? '' : String(d.data.juz),
    grade: String(d.data.grade ?? ''),
    score: d.data.score === null || d.data.score === undefined ? '' : String(d.data.score),
    center: d.center,
    reason: String(d.data.reason ?? ''),
    birth_place: birthPlace,
    date: issuedAt.toLocaleDateString('ar-EG', { year: 'numeric', month: 'long', day: 'numeric' }),
  };
  const words: Record<string, string> = {
    student_word: female ? 'الطالبة' : 'الطالب',
    born: female ? 'المولودة' : 'المولود',
    completed: female ? 'أتمّت' : 'أتمّ',
    passed: female ? 'اجتازت' : 'اجتاز',
    got: female ? 'حصلت' : 'حصل',
  };
  const text = birthPlace ? body : body.replace(/[\s،,]*و?\{born\}\s+في\s+\{birth_place\}/g, '').replace(/[\s،,]*\{birth_place\}/g, '');
  return esc(text).replace(/\{(\w+)\}/g, (m, k: string) => (k in words ? words[k]! : k in vars ? `<b>${esc(vars[k])}</b>` : m));
}

async function dataUri(file: Buffer, ext: string) {
  const mime = ext === 'jpg' || ext === 'jpeg' ? 'image/jpeg' : ext === 'png' ? 'image/png' : 'image/webp';
  return `data:${mime};base64,${file.toString('base64')}`;
}

export async function certificateHtml(d: RenderData, issuedAt: Date, verifyUrl: string): Promise<string> {
  const logo = await dataUri(await readFile(path.join(process.cwd(), 'public', 'logo-224.webp')), 'webp');
  const bg = d.template.background_key ? await dataUri(await readCertFile('sig', d.template.background_key), d.template.background_key.split('.').pop()!) : null;
  const qr = await QRCode.toString(verifyUrl, { type: 'svg', margin: 0, color: { dark: BRAND.navy, light: '#0000' } });
  const sigs = await Promise.all(
    d.signatures.map(async (s) => ({
      ...s,
      img: s.signature_key ? await dataUri(await readCertFile('sig', s.signature_key), s.signature_key.split('.').pop()!) : null,
    })),
  );
  return `<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8">
<link rel="preconnect" href="https://fonts.googleapis.com"><link href="https://fonts.googleapis.com/css2?family=Tajawal:wght@400;700;800&display=block" rel="stylesheet">
<style>
@page { size: A4 landscape; margin: 0; }
* { box-sizing: border-box; -webkit-print-color-adjust: exact; print-color-adjust: exact; }
body { margin: 0; font-family: Tajawal, 'Noto Naskh Arabic', sans-serif; color: ${BRAND.ink}; }
.page { width: 297mm; height: 210mm; position: relative; background: ${BRAND.white}; overflow: hidden; }
.bg { position: absolute; inset: 0; width: 100%; height: 100%; object-fit: cover; }
.frame { position: absolute; inset: 9mm; border: 2.5mm solid ${BRAND.gold}; outline: 0.6mm solid ${BRAND.navy}; outline-offset: -4.5mm; }
.corner { position: absolute; width: 22mm; height: 22mm; border: 1mm solid ${BRAND.goldDark}; }
.c1 { top: 15mm; right: 15mm; border-left: 0; border-bottom: 0; } .c2 { top: 15mm; left: 15mm; border-right: 0; border-bottom: 0; }
.c3 { bottom: 15mm; right: 15mm; border-left: 0; border-top: 0; } .c4 { bottom: 15mm; left: 15mm; border-right: 0; border-top: 0; }
.content { position: absolute; inset: 22mm 28mm; display: flex; flex-direction: column; align-items: center; text-align: center; }
.logo { height: 28mm; }
.academy { font-size: 15pt; font-weight: 800; color: ${BRAND.navy}; margin-top: 2mm; }
.title { font-size: 32pt; font-weight: 800; color: ${BRAND.navy}; margin: 5mm 0 1mm; }
.kind { font-size: 12pt; font-weight: 700; color: ${BRAND.goldText}; letter-spacing: .5mm; }
.rule { width: 70mm; height: 1mm; background: linear-gradient(90deg, ${BRAND.goldLight}, ${BRAND.gold}, ${BRAND.goldDark}); margin: 4mm 0 6mm; border-radius: 1mm; }
.body { font-size: 17pt; line-height: 1.9; max-width: 210mm; }
.body b { color: ${BRAND.navy}; }
.sigs { margin-top: auto; margin-bottom: 20mm; display: flex; gap: 10mm; justify-content: center; align-items: flex-end; width: 100%; }
.sig { min-width: 48mm; font-size: 11pt; } .sig img { height: 16mm; display: block; margin: 0 auto; }
.sig .line { font-weight: 700; color: ${BRAND.navy}; margin-top: 0.5mm; }
.sig .slot { height: 16mm; margin-top: 1mm; }
.sig .t { color: ${BRAND.goldText}; font-weight: 700; }
.foot { position: absolute; bottom: 15mm; left: 22mm; right: 22mm; display: flex; justify-content: space-between; align-items: flex-end; font-size: 9pt; color: ${BRAND.inkMuted}; }
.qr { width: 22mm; height: 22mm; } .qr svg { width: 100%; height: 100%; }
.serial { font-weight: 700; color: ${BRAND.navy}; direction: ltr; }
</style></head><body><div class="page">
${bg ? `<img class="bg" src="${bg}">` : '<div class="frame"></div><div class="corner c1"></div><div class="corner c2"></div><div class="corner c3"></div><div class="corner c4"></div>'}
<div class="content">
  <img class="logo" src="${logo}">
  <div class="academy">أكاديمية سفراء القرآن</div>
  <div class="title">${esc(d.template.title)}</div>
  ${kindLine(d.template.title, d.template.kind)}
  <div class="rule"></div>
  <div class="body">${fillBody(d.template.body, d, issuedAt)}</div>
  <div class="sigs">${sigs
    .map(
      (s) => `<div class="sig"><div class="t">${esc(s.title)}</div><div class="line">${esc(signerDisplay(s.name, s.honorific?.trim() || DEFAULT_HONORIFIC))}</div><div class="slot">${s.img ? `<img src="${s.img}">` : ''}</div></div>`,
    )
    .join('')}</div>
</div>
<div class="foot">
  <div>الرقم: <span class="serial">${esc(d.serial)}</span><br>تاريخ الإصدار: ${esc(issuedAt.toLocaleDateString('ar-EG'))} · ${esc(d.center)}</div>
  <div class="qr">${qr}</div>
</div>
</div></body></html>`;
}

/** متصفح Chromium مشترك يُعاد تشغيله إن انقطع: إطلاقه في كل طلب كان يستغرق ثوانٍ، والرسالة الواحدة تُرسم 2–5 مرات */
let sharedBrowser: Promise<import('playwright-core').Browser> | null = null;
function getBrowser() {
  if (!sharedBrowser) {
    sharedBrowser = import('playwright-core')
      .then(({ chromium }) => chromium.launch({ executablePath: process.env.CHROMIUM_PATH || undefined, args: ['--no-sandbox'] }))
      .then((b) => {
        b.on('disconnected', () => (sharedBrowser = null));
        return b;
      })
      .catch((e) => {
        sharedBrowser = null;
        throw e;
      });
  }
  return sharedBrowser;
}

const fontCache = new Map<string, { body: Buffer; headers: Record<string, string>; status: number }>();

/** يطبع HTML إلى PDF بـ Chromium خفي. CHROMIUM_PATH اختياري (وإلا متصفح playwright المثبَّت) */
export async function htmlToPdf(html: string, landscape = true): Promise<Uint8Array> {
  const browser = await getBrowser();
  const ctx = await browser.newContext();
  try {
    // الخطوط من Google Fonts: كانت تُنزَّل من جديد في كل رسم (سياق جديد بلا كاش)؛ نحفظها في الذاكرة مرة واحدة
    await ctx.route(/^https:\/\/fonts\.(googleapis|gstatic)\.com\//, async (route) => {
      const url = route.request().url();
      let hit = fontCache.get(url);
      if (!hit) {
        const res = await route.fetch();
        if (!res.ok()) return route.fulfill({ response: res });
        hit = { body: await res.body(), headers: res.headers(), status: res.status() };
        fontCache.set(url, hit);
      }
      return route.fulfill(hit);
    });
    const page = await ctx.newPage();
    await page.setContent(html, { waitUntil: 'networkidle', timeout: 30000 });
    await page.evaluate(() => document.fonts.ready);
    return await page.pdf({ format: 'A4', landscape, printBackground: true, preferCSSPageSize: true });
  } finally {
    await ctx.close();
  }
}
