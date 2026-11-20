'use client';

// إجراءات الفعالية بحسب الدور والحالة (D141): التعديل والإرسال، والاعتماد أو الإعادة أو الرفض، والإقرار بالتنفيذ وتأكيده،
// و«لم تُنفَّذ» والإلغاء، والمكرَّمون، والصور الاختيارية، وطلب شهادة تكريم اختيارياً.
import { useState } from 'react';
import { btnDanger, btnGhost, btnPrimary, Card, Field, inputCls, Notice } from '@/components/ui';
import type { Activity } from '@/lib/activities';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';
import { ActivityForm } from '../ActivityForm';

type Student = { id: string; name: string };

export function ActivityPanel({ a, students, honorTemplates, today }: { a: Activity; students: Student[]; honorTemplates: { id: string; name: string }[]; today: string }) {
  const { busy, error, done, ready, run } = useAction();
  const [note, setNote] = useState('');
  const [report, setReport] = useState('');
  const [attendees, setAttendees] = useState('');
  const v = a.version;
  const act = (name: string, args: Record<string, unknown>, success: string) => run(() => rpc(name, { p_id: a.id, ...args, p_expected: v }), { success });

  const decide = a.can.decide;
  const closing = a.can.cancel || a.can.not_done;

  return (
    <div className="space-y-6">
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}

      {a.can.edit ? (
        <Card title="تعديل الفعالية">
          <ActivityForm circleId={a.circle_id} activity={a} today={today} />
        </Card>
      ) : null}

      {a.can.submit ? (
        <Card title="الإرسال للاعتماد">
          <p className="mb-3 text-sm text-ink-muted">يصل مشرفَ المركز إشعار ليعتمدها. لا تُعدَّل بعد الإرسال إلا إن أعادها إليك.</p>
          <button type="button" className={btnPrimary} disabled={busy || !ready} onClick={() => act('submit_activity', {}, 'أُرسلت للاعتماد')}>
            إرسال لمشرف المركز
          </button>
        </Card>
      ) : null}

      {decide ? (
        <Card title="قرار مشرف المركز">
          <Field label="ملاحظة (مطلوبة للإعادة والرفض)" htmlFor="dec-note">
            <textarea id="dec-note" rows={2} maxLength={500} value={note} onChange={(e) => setNote(e.target.value)} className={inputCls} />
          </Field>
          <div className="mt-3 flex flex-wrap gap-2">
            <button type="button" className={btnPrimary} disabled={busy || !ready} onClick={() => act('decide_activity', { p_decision: 'approve', p_note: note }, 'اعتُمدت الفعالية')}>
              اعتماد
            </button>
            <button type="button" className={btnGhost} disabled={busy || !ready} onClick={() => act('decide_activity', { p_decision: 'return', p_note: note }, 'أُعيدت للمعلم')}>
              إعادة للتعديل
            </button>
            <button type="button" className={btnDanger} disabled={busy || !ready} onClick={() => act('decide_activity', { p_decision: 'reject', p_note: note }, 'رُفضت')}>
              رفض
            </button>
          </div>
        </Card>
      ) : null}

      {a.can.report_done ? (
        <Card title="الإقرار بالتنفيذ">
          <div className="grid gap-3 sm:grid-cols-3">
            <Field label="عدد الحضور" htmlFor="att">
              <input id="att" type="number" min={0} max={10000} value={attendees} onChange={(e) => setAttendees(e.target.value)} className={inputCls} />
            </Field>
            <div className="sm:col-span-2">
              <Field label="ملاحظة عن التنفيذ" htmlFor="rep">
                <textarea id="rep" rows={2} maxLength={1000} value={report} onChange={(e) => setReport(e.target.value)} className={inputCls} />
              </Field>
            </div>
          </div>
          <button
            type="button"
            className={`${btnPrimary} mt-3`}
            disabled={busy || !ready}
            onClick={() => act('report_activity_done', { p_report: report, p_attendees: attendees === '' ? null : Number(attendees) }, 'سُجّل إقرارك، وأُخطر المشرف')}
          >
            أقرّ بأن الفعالية نُفِّذت
          </button>
        </Card>
      ) : null}

      {a.can.confirm_done ? (
        <Card title="تأكيد التنفيذ">
          <p className="mb-3 text-sm text-ink-muted">بعد التأكيد تظهر الفعالية ومكرَّموها في تقرير الحلقة لشهرها.</p>
          <button type="button" className={btnPrimary} disabled={busy || !ready} onClick={() => act('confirm_activity_done', {}, 'أُكِّد التنفيذ')}>
            أؤكد تنفيذ الفعالية
          </button>
        </Card>
      ) : null}

      <Honorees a={a} students={students} honorTemplates={honorTemplates} />
      {a.can.photos || a.photos.length ? <Photos a={a} /> : null}

      {closing ? (
        <Card title={a.can.not_done ? 'لم تُنفَّذ أو إلغاء' : 'إلغاء الفعالية'}>
          <Field label="السبب" htmlFor="close-reason">
            <input id="close-reason" maxLength={500} value={note} onChange={(e) => setNote(e.target.value)} className={inputCls} />
          </Field>
          <div className="mt-3 flex flex-wrap gap-2">
            {a.can.not_done ? (
              <button type="button" className={btnDanger} disabled={busy || !ready} onClick={() => act('mark_activity_not_done', { p_reason: note }, 'سُجّلت «لم تُنفَّذ»')}>
                لم تُنفَّذ
              </button>
            ) : null}
            {a.can.cancel ? (
              <button type="button" className={btnGhost} disabled={busy || !ready} onClick={() => window.confirm('إلغاء هذه الفعالية؟') && act('cancel_activity', { p_reason: note }, 'أُلغيت')}>
                إلغاء الفعالية
              </button>
            ) : null}
          </div>
        </Card>
      ) : null}
    </div>
  );
}

