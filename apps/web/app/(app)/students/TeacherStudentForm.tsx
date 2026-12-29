'use client';

// نموذج المعلم لإضافة طالب في حلقته أو تعديله (D147، spec/60): الاسم، والبرنامج الرئيسي (من نوع الحلقة) والفرعي،
// وبيانات الحساب، ورقم الطالب ورقم ولي الأمر، وخطة الشهر بالصفحات، وحقول نموذج الطلاب (D148، spec/61).
// الإضافة: إنشاء الحساب (Admin API بحلقة المعلم) ثم التسجيل في الحلقة ثم الحفظ؛ والتعديل: الحفظ وحده.
// وفي التعديل «الحفظ والاتجاه» لبرامج الحفظ بالمصحف: الاتجاه وجزء البداية وآخر موضع، بلا قفل (D173 يعدّل D78)،
// لمن له students.edit_progress. والحفظ بدالة واحدة لكل الأدوار (save_student، D173).
import { defaultProgramOf } from '@/lib/default-program';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useState, type FormEvent, type ReactNode } from 'react';
import { CredentialsBox } from '@/components/CredentialsBox';
import { btnPrimary, inputCls } from '@/components/ui';
import { adminApi, rpc, saveNationalIdChange, type CompletedIdentity, type SwitchedLogin } from '@/lib/client-api';
import { AHKAM, DELIVERY } from '@/lib/labels';
import { normalizePhone, PHONE_HINT } from '@/lib/phone';
import { pagesToQuarters } from '@/lib/quarters';
import { useAction } from '@/lib/use-action';
import { positionOf, quranIndex, SURAHS } from '@/lib/quran';
import { nationalIdToUsername } from '@/lib/identity';

export interface TeacherFormCircle { id: string; name: string; center: string; type: 'hifz' | 'course'; programs: string[]; default_program?: string | null }
export interface TeacherFormStudent {
  id: string;
  full_name: string;
  gender: string | null;
  login: string | null;
  circle: TeacherFormCircle | null;
  program: string | null;
  course_program: string | null;
  whatsapp_hint: string | null;
  guardian_hint: string | null;
  plan_pages: string;
  /** D297: الفاعل يدرّسه في دورة لا في حلقة تحفيظ، فتُخفى حقول التحفيظ */
  course_only?: boolean;
  national_id_hint: string | null;
  /** D228: سُجِّل من تقرير المعلم باسم مستخدم مؤقت، وحسابه موقوف حتى رقم هويته */
  pending_identity?: boolean;
  birth_date: string | null;
  birth_set: boolean;
  delivery_mode: string | null;
  memorized_juz: number | null;
  ahkam_courses: string[];
  start_date: string | null;
  /** الحفظ والاتجاه (D173): الاتجاه وجزء البداية وآخر آية وصلها (الفهرس العام 1..6236)؛ editable بصلاحية students.edit_progress */
  plan?: { start_juz: number; direction: 'asc' | 'desc'; last_idx: number | null; editable: boolean };
}

function F({ label, children }: { label: string; children: ReactNode }) {
  return (
    <label className="block">
      <span className="mb-1.5 block text-sm font-bold text-gold-700">{label}</span>
      {children}
    </label>
  );
}

