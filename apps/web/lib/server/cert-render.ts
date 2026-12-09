// رسم الشهادة PDF على الخادم (D91-1، D91-2): HTML بهوية الأكاديمية (أفقي A4، ترويسة بالشعار والتاريخين الهجري والميلادي، اسم الطالب في شريط ذهبي ناعم، توقيعات في أعمدة متساوية، حافة زخرفية، Tajawal)
// يُطبع بـ Chromium خفي (playwright-core). صور التوقيعات تُقرأ من مجلدها على الخادم وتُضمَّن في الملف وحده (AC-8.6).
import { readFile } from 'node:fs/promises';
import { signerDisplay } from '@/lib/honorific';
import path from 'node:path';
import QRCode from 'qrcode';
import { BRAND } from '@/lib/brand';
import { gregorianDayLine, hijriLine } from '@/lib/date-line';
import { readCertFile } from './cert-files';

export interface RenderData {
  id: string;
  serial: string;
  verify_code: string;
  student: string;
  center: string;
  center_code: string;
  /** قسم الشهادة: نوع حلقة اختبارها/دورتها (hifz | course)؛ وإن غاب فبحسب نوع القالب */
  department?: 'hifz' | 'course' | null;
  created_at: string;
  template: { kind: string; title: string; body: string; background_key: string | null };
  data: Record<string, string | number | null>;
  signatures: { title: string; name: string; signature_key: string | null; signed_at: string | null; user_id?: string | null; honorific?: string | null }[];
}

const esc = (s: unknown) =>
  String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]!);

/** اللقب الافتراضي قبل اسم الموقّع في الشهادة (طلب المالك 2026-12-08)؛ ومن ضبط لقبه بنفسه (D127) يُطبع لقبه */
export const DEFAULT_HONORIFIC = 'أ.';

const normAr = (s: string) => s.replace(/[ًٌٍَُِّْـ]/g, '').replace(/[أإآ]/g, 'ا').replace(/\s+/g, ' ').trim();

const KIND_AR: Record<string, string> = { course_completion: 'إتمام دورة', khatm: 'ختم القرآن الكريم', juz_pass: 'اجتياز جزء', honor: 'تكريم', ijazah: 'إجازة', program_completion: 'إنهاء برنامج' };

/** سطر النوع تحت العنوان، ويُحذف إن كان العنوان يذكره («شهادة إتمام دورة» لا يُتبع بـ«إتمام دورة») */
export function kindLine(title: string, kind: string): string {
  const label = KIND_AR[kind] ?? '';
  const norm = (s: string) => s.replace(/[ًٌٍَُِّْـ]/g, '').replace(/[أإآ]/g, 'ا');
  return !label || norm(title).includes(norm(label)) ? '' : `<div class="kind">${esc(label)}</div>`;
}

/** يملأ متغيرات النص: {student} {course} {exam} {program} {next_program} {juz} {grade} {score} {center} {date} {reason} {birth_place} {birth_date} {country} (الافتراضي غزة)
 *  وصيغ الجنس (spec/104): {student_word} الطالب/الطالبة، {born} المولود/المولودة، {completed} أتمّ/أتمّت، {passed} اجتاز/اجتازت، {got} حصل/حصلت.
 *  إن غاب مكان الميلاد يُحذف مقطع «و{born} في {birth_place}» كله */
