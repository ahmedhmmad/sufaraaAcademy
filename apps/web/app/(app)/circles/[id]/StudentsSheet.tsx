'use client';

// ملف بيانات الطلاب (D173، spec/71 م-2): تنزيل القالب، ورفعه بعد التصحيح، ومعاينة «قبل/بعد» والأخطاء صفاً صفاً،
// ثم حفظ الصفوف السليمة بالدالتين الموحَّدتين (save_student وsave_student_progress) وبصلاحيات المستخدم نفسه.
import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { btnGhost, btnPrimary } from '@/components/ui';
import { parseStudentsFile, planRows, type RowPlan, type SheetMeta, type SheetStudent } from '@/lib/import/students-sheet';
import { rpc, saveNationalId } from '@/lib/client-api';

export function StudentsSheet({ circleId }: { circleId: string }) {
  const router = useRouter();
  const [plans, setPlans] = useState<RowPlan[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [done, setDone] = useState<{ ok: number; failed: { row: number; name: string; message: string }[] } | null>(null);

  async function onFile(file: File | undefined) {
    setError(null);
    setPlans(null);
    setDone(null);
    if (!file) return;
    setBusy(true);
    try {
      const parsed = await parseStudentsFile(file);
      if ('error' in parsed) return setError(parsed.error ?? 'تعذّرت قراءة الملف');
      const res = await fetch(`/circles/${circleId}/students-sheet?format=json`, { cache: 'no-store' });
      if (!res.ok) return setError('تعذّر تحميل بيانات الحلقة الحالية للمقارنة');
      const current = (await res.json()) as { meta: SheetMeta; rows: SheetStudent[] };
      setPlans(planRows(parsed.rows, current.rows, current.meta));
    } finally {
      setBusy(false);
    }
  }

  async function apply() {
    if (!plans) return;
    setBusy(true);
    let ok = 0;
    const failed: { row: number; name: string; message: string }[] = [];
    for (const p of plans) {
      if (p.errors.length || (!p.student && !p.progress && !p.national_id)) continue;
      const fail = (message: string) => failed.push({ row: p.row, name: p.name, message });
      if (p.student) {
        const r = await rpc('save_student', p.student);
        if (!r.ok) { fail(r.message); continue; }
      }
      if (p.progress) {
        const r = await rpc('save_student_progress', p.progress);
        if (!r.ok) { fail(r.message); continue; }
      }
      if (p.national_id) {
        const r = await saveNationalId(p.student_id, p.national_id);
        if (!r.ok) { fail(r.message); continue; }
      }
      ok++;
    }
    setBusy(false);
    setDone({ ok, failed });
    setPlans(null);
    router.refresh();
  }

  const withErrors = plans?.filter((p) => p.errors.length) ?? [];
  const toSave = plans?.filter((p) => !p.errors.length && (p.student || p.progress || p.national_id)) ?? [];
  const unchanged = plans ? plans.length - withErrors.length - toSave.length : 0;
  const withWarnings = plans?.filter((p) => !p.errors.length && p.warnings.length) ?? [];

  return (
    <div className="space-y-4">
      <p className="text-sm text-ink-muted">
        نزّل الملف، وصحّح فيه بيانات الطلاب وحفظهم (الاتجاه، وجزء البداية، وآخر سورة وآية)، ثم ارفعه. يعرض النظام كل تغيير وكل خطأ قبل الحفظ.
      </p>
      <div className="flex flex-wrap items-center gap-3">
        <a href={`/circles/${circleId}/students-sheet`} className={btnGhost}>
          تنزيل ملف بيانات الطلاب
        </a>
        <label className={`${btnGhost} cursor-pointer`}>
          رفع الملف بعد التصحيح
          <input type="file" accept=".xlsx" className="sr-only" disabled={busy} onChange={(e) => { void onFile(e.target.files?.[0]); e.target.value = ''; }} />
        </label>
        {busy ? <span className="text-sm text-ink-muted">جارٍ…</span> : null}
      </div>
      {error ? <p role="alert" className="rounded-xl border border-bad-bd bg-bad-bg px-4 py-2.5 text-sm font-bold text-bad-fg">{error}</p> : null}

      {plans ? (
        <div className="space-y-4">
          <div className="flex flex-wrap gap-2 text-sm font-bold">
            <span className="rounded-full bg-navy-50 px-3 py-1 text-navy">في الملف: {plans.length}</span>
            <span className="rounded-full bg-gold-soft px-3 py-1 text-navy">للحفظ: {toSave.length}</span>
            <span className="rounded-full bg-navy-50 px-3 py-1 text-ink-muted">بلا تغيير: {unchanged}</span>
            {withErrors.length ? <span className="rounded-full bg-bad-bg px-3 py-1 text-bad-fg">فيها أخطاء: {withErrors.length}</span> : null}
            {withWarnings.length ? <span className="rounded-full bg-warn-bg px-3 py-1 text-warn-fg">تنبيهات: {withWarnings.length}</span> : null}
          </div>

          {withWarnings.length ? (
            <div className="rounded-2xl border border-warn-bd bg-white p-4">
              <h3 className="mb-2 font-extrabold text-warn-fg">تنبيهات (يُحفظ الصف، ويبقى ما ذُكر حتى تكمله)</h3>
              <ul className="space-y-1 text-sm">
                {withWarnings.map((p) => (
                  <li key={`w-${p.row}`}><b className="text-navy">الصف {p.row}: {p.name}</b> — <span className="text-warn-fg">{p.warnings.join('؛ ')}</span></li>
                ))}
              </ul>
            </div>
          ) : null}

          {withErrors.length ? (
            <div className="rounded-2xl border border-bad-bd bg-white p-4">
              <h3 className="mb-2 font-extrabold text-bad-fg">صفوف فيها أخطاء (لن تُحفظ حتى تصححها وترفع الملف من جديد)</h3>
              <ul className="space-y-2 text-sm">
                {withErrors.map((p) => (
                  <li key={`${p.row}-${p.student_id}`}>
                    <b className="text-navy">الصف {p.row}: {p.name || '—'}</b>
                    <ul className="ms-5 list-disc text-bad-fg">{p.errors.map((e, i) => <li key={i}>{e}</li>)}</ul>
                  </li>
                ))}
              </ul>
            </div>
          ) : null}

          {toSave.length ? (
            <div className="rounded-2xl border border-line bg-white p-4">
              <h3 className="mb-1 font-extrabold text-navy">التغييرات التي ستُحفظ</h3>
              <p className="mb-2 text-xs text-ink-muted">تشمل ما عبّأه النظام استنتاجاً من التقارير ولم تغيّره؛ راجعه قبل الحفظ.</p>
              <ul className="divide-y divide-line text-sm">
                {toSave.map((p) => (
                  <li key={p.student_id} className="py-2">
                    <b className="text-navy">الصف {p.row}: {p.name}</b>
                    <ul className="ms-5 mt-1 space-y-0.5">
                      {p.changes.map((c, i) => (
                        <li key={i}>
                          <span className="font-bold text-gold-700">{c.field} :</span> من <span className="text-ink-muted">{c.before}</span> إلى <b className="text-navy">{c.after}</b>
                        </li>
                      ))}
                    </ul>
                  </li>
                ))}
              </ul>
              <div className="mt-4 flex flex-wrap gap-3">
                <button type="button" className={btnPrimary} disabled={busy} onClick={() => void apply()}>
                  {busy ? 'جارٍ الحفظ…' : `حفظ ${toSave.length} طالباً`}
                </button>
                <button type="button" className={btnGhost} disabled={busy} onClick={() => setPlans(null)}>إلغاء</button>
              </div>
            </div>
          ) : !withErrors.length ? (
            <p className="text-sm font-bold text-ink-muted">لا تغييرات في الملف عمّا في النظام.</p>
          ) : null}
        </div>
      ) : null}

      {done ? (
        <div className={`rounded-xl border px-4 py-3 text-sm font-bold ${done.failed.length ? 'border-bad-bd bg-bad-bg text-bad-fg' : 'border-ok-bd bg-ok-bg text-ok-fg'}`}>
          حُفظ {done.ok} طالباً.
          {done.failed.length ? (
            <ul className="mt-1 list-disc ps-5 font-normal">
              {done.failed.map((f) => <li key={f.row}>الصف {f.row} ({f.name}): {f.message}</li>)}
            </ul>
          ) : null}
        </div>
      ) : null}
    </div>
  );
}
