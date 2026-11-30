'use client';

// الرفع الجماعي لتقارير المعلمين الشهرية (D225 م-4، spec/91 §2): عدة ملفات دفعة واحدة؛ حلقة كل ملف من اسم المحفظ والمركز
// في ترويسته (ويختارها الرافع إن لم تتحدد)، ثم معاينة كل ملف وحفظه بالمكوّن نفسه الذي في صفحة الحلقة.
import { useState } from 'react';
import { MonthSelect } from '@/components/MonthSelect';
import { TeacherSheetUpload } from '@/components/TeacherSheetUpload';
import { Badge, btnGhost, inputCls } from '@/components/ui';
import { matchCircle, parseTeacherSheetFile, type SheetCircle, type SheetHeader } from '@/lib/import/teacher-month-sheet';

interface Item {
  key: string;
  file: File;
  header: SheetHeader | null;
  error: string | null;
  circle: string;
  candidates: SheetCircle[];
  open: boolean;
}

export function TeacherSheetsBulk({ circles, defaultMonth }: { circles: SheetCircle[]; defaultMonth: string }) {
  const [month, setMonth] = useState(defaultMonth);
  const [items, setItems] = useState<Item[]>([]);
  const [busy, setBusy] = useState(false);
  const byId = new Map(circles.map((c) => [c.id, c]));

  async function onFiles(list: FileList | null) {
    if (!list?.length) return;
    setBusy(true);
    try {
      const next: Item[] = [];
      for (const file of [...list].slice(0, 40)) {
        const p = await parseTeacherSheetFile(file);
        if ('error' in p) {
          next.push({ key: `${file.name}-${file.size}`, file, header: null, error: p.error, circle: '', candidates: [], open: false });
          continue;
        }
        const m = matchCircle(p.header, circles);
        next.push({ key: `${file.name}-${file.size}`, file, header: p.header, error: null, circle: m.circle?.id ?? '', candidates: m.candidates, open: false });
      }
      setItems(next);
    } finally {
      setBusy(false);
    }
  }
  const update = (key: string, patch: Partial<Item>) => setItems((xs) => xs.map((x) => (x.key === key ? { ...x, ...patch } : x)));

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-end gap-4 rounded-2xl border border-line bg-white p-4 shadow-card">
        <label className="block">
          <span className="mb-1.5 block text-sm font-bold text-gold-700">الشهر :</span>
          <MonthSelect value={month} onChange={(v) => v && setMonth(v)} className={`${inputCls} w-44`} />
        </label>
        <label className="block">
          <span className="mb-1.5 block text-sm font-bold text-gold-700">ملفات تقارير المعلمين (حتى 40) :</span>
          <input type="file" multiple accept=".xlsx,application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" className={inputCls} disabled={busy} onChange={(e) => void onFiles(e.target.files)} />
        </label>
        {busy ? <span className="text-sm text-ink-muted">جارٍ القراءة…</span> : null}
        <p className="w-full text-xs text-ink-muted">
          كل ملف كما عبّأه المعلم بنموذج الأكاديمية. تُحدَّد حلقته من «اسم المحفظ» و«اسم المركز»، ثم تُعاين صفوفه وتُحفظ ملفاً ملفاً. الحلقات المعروضة حلقات التحفيظ التي تملك رفع تقاريرها ({circles.length}).
        </p>
      </div>

      {items.map((it) => {
        const c = it.circle ? byId.get(it.circle) : undefined;
        return (
          <div key={it.key} className="space-y-3 rounded-2xl border border-line bg-white p-4 shadow-card">
            <div className="flex flex-wrap items-center gap-3">
              <span className="font-extrabold text-navy">{it.file.name}</span>
              {it.error ? <Badge tone="red">{it.error}</Badge> : null}
              {it.header ? (
                <span className="text-sm text-ink-muted">
                  المحفظ: <b className="text-navy">{it.header.teacher ?? '—'}</b> · المركز: <b className="text-navy">{it.header.center ?? '—'}</b>
                </span>
              ) : null}
            </div>
            {it.header ? (
              <div className="flex flex-wrap items-end gap-3">
                <label className="block">
                  <span className="mb-1.5 block text-sm font-bold text-gold-700">الحلقة :</span>
                  <select className={`${inputCls} w-80`} value={it.circle} onChange={(e) => update(it.key, { circle: e.target.value, open: false })}>
                    <option value="">— اختر الحلقة —</option>
                    {(it.candidates.length > 1 ? it.candidates : circles).map((x) => (
                      <option key={x.id} value={x.id}>{x.center} · {x.name} ({x.teachers.join('، ') || 'بلا معلم'})</option>
                    ))}
                    {it.candidates.length > 1 ? <option disabled>──────────</option> : null}
                    {it.candidates.length > 1 ? circles.filter((x) => !it.candidates.includes(x)).map((x) => <option key={x.id} value={x.id}>{x.center} · {x.name}</option>) : null}
                  </select>
                </label>
                {!it.circle ? <Badge tone="gold">{it.candidates.length > 1 ? `${it.candidates.length} حلقات للمعلم: اختر واحدة` : 'لم تتحدد الحلقة من الترويسة: اخترها'}</Badge> : null}
                <button type="button" className={btnGhost} disabled={!it.circle} onClick={() => update(it.key, { open: !it.open })}>
                  {it.open ? 'إغلاق المعاينة' : 'معاينة وحفظ'}
                </button>
              </div>
            ) : null}
            {it.open && c ? (
              <TeacherSheetUpload key={`${it.circle}-${month}`} circleId={c.id} month={month} teacher={c.teachers[0] ?? null} center={c.center} initialFile={it.file} />
            ) : null}
          </div>
        );
      })}
    </div>
  );
}