export function fillBody(body: string, d: RenderData, issuedAt: Date): string {
  const female = d.data.gender === 'f';
  const birthPlace = String(d.data.birth_place ?? '').trim();
  const bd = String(d.data.birth_date ?? '').slice(0, 10);
  const birthDate = /^\d{4}-\d{2}-\d{2}$/.test(bd) ? new Date(`${bd}T12:00:00Z`).toLocaleDateString('ar-u-nu-latn', { timeZone: 'UTC', day: 'numeric', month: 'long', year: 'numeric' }) : '';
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
    country: String(d.data.country ?? '').trim() || 'غزة',
    birth_date: birthDate,
    date: issuedAt.toLocaleDateString('ar-EG', { year: 'numeric', month: 'long', day: 'numeric' }),
  };
  const words: Record<string, string> = {
    student_word: female ? 'الطالبة' : 'الطالب',
    born: female ? 'المولودة' : 'المولود',
    completed: female ? 'أتمّت' : 'أتمّ',
    passed: female ? 'اجتازت' : 'اجتاز',
    got: female ? 'حصلت' : 'حصل',
  };
  const withDate = birthDate ? body : body.replace(/\s*بتاريخ\s+\{birth_date\}/g, '').replace(/[ \s،,]*\{birth_date\}/g, '');
  const text = birthPlace ? withDate : withDate.replace(/[\s،,]*و?\{born\}\s+في\s+\{birth_place\}/g, '').replace(/[\s،,]*\{birth_place\}/g, '');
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
  const day = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Gaza' }).format(issuedAt);
  // اسم الطالب في وسط الشهادة بسطر وحده: ما قبله مقدمة وما بعده نص الشهادة
  const filled = fillBody(d.template.body, d, issuedAt);
  const mark = `<b>${esc(d.student)}</b>`;
  const at = filled.indexOf(mark);
  // اسم المركز بسطر واحد يصغَّر ليتسع بجانب الشعار (الأطول من 18 حرفاً)
  const isCourseCert = d.template.kind === 'course_completion' || normAr(d.template.title).startsWith(normAr('شهادة إتمام دورة'));
  const headLine = (d.department ?? (isCourseCert ? 'course' : 'hifz')) === 'course' ? 'قسم الدورات' : 'قسم التحفيظ';
  const centerPt = Math.max(12, Math.min(19, Math.floor((19 * 18) / Math.max(18, headLine.length))));
  // عنوان «شهادة إتمام دورة» مخطوط في الخلفية بنفس خط ترويسة الأكاديمية؛ وما بعده (اسم الدورة) سطر فرعي، وغيره من العناوين يُرسم نصاً
  const words = d.template.title.trim().split(/\s+/);
  const isCourse = normAr(words.slice(0, 3).join(' ')) === normAr('شهادة إتمام دورة');
  // «شهادة» وحدها مخطوطة أيضاً في خلفية خاصة بها (cert-bg-shahada.jpg)
  const isShahada = normAr(d.template.title) === normAr('شهادة');
  const baked = isCourse || isShahada;
  const defaultBg = bg ? null : await dataUri(await readFile(path.join(process.cwd(), 'public', isCourse ? 'cert-bg-course.jpg' : isShahada ? 'cert-bg-shahada.jpg' : 'cert-bg.jpg')), 'jpeg');
  // العنوان بسطر واحد: يصغَّر الخط للعناوين الطويلة (مثل «شهادة إتمام دورة القراءة العربية») فلا ينزل لسطر ثانٍ ويتداخل مع المقدمة
  const titlePt = Math.max(28, Math.min(50, Math.floor((50 * 20) / Math.max(20, d.template.title.length))));
  // المواضع بنسبة من صورة التصميم المعتمد (2296×1624 معروضة) لتطابقه تماماً
  const X = (px: number) => `${((px / 2296) * 100).toFixed(2)}%`;
  const Y = (px: number) => `${((px / 1624) * 100).toFixed(2)}%`;
  const box = (x0: number, y0: number, x1: number, y1: number) => `left:${X(x0)};top:${Y(y0)};width:${X(x1 - x0)};height:${Y(y1 - y0)}`;
  const rest = at < 0 ? '' : filled.slice(at + mark.length).replace(/^[\s،,]+/, '');
  return `<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8">
<link rel="preconnect" href="https://fonts.googleapis.com"><link href="https://fonts.googleapis.com/css2?family=Tajawal:wght@400;500;700;800&family=Amiri:wght@700&display=block" rel="stylesheet">
<style>
@page { size: A4 landscape; margin: 0; }
* { box-sizing: border-box; -webkit-print-color-adjust: exact; print-color-adjust: exact; }
body { margin: 0; font-family: Tajawal, 'Noto Naskh Arabic', sans-serif; color: ${BRAND.ink}; }
.page { width: 297mm; height: 210mm; position: relative; overflow: hidden; background: ${BRAND.paper}; }
.bg { position: absolute; inset: 0; width: 100%; height: 100%; object-fit: fill; }
.t { position: absolute; display: flex; flex-direction: column; justify-content: center; }
.hr { align-items: flex-start; text-align: right; font-family: 'Amiri', serif; font-size: 25pt; font-weight: 700; line-height: 1.4; color: ${BRAND.navy}; }
.hl { align-items: flex-start; text-align: right; font-size: 13pt; font-weight: 500; line-height: 2.1; white-space: nowrap; color: ${BRAND.ink}; }
.title { align-items: center; text-align: center; font-family: 'Amiri', serif; font-size: 50pt; font-weight: 700; color: ${BRAND.goldDark}; line-height: 1.3; }
.mid { align-items: center; text-align: center; color: ${BRAND.navy}; font-weight: 500; }
.intro { font-size: 16pt; }
.body { font-size: 16pt; line-height: 2.05; }
.body b { color: ${BRAND.goldText}; font-weight: 800; }
.name { align-items: center; text-align: center; font-size: 28pt; font-weight: 800; color: ${BRAND.goldLight}; white-space: nowrap; }
.sigs { position: absolute; display: flex; justify-content: space-around; align-items: flex-start; text-align: center; }
.sig { flex: 1; position: relative; display: flex; flex-direction: column; align-items: center; }
.sig .st { color: ${BRAND.navy}; font-weight: 800; font-size: calc(12.5pt * var(--k, 1)); line-height: 1.5; }
.sig .slot { height: 8.6mm; width: 100%; display: flex; align-items: center; justify-content: center; }
.sig .sn { color: ${BRAND.goldDark}; font-weight: 700; font-size: calc(11.5pt * var(--k, 1)); line-height: 1.5; }
.sig img { max-height: 9.5mm; max-width: 80%; mix-blend-mode: multiply; }
.serial { align-items: flex-end; text-align: right; font-size: 9.5pt; font-weight: 700; color: ${BRAND.ink}; } .serial b { direction: ltr; unicode-bidi: embed; }
.qrf { position: absolute; background: ${BRAND.white}; border: 0.35mm solid ${BRAND.goldLight}; border-radius: 2.2mm; padding: 1.4mm; } .qr { width: 100%; height: 100%; } .qr svg { width: 100%; height: 100%; display: block; }
</style></head><body><div class="page">
<img class="bg" src="${bg ?? defaultBg}">
<div class="t hr" style="${box(1290, 256, 2100, 312)}"><div style="font-size:${centerPt}pt;white-space:nowrap">${esc(headLine)}</div></div>
<div class="t hl" style="${box(140, 165, 830, 305)}"><div>التاريخ الهجري : ${esc(hijriLine(day))}</div><div>التاريخ الميلادي : ${esc(gregorianDayLine(day))}</div></div>
${baked ? '' : `<div class="t title" style="${box(560, 385, 1736, 545)}"><div style="font-size:${titlePt}pt;white-space:nowrap">${esc(d.template.title)}</div></div>`}
${
  at < 0
    ? `<div class="t mid body" style="${box(270, 610, 2020, 1005)}"><div>${filled}</div></div>`
    : `<div class="t mid intro" style="${box(580, 600, 1716, 670)}"><div>${filled.slice(0, at)}</div></div><div class="t name" style="${box(620, 726, 1680, 816)}"><div>${esc(d.student)}</div></div><div class="t mid body" style="${box(270, 850, 2020, 1005)}"><div>${rest}</div></div>`
}
<div class="sigs" style="${box(160, 1152, 2136, 1322)};--k:${Math.max(0.6, Math.min(1, 4.4 / Math.max(1, sigs.length))).toFixed(2)}">${sigs
    .map(
      (s) => `<div class="sig"><div class="st">${esc(s.title)}</div><div class="sn">${esc(signerDisplay(s.name, s.honorific?.trim() || DEFAULT_HONORIFIC))}</div><div class="slot">${s.img ? `<img src="${s.img}">` : ''}</div></div>`,
    )
    .join('')}</div>
<div class="qrf" style="${box(134, 1322, 317, 1505)}"><div class="qr">${qr}</div></div>
<div class="t serial" style="${box(1700, 1452, 2112, 1498)}"><div>الرقم: <b>${esc(d.serial)}</b></div></div>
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
