'use client';

// زر «مشاركة تقرير اليوم» (D180، spec/74): يجلب بيانات اليوم حديثة، ويرسم الصورة على الجهاز، ويعرضها للمعاينة،
// ثم يشاركها بنافذة مشاركة النظام (الجوال)، أو ينزّلها ويفتح واتساب (الحاسوب، لأن المتصفح لا يرفق الملف به).
import { useEffect, useState } from 'react';
import { circleLabel } from '@/lib/circle-label';
import { rpc } from '@/lib/client-api';
import { weekStatusText, type WeekCounts } from '@/lib/course-week';
import { reportCaption, reportRows, type ReportStudent } from '@/lib/daily-report';
import { drawReport } from '@/lib/daily-report-canvas';
import { btnGhost, btnGold } from '@/components/ui';

interface DayData {
  circle: { name: string; note?: string | null; type: string };
  date: string;
  students: (ReportStudent & { weekly?: (WeekCounts & { note: string | null }) | null; program_info?: { measure: ReportStudent['measure'] } | null })[];
}

/** صفوف أسبوع الدورة: «جزئي (غاب 1 من 2)» في عمود الحضور */
const weekRows = (students: DayData['students']) =>
  students.map((s) => {
    const text = weekStatusText(s.weekly);
    const row = reportRows([{ name: s.name, attendance: null, work: [] }])[0]!;
    return { ...row, attendance: text ?? row.attendance, notes: s.weekly?.note ?? '', missing: !text };
  });

export function DailyReportShare({ circleId, date, center, teacher, dark = false, week = false }: { circleId: string; date: string; center: string; teacher: string; dark?: boolean; /** spec/115: أسبوع الدورة المنتهي بـdate */ week?: boolean }) {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [shot, setShot] = useState<{ blob: Blob; url: string; caption: string; file: string } | null>(null);

  useEffect(() => () => (shot ? URL.revokeObjectURL(shot.url) : undefined), [shot]);

  async function build() {
    setBusy(true);
    setError(null);
    const res = await rpc<DayData>('list_circle_day', { p_circle: circleId, p_work_date: date });
    if (!res.ok) {
      setBusy(false);
      setError(res.message);
      return;
    }
    try {
      const day = res.data;
      const rows = week ? weekRows(day.students) : reportRows(day.students.map((s) => ({ name: s.name, attendance: s.attendance, work: s.work, measure: s.program_info?.measure ?? null })));
      const blob = await drawReport({ circle: day.circle.name, center, teacher, date: day.date, course: day.circle.type === 'course', rows, week });
      // نص الرسالة واسم الملف «الاسم - الفرعي» (D224)، والصورة تقرير بالاسم الرئيسي (D114)
      const label = circleLabel(day.circle.name, day.circle.note);
      setShot({ blob, url: URL.createObjectURL(blob), caption: reportCaption(label, day.date, week), file: `تقرير-${label}-${day.date}.png` });
    } catch {
      setError('تعذّر إنشاء الصورة على هذا المتصفح.');
    }
    setBusy(false);
  }

  const file = shot ? new File([shot.blob], shot.file, { type: 'image/png' }) : null;
  const canShare = !!file && typeof navigator !== 'undefined' && !!navigator.canShare?.({ files: [file] });

  async function share() {
    if (!file || !shot) return;
    try {
      await navigator.share({ files: [file], text: shot.caption });
    } catch (e) {
      if ((e as Error).name !== 'AbortError') setError('تعذّرت المشاركة، نزّل الصورة وأرسلها يدوياً.');
    }
  }

  function download() {
    if (!shot) return;
    const a = document.createElement('a');
    a.href = shot.url;
    a.download = shot.file;
    a.click();
  }

  function downloadAndOpen() {
    download();
    window.open(`https://wa.me/?text=${encodeURIComponent(shot!.caption)}`, '_blank', 'noopener');
  }

  return (
    <>
      <button type="button" onClick={build} disabled={busy} className={dark ? 'inline-flex h-10 items-center gap-2 rounded-xl bg-white/10 px-3.5 text-sm font-bold text-white ring-1 ring-white/25 hover:bg-white/15 disabled:opacity-60' : btnGhost}>
        {busy ? 'جارٍ إنشاء الصورة…' : week ? 'مشاركة تقرير الأسبوع' : 'مشاركة تقرير اليوم'}
      </button>
      {error && !shot ? <span className={`text-xs font-bold ${dark ? 'text-gold-300' : 'text-bad-fg'}`} role="alert">{error}</span> : null}
      {shot ? (
        <div className="fixed inset-0 z-50 flex items-center justify-center p-4" role="dialog" aria-modal="true" aria-label="معاينة تقرير اليوم">
          <button type="button" aria-label="إغلاق" className="absolute inset-0 bg-navy-900/70 backdrop-blur-sm" onClick={() => setShot(null)} />
          <div className="relative flex max-h-full w-full max-w-lg flex-col gap-3 rounded-2xl bg-paper p-4 shadow-lift">
            <h2 className="text-base font-extrabold text-navy">معاينة تقرير اليوم</h2>
            <div className="min-h-0 flex-1 overflow-y-auto rounded-xl border border-line bg-white">
              {/* eslint-disable-next-line @next/next/no-img-element */}
              <img src={shot.url} alt="صورة تقرير الحلقة اليومي" className="w-full" />
            </div>
            {error ? <p className="text-xs font-bold text-bad-fg" role="alert">{error}</p> : null}
            <div className="flex flex-wrap gap-2">
              {canShare ? (
                <button type="button" onClick={share} className={btnGold}>مشاركة (واتساب)</button>
              ) : (
                <button type="button" onClick={downloadAndOpen} className={btnGold}>تنزيل الصورة وفتح واتساب</button>
              )}
              <button type="button" onClick={download} className={btnGhost}>حفظ الصورة</button>
              <button type="button" onClick={() => setShot(null)} className={btnGhost}>إغلاق</button>
            </div>
            {canShare ? null : <p className="text-xs text-ink-muted">على الحاسوب: تُنزَّل الصورة ويُفتح واتساب، فأرفقها في المحادثة أو المجموعة.</p>}
          </div>
        </div>
      ) : null}
    </>
  );
}