export function TeacherStudentForm({
  circles,
  hifzPrograms,
  coursePrograms,
  student,
}: {
  circles: TeacherFormCircle[];
  hifzPrograms: { code: string; name: string; measure?: string }[];
  coursePrograms: { id: string; name: string }[];
  student?: TeacherFormStudent;
}) {
  const router = useRouter();
  const { busy, error, ready, run, setError } = useAction();
  const [circleId, setCircleId] = useState(student?.circle?.id ?? circles[0]?.id ?? '');
  const [switchedTo, setSwitchedTo] = useState<{ username: string; studentId: string } | null>(null);
  const [created, setCreated] = useState<{ login: string; password: string; studentId: string } | null>(null);
  // حساب أُنشئ وتعذّر تسجيله أو حفظه (مثل حلقة لا تناسب جنس الطالب): الإعادة تكمل عليه ولا تنشئ حساباً ثانياً
  const [pending, setPending] = useState<{ id: string; login: string; password: string } | null>(null);
  const [birthFocus, setBirthFocus] = useState(false);
  // D238: رقم الهوية المكتوب (لعرض خيار اعتماده اسماً للدخول) وقرار المعلم فيه
  const [typedId, setTypedId] = useState('');
  const [switchLogin, setSwitchLogin] = useState(true);
  const idLogin = nationalIdToUsername(typedId);
  const canSwitch = !!student && !student.pending_identity && !!idLogin && idLogin !== student.login;
  const birthHidden = !!student?.birth_set && !student.birth_date && !birthFocus;
  const circle = student?.circle ?? circles.find((c) => c.id === circleId) ?? null;
  // D297: معلم الدورة لا يرى قسماً ولا دورة يختارها، ولا حقول التحفيظ (مسؤولية معلم التحفيظ)؛ وما لا يُرسل يبقى كما هو
  const newInCourse = !student && circle?.type === 'course';
  const courseOnly = newInCourse || !!student?.course_only;
  const [programCode, setProgramCode] = useState(student?.program ?? (circle?.type === 'hifz' ? defaultProgramOf(circle.programs, (circle as TeacherFormCircle).default_program) : '') ?? hifzPrograms[0]?.code ?? '');
  // برامج الحفظ بالمصحف (تحفيظ، تسميع، مراجعة، تثبيت) لا برامج الكتاب، ولا الدورات
  const showDirection = !!student?.plan && circle?.type === 'hifz' && (hifzPrograms.find((p) => p.code === programCode)?.measure ?? 'quran') !== 'book';
  const lastPos = student?.plan?.last_idx ? positionOf(student.plan.last_idx) : null;
  const [lastSurah, setLastSurah] = useState(lastPos ? String(lastPos.surah.number) : '');
  const [direction, setDirection] = useState(student?.plan?.direction ?? 'asc');
  const [startJuz, setStartJuz] = useState(String(student?.plan?.start_juz ?? 1));

  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    const v = (k: string) => String(f.get(k) ?? '').trim();
    const wa = normalizePhone(v('whatsapp'));
    if (!wa.ok) return setError(`رقم الطالب غير صالح: ${PHONE_HINT}`);
    const gp = normalizePhone(v('guardian_phone'));
    if (!gp.ok) return setError(`رقم ولي الأمر غير صالح: ${PHONE_HINT}`);
    const planRaw = v('plan_pages');
    const planQ = planRaw ? pagesToQuarters(planRaw) : null;
    if (planRaw && (planQ === null || !Number.isInteger(planQ))) return setError('خطة الشهر عدد صفحات بمضاعفات الربع (مثل 20 أو 12.5)');
    if (!circle) return setError('اختر الحلقة');
    const program = circle.type === 'hifz' ? v('program') || null : null;
    const courseProgram = circle.type === 'course' ? v('course_program') || null : null;
    const juzRaw = v('memorized_juz');
    if (juzRaw && !/^([0-9]|[12][0-9]|30)$/.test(juzRaw)) return setError('عدد الأجزاء التي يحفظها من 0 إلى 30');
    const nidRaw = v('national_id');
    if (nidRaw && !/^[0-9A-Za-z\s\-_.]{4,30}$/.test(nidRaw)) return setError('رقم الهوية غير صالح: أرقام وحروف لاتينية فقط (4 إلى 30 خانة)');
    const birth = v('birth_date');
    const start = v('start_date');
    // آخر موضع: السورة من القائمة والآية ضمن عدد آياتها
    let lastIdx: number | null = null;
    if (showDirection && student?.plan?.editable && v('last_surah')) {
      lastIdx = quranIndex(Number(v('last_surah')), Number(v('last_ayah')));
      if (lastIdx === null) {
        const s = SURAHS[Number(v('last_surah')) - 1];
        return setError(`آخر موضع: رقم الآية في سورة ${s?.name ?? ''} من 1 إلى ${s?.count ?? ''}`);
      }
    }
    const completed: { value: CompletedIdentity | null } = { value: null };
    const switched: { value: SwitchedLogin | null } = { value: null };
    // D238: التسجيل الجديد برقم الهوية وحده، وهو اسم الدخول
    const newLogin = nationalIdToUsername(nidRaw);
    if (!student && !pending && !newLogin) return setError('رقم الهوية مطلوب: أرقام وحروف لاتينية فقط (4 إلى 30 خانة)، وهو اسم دخول الطالب');
    if (student?.pending_identity && !nidRaw) return setError('أدخل رقم هوية الطالب: حسابه موقوف حتى إدخاله («بيانات ناقصة»)');
    const save = async (id: string) => {
      const saved = await rpc('save_student', {
        p_student: id,
        p_full_name: v('full_name'),
        p_gender: v('gender'),
        p_program: program,
        p_course_program: courseProgram,
        p_whatsapp: wa.value,
        p_guardian_phone: gp.value,
        p_plan_quarters: planQ,
        p_birth_date: /^\d{4}-\d{2}-\d{2}$/.test(birth) && birth !== student?.birth_date ? birth : null,
        p_delivery_mode: v('delivery_mode') || null,
        p_memorized_juz: juzRaw ? Number(juzRaw) : null,
        p_ahkam: f.getAll('ahkam').map(String),
        p_start_date: start && start !== student?.start_date ? start : null,
      });
      if (!saved.ok) return saved;
      const nid = await saveNationalIdChange(id, nidRaw, false, student?.national_id_hint ?? null, canSwitch && switchLogin);
      if (nid && !nid.ok) return nid;
      // D228: اكتمل حساب الطالب المؤقت بهويته: يُعرض اسم الدخول وكلمة البداية مرة واحدة
      if (nid?.ok && nid.data.identity) completed.value = nid.data.identity;
      if (nid?.ok && nid.data.switched) switched.value = nid.data.switched;
      // الحفظ والاتجاه: يُرسل ما تغيّر منها فقط (تغيير الاتجاه أو البداية يعيد اشتقاق الإتمامات في الخادم)
      const plan = student?.plan;
      if (plan && showDirection && plan.editable) {
        const juz = Number(v('start_juz'));
        const dir = v('direction');
        const planChanged = juz !== plan.start_juz || dir !== plan.direction;
        const posChanged = lastIdx !== null && lastIdx !== plan.last_idx;
        if (planChanged || posChanged) {
          const set = await rpc('save_student_progress', {
            p_student: id,
            p_direction: planChanged ? dir : null,
            p_start_juz: planChanged ? juz : null,
            p_last_idx: posChanged ? lastIdx : null,
          });
          if (!set.ok) return set;
        }
      }
      return saved;
    };

    if (student) {
      await run(() => save(student.id), {
        refresh: false,
        onOk: () => {
          if (completed.value) setCreated({ login: completed.value.username, password: completed.value.temporary_password, studentId: student.id });
          else if (switched.value) setSwitchedTo({ username: switched.value.username, studentId: student.id });
          else router.push(`/students/${student.id}`);
        },
      });
      return;
    }
    const login = newLogin ?? pending?.login ?? '';
    const password = { value: '' };
    await run(
      async () => {
        let id = pending?.id;
        if (pending) password.value = pending.password;
        else {
          const made = await adminApi<{ temporary_password: string; student_id?: string }>('/users', {
            kind: 'student',
            full_name: v('full_name'),
            center_id: circle.center,
            circle_id: circle.id,
            username: login,
            gender: v('gender'),
          });
          if (!made.ok) return made;
          id = made.data.student_id;
          password.value = made.data.temporary_password;
          if (!id) return { ok: false as const, code: 'not_found', message: 'تعذّر إنشاء ملف الطالب' };
          setPending({ id, login, password: password.value });
        }
        if (!id) return { ok: false as const, code: 'not_found', message: 'تعذّر إنشاء ملف الطالب' };
        // برنامج لا تقدّمه الحلقة بعد يُضاف إليها عند الحفظ (teacher_save_student)، فالتسجيل بالافتراضي
        const en = await rpc('enroll_student', { p_student: id, p_circle: circle.id, p_client_op_id: crypto.randomUUID(), p_program: program && circle.programs.includes(program) ? program : null });
        if (!en.ok && en.code !== 'conflict') return en;
        const sv = await save(id);
        if (!sv.ok) return sv;
        return { ok: true as const, data: { studentId: id } };
      },
      { refresh: false, onOk: (d) => {
        setPending(null);
        setCreated({ login: pending?.login ?? login, password: password.value, studentId: d.studentId });
        if (newInCourse) router.refresh();
      } },
    );
  }

  if (switchedTo)
    return (
      <div className="card space-y-4">
        <p className="rounded-xl border border-gold bg-gold-soft px-4 py-3 text-sm font-bold text-navy">
          صار اسم دخول الطالب رقم هويته: <bdi dir="ltr" className="font-extrabold">{switchedTo.username}</bdi>. كلمة مروره كما هي، ولا يصلح اسم الدخول القديم بعد الآن، فأخبره بالاسم الجديد.
        </p>
        <Link className="gold-button inline-flex" href={`/students/${switchedTo.studentId}`}>
          فتح ملف الطالب
        </Link>
      </div>
    );

  if (created)
    return (
      <div className="card space-y-4">
        <CredentialsBox title={student ? 'اكتملت بيانات الطالب وفُعِّل حسابه: سلّمه اسم الدخول وكلمة المرور' : 'أُنشئ حساب الطالب'} login={created.login} password={created.password} onClose={() => setCreated(null)} />
        {newInCourse ? (
          <button type="button" className={btnPrimary} onClick={() => { setCreated(null); setTypedId(''); }}>إضافة طالب آخر</button>
        ) : (
          <Link className="gold-button inline-flex" href={`/students/${created.studentId}`}>
            فتح ملف الطالب
          </Link>
        )}
      </div>
    );

  return (
    <form onSubmit={onSubmit} className="space-y-5 rounded-2xl border border-line bg-white p-5 shadow-card sm:p-6">
      <div className="grid gap-4 md:grid-cols-2">
        <F label="اسم الطالب :">
          <input name="full_name" required minLength={2} defaultValue={student?.full_name ?? ''} className={inputCls} />
        </F>
        <F label="الجنس :">
          <select name="gender" required defaultValue={student?.gender ?? ''} className={inputCls}>
            <option value="" disabled>اختر</option>
            <option value="m">ذكر</option>
            <option value="f">أنثى</option>
          </select>
        </F>
        {!student && circles.length > 1 ? (
          <F label="الحلقة :">
            <select value={circleId} onChange={(e) => { setCircleId(e.target.value); const n = circles.find((c) => c.id === e.target.value); if (n?.type === 'hifz') setProgramCode(defaultProgramOf(n.programs, n.default_program)); }} className={inputCls}>
              {circles.map((c) => (
                <option key={c.id} value={c.id}>{c.name}</option>
              ))}
            </select>
          </F>
        ) : null}
        {courseOnly ? null : <>
        <F label="البرنامج الرئيسي :">
          <input readOnly value={circle ? (circle.type === 'course' ? 'قسم الدورات' : 'قسم التحفيظ') : '—'} className={`${inputCls} bg-paper`} />
        </F>
        <F label="البرنامج الفرعي :">
          {circle?.type === 'course' ? (
            <select key="course" name="course_program" defaultValue={student?.course_program ?? ''} className={inputCls}>
              <option value="">دورة الحلقة</option>
              {coursePrograms.map((p) => (
                <option key={p.id} value={p.id}>{p.name}</option>
              ))}
            </select>
          ) : (
            <select key="hifz" name="program" value={programCode} onChange={(e) => setProgramCode(e.target.value)} className={inputCls}>
              {hifzPrograms.map((p) => (
                <option key={p.code} value={p.code}>{p.name}</option>
              ))}
            </select>
          )}
        </F>
        </>}
        {student || pending ? (
          <F label="اسم الدخول :">
            <input readOnly dir="ltr" value={student?.login ?? pending?.login ?? '—'} className={`${inputCls} bg-paper`} />
          </F>
        ) : null}
        {student?.pending_identity ? (
          <p role="note" className="rounded-xl border border-gold bg-gold-soft px-3 py-2 text-sm font-bold text-gold-700 sm:col-span-2">
            بيانات ناقصة: سُجِّل الطالب من تقرير المعلم باسم دخول مؤقت ({student.login}) وحسابه موقوف. أدخل رقم هويته فيصير اسم دخوله رقم الهوية ويُفعَّل حسابه.
          </p>
        ) : null}
        <F label="رقم الهوية :">
          <input name="national_id" required={!student && !pending} dir="ltr" maxLength={30} autoComplete="off" onInput={(e) => setTypedId(e.currentTarget.value)} placeholder={student?.national_id_hint ?? ''} className={inputCls} />
          {!student && !pending ? <span className="mt-1 block text-xs text-ink-muted">هو اسم دخول الطالب</span> : null}
        </F>
        {canSwitch ? (
          <label className="flex cursor-pointer items-start gap-2 rounded-xl border border-line bg-paper px-3 py-2 text-sm text-navy sm:col-span-2">
            <input type="checkbox" checked={switchLogin} onChange={(e) => setSwitchLogin(e.target.checked)} className="mt-1 h-4 w-4 accent-gold" />
            <span>
              اعتماد رقم الهوية اسماً للدخول بدل «<bdi dir="ltr">{student?.login}</bdi>» (إن لم يكن الرقم مسجَّلاً لطالب آخر). تبقى كلمة مروره كما هي، ويتوقف الاسم القديم.
            </span>
          </label>
        ) : null}
        <F label="تاريخ الميلاد :">
          <input
            name="birth_date"
            type={birthHidden ? 'text' : 'date'}
            dir="ltr"
            placeholder={birthHidden ? '••••-••-••' : ''}
            onFocus={() => setBirthFocus(true)}
            defaultValue={student?.birth_date ?? ''}
            className={inputCls}
          />
        </F>
        <F label="رقم الطالب :">
          <input name="whatsapp" dir="ltr" inputMode="tel" placeholder={student?.whatsapp_hint ?? ''} className={inputCls} />
        </F>
        <F label="رقم ولي الأمر :">
          <input name="guardian_phone" dir="ltr" inputMode="tel" placeholder={student?.guardian_hint ?? ''} className={inputCls} />
        </F>
        {courseOnly ? null : <>
        <F label="نظام التسميع :">
          <select name="delivery_mode" defaultValue={student?.delivery_mode ?? ''} className={inputCls}>
            {student?.delivery_mode ? null : <option value="">اختر</option>}
            {Object.entries(DELIVERY).map(([k, label]) => (
              <option key={k} value={k}>{label}</option>
            ))}
          </select>
        </F>
        <F label="عدد الأجزاء التي يحفظها :">
          <input name="memorized_juz" inputMode="numeric" defaultValue={student?.memorized_juz ?? ''} className={inputCls} />
        </F>
        </>}
        <F label={courseOnly ? 'تاريخ الالتحاق بالدورة :' : 'تاريخ الالتحاق بالحلقة :'}>
          <input name="start_date" type="date" dir="ltr" defaultValue={student?.start_date ?? ''} className={inputCls} />
        </F>
        {showDirection && student?.plan ? (
          <>
            <F label="اتجاه الحفظ :">
              <select
                name="direction"
                value={direction}
                onChange={(e) => {
                  setDirection(e.target.value as 'asc' | 'desc');
                  // من الفاتحة نزولاً يبدأ من الجزء 1، ومن الناس صعوداً يبدأ من الجزء 30 (يمكن تغييره بعدها)
                  setStartJuz(e.target.value === 'desc' ? '30' : '1');
                }}
                disabled={!student.plan.editable}
                className={inputCls}
              >
                <option value="asc">تنازلي (من سورة الفاتحة نزولاً)</option>
                <option value="desc">تصاعدي (من سورة الناس صعوداً)</option>
              </select>
            </F>
            <F label="جزء البداية :">
              <select name="start_juz" value={startJuz} onChange={(e) => setStartJuz(e.target.value)} disabled={!student.plan.editable} className={inputCls}>
                {Array.from({ length: 30 }, (_, i) => i + 1).map((j) => (
                  <option key={j} value={j}>الجزء {j}</option>
                ))}
              </select>
            </F>
            <F label="آخر سورة وصلها :">
              <select name="last_surah" value={lastSurah} onChange={(e) => setLastSurah(e.target.value)} disabled={!student.plan.editable} className={inputCls}>
                <option value="">— لم يُحدَّد —</option>
                {SURAHS.map((s) => (
                  <option key={s.number} value={s.number}>{s.number}. {s.name}</option>
                ))}
              </select>
            </F>
            <F label="آخر آية وصلها :">
              <input
                name="last_ayah"
                type="number"
                min={1}
                max={SURAHS[Number(lastSurah) - 1]?.count ?? 286}
                required={!!lastSurah}
                disabled={!student.plan.editable || !lastSurah}
                defaultValue={lastPos?.ayah ?? ''}
                dir="ltr"
                className={inputCls}
              />
            </F>
          </>
        ) : null}
        {courseOnly ? null : (
          <F label="خطة الشهر (صفحات) :">
            <input name="plan_pages" inputMode="decimal" defaultValue={student?.plan_pages ?? ''} className={inputCls} />
          </F>
        )}
      </div>
      <fieldset>
        <legend className="mb-1.5 text-sm font-bold text-gold-700">الدورات الحاصل عليها :</legend>
        <div className="flex flex-wrap gap-2">
          {Object.entries(AHKAM).map(([k, label]) => (
            <label key={k} className="inline-flex cursor-pointer items-center gap-2 rounded-full border border-line bg-white px-3 py-1.5 text-sm text-navy has-[:checked]:border-gold has-[:checked]:bg-gold-50">
              <input type="checkbox" name="ahkam" value={k} defaultChecked={student?.ahkam_courses.includes(k)} className="h-4 w-4 accent-gold" />
              {label}
            </label>
          ))}
        </div>
      </fieldset>
      {error ? <p role="alert" className="rounded-xl border border-bad-bd bg-bad-bg px-4 py-2.5 text-sm font-bold text-bad-fg">{error}</p> : null}
      {error && !student ? <p className="text-sm text-ink-muted">{newInCourse ? 'إن كان الطالب مسجَّلاً من قبل فاختره من «من طلاب المركز»، أو اطلب ضمه من «من مركز آخر».' : 'إن كان الطالب مسجَّلاً من قبل فابحث عنه برقم هويته في «طالب مسجَّل سابقاً»، وإن كان من مركز آخر فيضيفه المشرف.'}</p> : null}
      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" disabled={busy || !ready} className={btnPrimary}>
          {busy ? 'جارٍ الحفظ…' : student ? 'حفظ' : 'إضافة الطالب'}
        </button>
        <Link href={student ? `/students/${student.id}` : newInCourse ? `/courses/${circle.id}` : '/students'} className="text-sm font-bold text-ink-muted hover:text-navy">
          إلغاء
        </Link>
      </div>
    </form>
  );
}
