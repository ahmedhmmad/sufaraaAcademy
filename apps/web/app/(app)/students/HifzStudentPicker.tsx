'use client';

// D300 (spec/132): معلم حلقة التحفيظ يبحث في طلاب مركزه بأي جزء من الاسم أو برقم الهوية، ويرى حلقة كل طالب الحالية.
import { useEffect, useState } from 'react';
import { Field, inputCls, Notice } from '@/components/ui';
import { adminApi, rpc } from '@/lib/client-api';
import { FIND_REASON, type FindResult } from '@/lib/student-find';
import { HifzEnrollCard, type CenterStudent } from './HifzEnrollCard';
import type { TeacherFormCircle } from './TeacherStudentForm';

const isNumber = (q: string) => /^[\d٠-٩\s-]{5,}$/.test(q);

export function HifzStudentPicker({ circle, hifzPrograms }: { circle: TeacherFormCircle; hifzPrograms: { code: string; name: string }[] }) {
  const [q, setQ] = useState('');
  const [list, setList] = useState<{ items: CenterStudent[]; more: boolean } | null>(null);
  const [empty, setEmpty] = useState('');
  const [picked, setPicked] = useState<CenterStudent | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [done, setDone] = useState<string | null>(null);
  const [saved, setSaved] = useState(0);

  useEffect(() => {
    let alive = true;
    const t = setTimeout(async () => {
      const text = q.trim();
      if (isNumber(text)) {
        const r = await adminApi<FindResult>(`/circles/${circle.id}/find-student`, { national_id: text });
        if (!alive) return;
        setError(r.ok ? null : r.message);
        if (!r.ok) return;
        const x = r.data;
        setList({ items: x.found ? [{ id: x.student.id, full_name: x.student.full_name, current_circle: x.student.current_circle ?? null }] : [], more: false });
        setEmpty(x.found ? '' : x.reason === 'other_center_transfer' ? `الطالب في ${x.transfer?.center ?? 'مركز آخر'}: اطلب نقله من «من مركز آخر».` : (x.reason && FIND_REASON[x.reason]) || 'لا طالب بهذا الرقم في مركزك.');
        return;
      }
      const r = await rpc<{ items: CenterStudent[]; more: boolean }>('course_center_students', { p_circle: circle.id, p_query: text || null });
      if (!alive) return;
      setError(r.ok ? null : r.message);
      if (!r.ok) return;
      setList(r.data);
      setEmpty(text ? 'لا طالب بهذا الاسم في مركزك خارج حلقتك.' : 'كل طلاب المركز في حلقتك.');
    }, 300);
    return () => {
      alive = false;
      clearTimeout(t);
    };
  }, [circle.id, q, saved]);

  return (
    <section className="space-y-3">
      <Field label="طلاب المركز" htmlFor="hs-q" hint="للطالب حلقة تحفيظ واحدة في المركز، ومعها أي عدد من الدورات">
        <input id="hs-q" type="search" value={q} onChange={(e) => { setQ(e.target.value); setPicked(null); setDone(null); }} maxLength={100} placeholder="ابحث بأي جزء من الاسم، أو برقم الهوية" className={inputCls} />
      </Field>
      {list?.items.length ? (
        <ul className="grid max-h-80 gap-1 overflow-y-auto rounded-xl border border-line p-2 sm:grid-cols-2">
          {list.items.map((s) => (
            <li key={s.id}>
              <button type="button" aria-pressed={picked?.id === s.id} onClick={() => { setPicked(s); setDone(null); }}
                className={`w-full rounded-lg px-3 py-2 text-start text-sm ${picked?.id === s.id ? 'bg-gold-soft' : 'hover:bg-navy-50'}`}>
                <span className="block font-bold text-navy">{s.full_name}</span>
                <span className="block text-xs text-ink-muted">{s.current_circle ? `في حلقة: ${s.current_circle}` : 'ليس في حلقة'}</span>
              </button>
            </li>
          ))}
        </ul>
      ) : (
        <p className="text-sm text-ink-muted">{list ? empty : error ? '' : 'جارٍ التحميل…'}</p>
      )}
      {list?.more ? <p className="text-xs text-ink-muted">تظهر أول 50 نتيجة. اكتب جزءاً من الاسم لتضييقها.</p> : null}
      {picked ? (
        <HifzEnrollCard key={picked.id} circle={circle} student={picked} hifzPrograms={hifzPrograms}
          onDone={(m) => { setPicked(null); setDone(m); setSaved((n) => n + 1); }} />
      ) : null}
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </section>
  );
}
