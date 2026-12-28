'use client';

import { useRouter } from 'next/navigation';
import { useEffect, useMemo, useState, type FormEvent } from 'react';
import { btnGhost, btnPrimary, Card, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { defaultCommittee, parseExternal, type CommitteeStaff } from '@/lib/course-committee';
import { itemsError, itemsPayload, SUGGESTED_ITEMS, type ExamItemDraft, type ExamItemsMode } from '@/lib/course-exam-items';
import { EXAM_KIND_AR } from '@/lib/labels';
import { useAction } from '@/lib/use-action';
import { CommitteePicker } from './CommitteePicker';
import { ExamItemsPicker } from './ExamItemsPicker';

interface Props {
  templates: { id: string; name: string; kind: string; version: number }[];
  circles: { id: string; name: string; type: string; center_id: string }[];
  centers: { id: string; name: string }[];
  staff: { user_id: string; name: string; center_id: string }[];
  students: { id: string; name: string; center_id: string }[];
  /** معلم: حلقاته فقط، وهو المختبِر مبدئياً، واختبار التحفيظ بانتظار اعتماد المشرف (اختبار الدورة جاهز للرصد: D296) */
  teacherId?: string;
}

export function ExamCreateForm({ templates, circles, centers, staff, students, teacherId }: Props) {
  const router = useRouter();
  const { busy, error, ready, run, setError } = useAction();
  const [open, setOpen] = useState(false);
  const [kind, setKind] = useState('juz_test');
  const [scopeType, setScopeType] = useState<'circle' | 'center'>('circle');
  const [circleId, setCircleId] = useState('');
  const [centerId, setCenterId] = useState('');
  const [picked, setPicked] = useState<string[]>([]);

  const isCourse = kind.startsWith('course');
  // لجنة اختبار الدورة (spec/119)
  const [committeeStaff, setCommitteeStaff] = useState<CommitteeStaff[]>([]);
  const [members, setMembers] = useState<string[]>([]);
  const [external, setExternal] = useState('');
  // درجة اختبار الدورة (spec/120)
  const [marksMode, setMarksMode] = useState<ExamItemsMode>('full');
  const [items, setItems] = useState<ExamItemDraft[]>(SUGGESTED_ITEMS);
  const circle = circles.find((c) => c.id === circleId);
  const effectiveCenter = scopeType === 'circle' ? circle?.center_id ?? '' : centerId;
  const circleOptions = circles.filter((c) => (c.type === 'course') === isCourse);
  const templateOptions = templates.filter((t) => !t.kind.startsWith('course'));
  const examiners = useMemo(() => {
    const seen = new Set<string>();
    return staff.filter((s) => s.center_id === effectiveCenter && !seen.has(s.user_id) && !!seen.add(s.user_id));
  }, [staff, effectiveCenter]);
  const centerStudents = students.filter((s) => s.center_id === effectiveCenter);

  useEffect(() => {
    setCommitteeStaff([]);
    setMembers([]);
    if (!isCourse || !circleId) return;
    let alive = true;
    void rpc<CommitteeStaff[]>('course_exam_staff', { p_circle: circleId }).then((res) => {
      if (!alive) return;
      if (!res.ok) return setError(res.message);
      setCommitteeStaff(res.data);
      setMembers(defaultCommittee(res.data, teacherId));
    });
    return () => {
      alive = false;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [isCourse, circleId]);

  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    const at = String(f.get('scheduled_at') ?? '');
    // الحقول الإلزامية قبل الإرسال (النموذج noValidate): رسالة واضحة بدل خطأ من الخادم
    const missing = [
      String(f.get('title') ?? '').trim().length < 2 && 'عنوان الاختبار',
      !isCourse && !String(f.get('template') ?? '') && 'قالب التقييم',
      isCourse ? !members.length && !parseExternal(external).length && 'لجنة الاختبار' : !teacherId && !String(f.get('examiner') ?? '') && 'المختبِر',
      isCourse || scopeType === 'circle' ? !circleId && (isCourse ? 'الدورة' : 'الحلقة') : !centerId && 'المركز',
      !isCourse && scopeType === 'center' && picked.length === 0 && 'المختبَرون',
    ].filter(Boolean);
    if (missing.length) {
      setError(`أكمل: ${missing.join('، ')}`);
      return;
    }
    const badItems = isCourse && marksMode === 'items' ? itemsError(items) : null;
    if (badItems) {
      setError(badItems);
      return;
    }
    const res = await run(
      () =>
        isCourse
          ? rpc<{ id: string }>('create_course_exam', {
              p_circle: circleId,
              p_title: String(f.get('title')),
              p_kind: kind,
              p_template_id: null,
              p_items: itemsPayload(marksMode, items),
              p_committee: members,
              p_external: parseExternal(external),
              p_scheduled_at: at ? new Date(at).toISOString() : null,
              p_client_op_id: crypto.randomUUID(),
            })
          : rpc<{ id: string }>('create_exam', {
          p_title: String(f.get('title')),
          p_kind: kind,
          p_template_id: String(f.get('template')),
          p_examiner: teacherId ?? String(f.get('examiner')),
          p_circle: scopeType === 'circle' ? circleId : null,
          p_center: scopeType === 'center' ? centerId : null,
          p_candidates: scopeType === 'center' ? picked : null,
          p_scheduled_at: at ? new Date(at).toISOString() : null,
          p_client_op_id: crypto.randomUUID(),
        }),
      { refresh: false },
    );
    if (res) router.push(`/exams/${res.id}`);
  }

  if (!open) {
    return (
      <div>
        <button type="button" className={btnPrimary} onClick={() => setOpen(true)}>
          اختبار جديد
        </button>
      </div>
    );
  }

  return (
    <Card title="اختبار جديد">
      <form method="post" onSubmit={onSubmit} className="space-y-4" noValidate>
        <div className="grid gap-3 sm:grid-cols-2">
          <Field label="عنوان الاختبار" htmlFor="x-title">
            <input id="x-title" name="title" required minLength={2} maxLength={160} className={inputCls} />
          </Field>
          <Field label="النوع" htmlFor="x-kind">
            <select
              id="x-kind"
              value={kind}
              onChange={(e) => {
                setKind(e.target.value);
                setCircleId('');
              }}
              className={inputCls}
            >
              {Object.entries(EXAM_KIND_AR).filter(([k]) => k !== 'program_final').map(([k, l]) => (
                <option key={k} value={k}>
                  {l}
                </option>
              ))}
            </select>
          </Field>
          {isCourse ? null : (
            <Field label="قالب التقييم" htmlFor="x-template" hint="تُنسخ نسخته الحالية إلى الاختبار فلا يتأثر بتعديل القالب لاحقاً">
              <select id="x-template" name="template" required defaultValue="" className={inputCls}>
                <option value="" disabled>
                  اختر القالب
                </option>
                {templateOptions.map((t) => (
                  <option key={t.id} value={t.id}>
                    {t.name} (الإصدار {t.version})
                  </option>
                ))}
              </select>
            </Field>
          )}
          <Field label={isCourse ? 'موعد الاختبار (اختياري)' : 'موعد الاختبار (اختياري الآن، ويلزم للجدولة)'} htmlFor="x-at">
            <input id="x-at" name="scheduled_at" type="datetime-local" className={inputCls} />
          </Field>
        </div>

        {isCourse ? <ExamItemsPicker mode={marksMode} onMode={setMarksMode} items={items} onItems={setItems} /> : null}

        <fieldset className="space-y-3">
          <legend className="text-sm font-medium text-ink">المختبَرون</legend>
          <div className={isCourse ? 'hidden' : 'flex flex-wrap gap-4 text-sm'}>
            <label className="inline-flex items-center gap-1.5">
              <input type="radio" checked={scopeType === 'circle'} onChange={() => setScopeType('circle')} /> حلقة (المسجَّلون فيها الآن)
            </label>
            <label className="inline-flex items-center gap-1.5">
              <input type="radio" checked={scopeType === 'center'} onChange={() => setScopeType('center')} /> طلاب مختارون من مركز
            </label>
          </div>
          {isCourse || scopeType === 'circle' ? (
            <Field label={isCourse ? 'الدورة (المسجَّلون فيها الآن)' : 'الحلقة'} htmlFor="x-circle">
              <select id="x-circle" value={circleId} onChange={(e) => setCircleId(e.target.value)} required className={inputCls}>
                <option value="" disabled>
                  {isCourse ? 'اختر الدورة' : 'اختر الحلقة'}
                </option>
                {circleOptions.map((c) => (
                  <option key={c.id} value={c.id}>
                    {c.name}
                  </option>
                ))}
              </select>
            </Field>
          ) : (
            <>
              <Field label="المركز" htmlFor="x-center">
                <select
                  id="x-center"
                  value={centerId}
                  onChange={(e) => {
                    setCenterId(e.target.value);
                    setPicked([]);
                  }}
                  required
                  className={inputCls}
                >
                  <option value="" disabled>
                    اختر المركز
                  </option>
                  {centers.map((c) => (
                    <option key={c.id} value={c.id}>
                      {c.name}
                    </option>
                  ))}
                </select>
              </Field>
              {effectiveCenter ? (
                <div className="max-h-48 overflow-y-auto rounded-lg border border-line p-2 text-sm">
                  {centerStudents.length ? (
                    centerStudents.map((s) => (
                      <label key={s.id} className="flex items-center gap-2 py-0.5">
                        <input
                          type="checkbox"
                          checked={picked.includes(s.id)}
                          onChange={(e) => setPicked(e.target.checked ? [...picked, s.id] : picked.filter((x) => x !== s.id))}
                        />
                        {s.name}
                      </label>
                    ))
                  ) : (
                    <span className="text-ink-muted">لا طلاب نشطون في هذا المركز.</span>
                  )}
                </div>
              ) : null}
            </>
          )}
        </fieldset>

        {isCourse ? (
          circleId ? <CommitteePicker staff={committeeStaff} members={members} onMembers={setMembers} external={external} onExternal={setExternal} /> : null
        ) : (
        <Field label="المختبِر (من طاقم المركز)" htmlFor="x-examiner" hint="لا يعتمد المختبِر نتيجة اختبار هو مختبِره">
          <select id="x-examiner" name="examiner" required defaultValue="" className={inputCls} disabled={!effectiveCenter}>
            <option value="" disabled>
              {effectiveCenter ? 'اختر المختبِر' : 'اختر الحلقة أو المركز أولاً'}
            </option>
            {examiners.map((s) => (
              <option key={s.user_id} value={s.user_id}>
                {s.name}
              </option>
            ))}
          </select>
        </Field>
        )}

        <div className="flex flex-wrap items-center gap-3">
          <button type="submit" className={btnPrimary} disabled={busy || !ready}>
            {busy ? 'جارٍ الإنشاء…' : 'إنشاء الاختبار'}
          </button>
          <button type="button" className={btnGhost} onClick={() => setOpen(false)}>
            إغلاق
          </button>
          {error ? <Notice kind="error">{error}</Notice> : null}
        </div>
      </form>
    </Card>
  );
}