function Honorees({ a, students, honorTemplates }: { a: Activity; students: Student[]; honorTemplates: { id: string; name: string }[] }) {
  const { busy, error, done, ready, run } = useAction();
  const [list, setList] = useState(a.honorees.map((h) => ({ student_id: h.student_id, reason: h.reason })));
  const [tpl, setTpl] = useState(honorTemplates[0]?.id ?? '');
  const edit = a.can.honorees;
  const names = new Map([...students.map((s) => [s.id, s.name] as const), ...a.honorees.map((h) => [h.student_id, h.name] as const)]);
  const noConsent = new Set(a.honorees.filter((h) => !h.photo_consent).map((h) => h.student_id));
  if (!edit && !a.honorees.length) return null;

  return (
    <Card title="المكرَّمون">
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
      {edit ? (
        <div className="space-y-3">
          {list.map((h, i) => (
            <div key={i} className="flex flex-wrap items-end gap-2">
              <select
                aria-label="الطالب"
                value={h.student_id}
                onChange={(e) => setList((l) => l.map((x, j) => (j === i ? { ...x, student_id: e.target.value } : x)))}
                className={`${inputCls} min-w-48 flex-1`}
              >
                <option value="">اختر الطالب</option>
                {students.map((s) => (
                  <option key={s.id} value={s.id}>
                    {s.name}
                  </option>
                ))}
              </select>
              <input
                aria-label="سبب التكريم"
                placeholder="سبب التكريم، مثل: أتمّ حفظ القرآن"
                maxLength={200}
                value={h.reason}
                onChange={(e) => setList((l) => l.map((x, j) => (j === i ? { ...x, reason: e.target.value } : x)))}
                className={`${inputCls} min-w-56 flex-[2]`}
              />
              <button type="button" className={btnGhost} onClick={() => setList((l) => l.filter((_, j) => j !== i))}>
                حذف
              </button>
            </div>
          ))}
          <div className="flex flex-wrap gap-2">
            <button type="button" className={btnGhost} onClick={() => setList((l) => [...l, { student_id: '', reason: '' }])}>
              + مكرَّم
            </button>
            <button
              type="button"
              className={btnPrimary}
              disabled={busy || !ready || list.some((h) => !h.student_id || h.reason.trim().length < 2)}
              onClick={() => run(() => rpc('set_activity_honorees', { p_id: a.id, p_honorees: list, p_expected: a.version }), { success: 'حُفظ المكرَّمون' })}
            >
              حفظ المكرَّمين
            </button>
          </div>
        </div>
      ) : (
        <ul className="divide-y divide-line text-sm">
          {a.honorees.map((h) => (
            <li key={h.student_id} className="flex flex-wrap items-center justify-between gap-2 py-2">
              <span>
                <b className="text-navy">{names.get(h.student_id)}</b> <span className="text-ink-muted">· {h.reason}</span>
              </span>
              {a.status === 'done' && tpl ? (
                <button
                  type="button"
                  className="text-xs font-bold text-navy hover:underline disabled:opacity-60"
                  disabled={busy || !ready}
                  onClick={() =>
                    run(() => rpc('request_certificate', { p_template: tpl, p_student: h.student_id, p_related: null, p_justification: `${a.title}: ${h.reason}` }), {
                      success: `أُرسل طلب شهادة تكريم لـ ${h.name}`,
                    })
                  }
                >
                  طلب شهادة تكريم
                </button>
              ) : null}
            </li>
          ))}
        </ul>
      )}
      {a.status === 'done' && honorTemplates.length > 1 ? (
        <label className="mt-3 block text-sm font-bold text-gold-700">
          قالب شهادة التكريم :
          <select value={tpl} onChange={(e) => setTpl(e.target.value)} className={`${inputCls} ms-2 inline-block w-auto`}>
            {honorTemplates.map((t) => (
              <option key={t.id} value={t.id}>
                {t.name}
              </option>
            ))}
          </select>
        </label>
      ) : null}
      {noConsent.size && (a.can.photos || a.photos.length) ? (
        <p className="mt-3 text-xs font-bold text-warn-fg">
          لم يوافق ولي أمر {[...noConsent].map((id) => names.get(id)).join('، ')} على التصوير: لا ترفع صوراً تُظهره.
        </p>
      ) : null}
    </Card>
  );
}

