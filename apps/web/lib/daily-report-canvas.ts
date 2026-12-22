// رسم صورة «تقرير الحلقة اليومي» (D180، spec/74) على Canvas في المتصفح: لا تبعية ولا خادم، والمتصفح يشكّل العربية.
// عرض ثابت 1440 وطول بحسب عدد الطلاب (صورة واحدة)، بدقة 1.5×. ألوان الهوية من BRAND فقط، والخط خط الواجهة (Tajawal).
import { BRAND } from './brand';
import { reportDate, type ReportRow } from './daily-report';

export interface ReportImageInput {
  circle: string;
  center: string;
  teacher: string;
  date: string;
  course: boolean;
  rows: ReportRow[];
  /** spec/115: تقرير أسبوع الدورة، والتاريخ نهايته */
  week?: boolean;
}

const W = 1440;
const PAD = 44;
const SCALE = 1.5;
const CELL_PAD = 12;
const BODY = 24;
const LINE = 1.45;

function wrap(ctx: CanvasRenderingContext2D, text: string, width: number): string[] {
  if (!text) return [''];
  const lines: string[] = [];
  for (const para of text.split('\n')) {
    let line = '';
    // «من 24» و«إلى 39» كلمة واحدة: لا يسقط الرقم وحده إلى سطر
    for (const word of para.replace(/(من|إلى|صفحة) (\d+)/g, '$1 $2').split(/[ \t]+/).filter(Boolean)) {
      const next = line ? `${line} ${word}` : word;
      if (ctx.measureText(next).width <= width || !line) line = next;
      else {
        lines.push(line);
        line = word;
      }
    }
    lines.push(line);
  }
  return lines;
}

function loadImage(src: string): Promise<HTMLImageElement | null> {
  return new Promise((resolve) => {
    const img = new Image();
    img.onload = () => resolve(img);
    img.onerror = () => resolve(null);
    img.src = src;
  });
}

