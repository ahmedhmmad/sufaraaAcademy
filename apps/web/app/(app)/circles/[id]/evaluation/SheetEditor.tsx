'use client';

import { useState } from 'react';
import { btnGhost, btnPrimary, inputCls, Notice } from '@/components/ui';
import { PdfDownload } from '@/components/PdfDownload';
import { rpc } from '@/lib/client-api';
import { dmy, GRADE_SUGGESTIONS, phone00, SHEET_HEADERS, type CourseSheet } from '@/lib/reports/course-sheet';
import { useAction } from '@/lib/use-action';

/** كشف الدورة (D168، spec/105): درجة الاختبار من 100 (النجاح ينهي تسجيل الطالب في الدورة) وتقدير اللجنة والملاحظات، وأعضاء اللجنة، وملاحظات الدورة؛ ثم التصدير الذي يوقف الدورة */
export function SheetEditor({ sheet }: { sheet: CourseSheet }) {
  const { busy, error, done, ready, run } = useAction();
  const editable = sheet.can.grade;
  const [rows, setRows] = useState(
    sheet.students.map((s) => ({ id: s.id, mark: s.theory_mark === null ? '' : String(s.theory_mark), date: s.exam_date ?? '', grade: s.committee_grade ?? '', notes: s.notes ?? '', place: s.birth_place ?? '', country: s.country ?? 'غزة' })),
  );
  const [members, setMembers] = useState(sheet.committee.length ? sheet.committee : [{ title: '', name: '' }]);
  const [notes, setNotes] = useState(sheet.course.committee_notes ?? '');
  const setRow = (i: number, p: Partial<(typeof rows)[number]>) => setRows((r) => r.map((x, k) => (k === i ? { ...x, ...p } : x)));
  const setMember = (i: number, p: Partial<(typeof members)[number]>) => setMembers((r) => r.map((x, k) => (k === i ? { ...x, ...p } : x)));
  const stopped = Boolean(sheet.course.stopped_at);
  const id = sheet.course.circle_id;

  const passMark = sheet.course.pass_mark;
  const today = new Date().toISOString().slice(0, 10);
  /** النتيجة من الدرجة المكتوبة الآن (قبل الحفظ) */
  /** النتيجة من الدرجة المكتوبة الآن؛ ودرجة اختبار اللجنة غير المعدَّلة نتيجتها حكم اللجنة (spec/109) */
  const passedNow = (mark: string, i?: number) => {
    const s = i === undefined ? undefined : sheet.students[i];
    if (s?.source_exam_id && s.theory_mark !== null && mark.trim() !== '' && Number(mark) === Number(s.theory_mark)) return s.passed;
    return mark.trim() === '' || Number.isNaN(Number(mark)) ? null : Number(mark) >= passMark;
  };

  const doSave = () =>
    run(
      () =>
        rpc('save_course_sheet', {
          p_course: sheet.course.id,
          p_rows: rows.map((r) => ({ student_id: r.id, theory_mark: r.mark.trim() === '' ? null : Number(r.mark), exam_date: r.date || null, committee_grade: r.grade, notes: r.notes, birth_place: r.place, country: r.country })),
          p_members: members.filter((m) => m.title.trim() && m.name.trim()),
          p_notes: notes,
        }),
      { success: 'حُفظ الكشف' },
    );

  /** النجاح ينهي تسجيل الطالب في الدورة (spec/105): تأكيد بأسماء من سيُنهى تسجيلهم */
  const save = async () => {
    const ending = sheet.students.filter((s, i) => s.enrolled && !s.source_exam_id && passedNow(rows[i]!.mark, i) === true).map((s) => s.name);
    if (ending.length && !window.confirm(['بالنجاح ينتهي تسجيل هؤلاء في الدورة (ويبقون في الكشف):', ...ending, 'متابعة؟'].join('\n'))) return false;
    return doSave();
  };

  /** التصدير يوقف الدورة (D168-2): يُحفظ الكشف أولاً ثم يُوقَف ثم يُفتح الملف */
  const exportAndStop = async (open: () => void) => {
    if (!stopped && !window.confirm('تصدير الدرجات يوقف الدورة (تبقى تواريخها قابلة للتعديل). متابعة؟')) return;
    const saved = editable ? await save() : true;
    if (!saved) return;
    if (editable && !stopped) await run(() => rpc('stop_course', { p_course: sheet.course.id }), { success: 'أُوقفت الدورة بعد التصدير' });
    open();
  };

  const cell = 'px-2 py-1.5';
  return (
    <div className="space-y-5">
      <div className="overflow-x-auto rounded-xl border border-line">
        <table className="w-full min-w-[68rem] border-collapse text-sm">
          <thead className="bg-gold text-navy">
            <tr>
              {[...SHEET_HEADERS.slice(0, 4), 'الدولة', ...SHEET_HEADERS.slice(4, 6), 'تاريخ الاختبار', ...SHEET_HEADERS.slice(6)].map((h) => (
                <th key={h} className="whitespace-nowrap px-3 py-2.5 text-center text-xs font-extrabold">
                  {h}
                </th>
              ))}
            </tr>
          </thead>
          <tbody className="divide-y divide-line">
            {sheet.students.map((s, i) => (
              <tr key={s.id} className={i % 2 ? 'bg-navy-50/60' : ''}>
                <td className={`${cell} text-center`}>{i + 1}</td>
                <td className={`${cell} font-bold text-navy`}>{s.name}</td>
                <td className={`${cell} text-center tabular-nums`}>{dmy(s.birth_date) || '—'}</td>
                <td className={cell}>
                  {editable ? <input value={rows[i]!.place} onChange={(e) => setRow(i, { place: e.target.value })} aria-label={`مكان ميلاد ${s.name}`} className={`${inputCls} min-w-[7rem]`} /> : rows[i]!.place || '—'}
                </td>
                <td className={cell}>
                  {editable ? <input value={rows[i]!.country} onChange={(e) => setRow(i, { country: e.target.value })} aria-label={`دولة ${s.name}`} className={`${inputCls} min-w-[6rem]`} /> : rows[i]!.country || '—'}
                </td>
                <td className={`${cell} text-center tabular-nums`} dir="ltr">
                  {phone00(s.phone) || '—'}
                </td>
                <td className={`${cell} text-center`}>
                  {editable ? (
                    <input value={rows[i]!.mark} onChange={(e) => setRow(i, { mark: e.target.value })} inputMode="decimal" dir="ltr" aria-label={`درجة اختبار ${s.name} من 100`} className={`${inputCls} w-24 text-center`} />
                  ) : (
                    rows[i]!.mark || '—'
                  )}
                </td>
                <td className={`${cell} text-center`}>
                  {editable ? (
                    <input type="date" value={rows[i]!.date} max={today} onChange={(e) => setRow(i, { date: e.target.value })} aria-label={`تاريخ اختبار ${s.name}`} className={`${inputCls} w-36`} />
                  ) : (
                    dmy(rows[i]!.date) || '—'
                  )}
                </td>
                <td className={`${cell} whitespace-nowrap text-center text-xs font-bold`}>
                  {(() => {
                    const p = passedNow(rows[i]!.mark, i);
                    if (p === null) return '—';
                    if (!p) return <span className="text-bad-fg">راسب</span>;
                    return (
                      <span className="text-ok-fg">
                        {s.enrolled ? 'ناجح' : 'ناجح · أنهى الدورة'}
                        {s.source_exam_id && Number(rows[i]!.mark) === Number(s.theory_mark) ? (
                          <a href={`/exams/${s.source_exam_id}`} className="block text-navy hover:underline">من اختبار اللجنة</a>
                        ) : null}
                      </span>
                    );
                  })()}
                </td>
                <td className={cell}>
                  {editable ? <input value={rows[i]!.grade} onChange={(e) => setRow(i, { grade: e.target.value })} list="grade-suggestions" aria-label={`تقدير اللجنة لـ ${s.name}`} className={`${inputCls} min-w-[7rem]`} /> : rows[i]!.grade || '—'}
                </td>
                <td className={cell}>
                  {editable ? <input value={rows[i]!.notes} onChange={(e) => setRow(i, { notes: e.target.value })} aria-label={`ملاحظات ${s.name}`} className={`${inputCls} min-w-[9rem]`} /> : rows[i]!.notes || '—'}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
        <datalist id="grade-suggestions">
          {GRADE_SUGGESTIONS.map((g) => (
            <option key={g} value={g} />
          ))}
        </datalist>
      </div>
      <p className="text-xs text-ink-muted">
        الدرجة من 100، والنجاح من {passMark} فأكثر: يُنهي تسجيل الطالب في الدورة بتاريخ الاختبار (اليوم إن تُرك فارغاً) ويبقى في الكشف،
        والراسب يبقى مسجّلاً وتُرصد له درجة الإعادة لاحقاً.{sheet.can.reopen ? '' : ' وتحويل ناجح إلى راسب للإدارة وحدها.'} والتقدير تقدير لجنة الاختبار وليس محسوباً من الدرجة.
      </p>

      <section>
        <h3 className="mb-2 text-sm font-extrabold text-navy">أعضاء اللجنة</h3>
        <div className="space-y-2">
          {members.map((m, i) => (
            <div key={i} className="grid gap-2 sm:grid-cols-[12rem_1fr_auto]">
              {editable ? (
                <>
                  <input value={m.title} onChange={(e) => setMember(i, { title: e.target.value })} placeholder="المسمى (مثل: رئيس اللجنة)" aria-label="المسمى" className={inputCls} />
                  <input value={m.name} onChange={(e) => setMember(i, { name: e.target.value })} placeholder="الاسم (ولو من خارج الأكاديمية)" aria-label="الاسم" className={inputCls} />
                  <button type="button" className={btnGhost} onClick={() => setMembers((x) => (x.length === 1 ? [{ title: '', name: '' }] : x.filter((_, k) => k !== i)))}>
                    حذف
                  </button>
                </>
              ) : (
                <p className="sm:col-span-3 text-sm">
                  <b className="text-navy">{m.title}</b> {m.name}
                </p>
              )}
            </div>
          ))}
          {editable ? (
            <button type="button" className={btnGhost} disabled={members.length >= 20} onClick={() => setMembers((x) => [...x, { title: '', name: '' }])}>
              إضافة عضو
            </button>
          ) : null}
        </div>
      </section>

      <section>
        <h3 className="mb-2 text-sm font-extrabold text-navy">الملاحظات</h3>
        {editable ? (
          <textarea value={notes} onChange={(e) => setNotes(e.target.value)} rows={3} maxLength={2000} aria-label="ملاحظات الدورة" className={inputCls} />
        ) : (
          <p className="text-sm">{notes || '—'}</p>
        )}
        <p className="mt-1 text-xs text-ink-muted">إن تُركت فارغة طُبعت ثلاثة أسطر فارغة في التقرير.</p>
      </section>

      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
      <div className="flex flex-wrap items-center gap-3">
        {editable ? (
          <button type="button" className={btnPrimary} disabled={busy || !ready} onClick={() => void save()}>
            حفظ الكشف
          </button>
        ) : null}
        <button type="button" className={btnGhost} disabled={busy || !ready} onClick={() => void exportAndStop(() => window.location.assign(`/courses/${id}/evaluation/excel`))}>
          تصدير Excel{stopped ? '' : ' وإيقاف الدورة'}
        </button>
        <button type="button" className={btnGhost} disabled={busy || !ready} onClick={() => void exportAndStop(() => window.open(`/course-results-print/${id}?auto=1`, '_blank'))}>
          نسخة PDF للطباعة{stopped ? '' : ' وإيقاف الدورة'}
        </button>
        <PdfDownload path={`/course-results-print/${id}`} className="text-sm font-bold text-navy hover:underline disabled:opacity-60" />
      </div>
      {stopped ? <Notice kind="info">أُوقفت الدورة عند التصدير. يمكن تعديل تواريخها من صفحة الدورة.</Notice> : null}
    </div>
  );
}