function Photos({ a }: { a: Activity }) {
  const { busy, error, ready, run } = useAction();
  const [upErr, setUpErr] = useState<string | null>(null);
  const [uploading, setUploading] = useState(false);

  async function upload(files: FileList | null) {
    if (!files?.length) return;
    setUpErr(null);
    setUploading(true);
    try {
      for (const file of [...files]) {
        const fd = new FormData();
        fd.set('file', file);
        const res = await fetch(`/api/v1/activities/${a.id}/photos`, { method: 'POST', body: fd });
        if (!res.ok) {
          const b = (await res.json().catch(() => null)) as { message_ar?: string } | null;
          setUpErr(b?.message_ar ?? 'تعذّر رفع الصورة');
          break;
        }
      }
    } finally {
      setUploading(false);
      await run(async () => ({ ok: true as const, data: null }));
    }
  }

  return (
    <Card title="صور الفعالية (اختيارية)">
      {error || upErr ? <Notice kind="error">{upErr ?? error}</Notice> : null}
      <p className="mb-3 text-xs text-ink-muted">5 صور على الأكثر، تُعرض لمن يرى الفعالية فقط ولا تُنشر خارج النظام. لا ترفع صوراً لطلاب لم يوافق أولياؤهم على التصوير.</p>
      {a.photos.length ? (
        <div className="mb-3 grid grid-cols-2 gap-3 sm:grid-cols-3">
          {a.photos.map((p) => (
            <figure key={p.id} className="overflow-hidden rounded-xl border border-line">
              {/* eslint-disable-next-line @next/next/no-img-element */}
              <img src={`/api/v1/activity-photos/${p.id}`} alt={p.file_name} className="aspect-video w-full object-cover" />
              {a.can.photos ? (
                <button
                  type="button"
                  className="w-full py-1 text-xs font-bold text-bad-fg hover:bg-bad-bg disabled:opacity-60"
                  disabled={busy || !ready}
                  onClick={() =>
                    window.confirm('حذف الصورة؟') &&
                    run(async () => {
                      const res = await fetch(`/api/v1/activity-photos/${p.id}`, { method: 'DELETE' });
                      return res.ok ? { ok: true as const, data: null } : { ok: false as const, code: 'internal', message: 'تعذّر حذف الصورة' };
                    })
                  }
                >
                  حذف
                </button>
              ) : null}
            </figure>
          ))}
        </div>
      ) : null}
      {a.can.photos && a.photos.length < 5 ? (
        <label className={`${btnGhost} cursor-pointer`}>
          {uploading ? 'جارٍ الرفع…' : 'إضافة صور'}
          <input type="file" accept="image/jpeg,image/png,image/webp" multiple className="hidden" disabled={uploading} onChange={(e) => void upload(e.target.files)} />
        </label>
      ) : null}
    </Card>
  );
}