export async function drawReport(input: ReportImageInput): Promise<Blob> {
  const family = getComputedStyle(document.body).fontFamily || 'Tajawal, sans-serif';
  await Promise.all([document.fonts.load(`400 ${BODY}px ${family}`), document.fonts.load(`700 ${BODY}px ${family}`)]).catch(() => undefined);
  const logo = await loadImage('/logo-224.webp');
  const font = (size: number, bold = false) => `${bold ? 700 : 400} ${size}px ${family}`;

  const head = input.course ? ['اسم الطالب', 'الحضور', 'ملاحظات المحفظ'] : ['اسم الطالب', 'الحفظ المنجز', 'المراجعة', 'الواجب الجديد', 'ملاحظات المحفظ'];
  const share = input.course ? [0.38, 0.16, 0.46] : [0.23, 0.19, 0.18, 0.19, 0.21];
  const tableW = W - PAD * 2;
  const widths = share.map((s) => Math.floor(tableW * s));
  widths[widths.length - 1]! += tableW - widths.reduce((a, b) => a + b, 0);
  const cells = (r: ReportRow) => (input.course ? [r.name, r.attendance, r.notes] : [r.name, r.memorized, r.review, r.assignment, r.notes]);

  // القياس أولاً: ارتفاع كل صف من أطول خلية فيه (يلتف النص ولا يُقصّ)
  const measure = document.createElement('canvas').getContext('2d')!;
  measure.direction = 'rtl';
  const layout = (texts: string[], size: number, bold: boolean) => {
    measure.font = font(size, bold);
    const lines = texts.map((t, i) => wrap(measure, t, widths[i]! - CELL_PAD * 2));
    const h = Math.max(...lines.map((l) => l.length)) * size * LINE + CELL_PAD * 2;
    return { lines, h: Math.max(h, size * LINE + CELL_PAD * 2 + 8) };
  };
  const headLayout = layout(head, 24, true);
  const rowLayouts = input.rows.map((r) => layout(cells(r), BODY, false));

  const bandH = 190;
  const fieldsTop = bandH + 36;
  const fieldH = 56;
  const tableTop = fieldsTop + fieldH * 2 + 28;
  const tableH = headLayout.h + rowLayouts.reduce((a, r) => a + r.h, 0);
  const H = tableTop + tableH + 96;

  const canvas = document.createElement('canvas');
  canvas.width = W * SCALE;
  canvas.height = H * SCALE;
  const ctx = canvas.getContext('2d')!;
  ctx.scale(SCALE, SCALE);
  ctx.direction = 'rtl';
  ctx.textBaseline = 'middle';

  // الخلفية والرأس الكحلي
  ctx.fillStyle = BRAND.paper;
  ctx.fillRect(0, 0, W, H);
  ctx.fillStyle = BRAND.navyDeep;
  ctx.fillRect(0, 0, W, bandH);
  const grad = ctx.createLinearGradient(0, 0, W, 0);
  grad.addColorStop(0, BRAND.goldLight);
  grad.addColorStop(0.5, BRAND.gold);
  grad.addColorStop(1, BRAND.goldDark);
  ctx.fillStyle = grad;
  ctx.fillRect(0, bandH, W, 6);
  if (logo) ctx.drawImage(logo, W - PAD - 130, (bandH - 130) / 2, 130, 130);
  ctx.textAlign = 'center';
  ctx.fillStyle = BRAND.white;
  ctx.font = font(50, true);
  ctx.fillText(input.week ? 'تقرير الدورة الأسبوعي' : 'تقرير الحلقة اليومي', W / 2, 78);
  ctx.fillStyle = BRAND.goldLight;
  ctx.font = font(28, true);
  ctx.fillText(input.circle, W / 2, 132);

  // الحقول: التسمية بالذهبي الداكن والقيمة بالكحلي
  const { weekday, date } = reportDate(input.date);
  const field = (label: string, value: string, right: number, y: number, maxW: number) => {
    ctx.textAlign = 'right';
    ctx.font = font(28, true);
    ctx.fillStyle = BRAND.goldText;
    const lbl = `${label}: `;
    ctx.fillText(lbl, right, y);
    const lw = ctx.measureText(lbl).width;
    ctx.fillStyle = BRAND.navy;
    let v = value || '—';
    while (v.length > 1 && ctx.measureText(v).width > maxW - lw) v = v.slice(0, -1);
    ctx.fillText(v === (value || '—') ? v : `${v.trimEnd()}…`, right - lw, y);
  };
  const half = (W - PAD * 2) / 2;
  field('اسم المركز', input.center, W - PAD, fieldsTop + fieldH / 2, half - 16);
  field('اسم المحفظ', input.teacher, W - PAD - half, fieldsTop + fieldH / 2, half);
  field('اليوم', weekday, W - PAD, fieldsTop + fieldH * 1.5, half - 16);
  field('التاريخ', date, W - PAD - half, fieldsTop + fieldH * 1.5, half);

  // الجدول: رأس ذهبي بنص كحلي غامق، وتظليل متناوب كحلي فاتح، وحدود كحلية رفيعة
  const drawRow = (lines: string[][], y: number, h: number, bg: string, color: string, bold: boolean, size: number, red: boolean[] = []) => {
    ctx.fillStyle = bg;
    ctx.fillRect(PAD, y, tableW, h);
    ctx.textAlign = 'center';
    let right = W - PAD;
    lines.forEach((cell, i) => {
      const w = widths[i]!;
      const cx = right - w / 2;
      // «لم يحفظ / لم يراجع» بالأحمر (D185)
      ctx.font = font(size, bold || !!red[i]);
      ctx.fillStyle = red[i] ? BRAND.bad : color;
      const top = y + h / 2 - ((cell.length - 1) * size * LINE) / 2;
      cell.forEach((ln, k) => ctx.fillText(ln, cx, top + k * size * LINE));
      right -= w;
    });
  };
  let y = tableTop;
  drawRow(headLayout.lines, y, headLayout.h, BRAND.gold, BRAND.navyDeep, true, 24);
  y += headLayout.h;
  input.rows.forEach((r, i) => {
    const l = rowLayouts[i]!;
    drawRow(l.lines, y, l.h, i % 2 ? BRAND.navyLight : BRAND.white, r.missing ? BRAND.inkMuted : BRAND.ink, false, BODY, input.course ? [] : [false, r.missedNew, r.missedReview]);
    y += l.h;
  });
  ctx.strokeStyle = BRAND.navy;
  ctx.lineWidth = 1.2;
  let ly = tableTop;
  for (const h of [headLayout.h, ...rowLayouts.map((r) => r.h)]) {
    ctx.beginPath();
    ctx.moveTo(PAD, ly);
    ctx.lineTo(W - PAD, ly);
    ctx.stroke();
    ly += h;
  }
  let lx = W - PAD;
  for (const w of [0, ...widths]) {
    lx -= w;
    ctx.beginPath();
    ctx.moveTo(lx, tableTop);
    ctx.lineTo(lx, tableTop + tableH);
    ctx.stroke();
  }
  ctx.strokeRect(PAD, tableTop, tableW, tableH);

  // التذييل
  ctx.font = font(22);
  ctx.fillStyle = BRAND.inkMuted;
  ctx.textAlign = 'right';
  ctx.fillText(`عدد الطلاب: ${input.rows.length}`, W - PAD, H - 46);
  ctx.textAlign = 'left';
  ctx.fillText('أكاديمية سفراء القرآن · sufaraaalquran.com', PAD, H - 46);

  return new Promise((resolve, reject) => canvas.toBlob((b) => (b ? resolve(b) : reject(new Error('canvas'))), 'image/png'));
}
