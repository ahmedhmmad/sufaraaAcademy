'use client';

// D296 (spec/130): معلم الدورة يختار طلابها من أسماء طلاب المركز النشطين. الخادم يعيد الاسم والجنس فقط.
import { useRouter } from 'next/navigation';
import { useEffect, useState } from 'react';
import { btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

interface Row { id: string; full_name: string }

export function CourseStudentPicker({ circleId, circleName }: { circleId: string; circleName: string }) {
  const router = useRouter();
  const { busy, error, done, ready, run, setError } = useAction();
  const [q, setQ] = useState('');
  const [list, setList] = useState<{ items: Row[]; more: boolean } | null>(null);
  const [picked, setPicked] = useState<Map<string, string>>(new Map());
  const [saved, setSaved] = useState(0);

  useEffect(() => {
    let alive = true;
    const t = setTimeout(() => {
      void rpc<{ items: Row[]; more: boolean }>('course_center_students', { p_circle: circleId, p_query: q.trim() || null }).then((r) => {
        if (!alive) return;
        if (r.ok) setList(r.data);
        else setError(r.message);
      });
    }, 300);
    return () => {
      alive = false;
      clearTimeout(t);
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [circleId, q, saved]);

  const toggle = (s: Row) =>
    setPicked((p) => {
      const n = new Map(p);
      if (!n.delete(s.id)) n.set(s.id, s.full_name);
      return n;
    });

  return (
    <section className="space-y-3">
      <Field label="طلاب المركز" htmlFor="cs-q" hint="اختر من ينضم إلى الدورة، ويبقى كل طالب في حلقته">
        <input id="cs-q" type="search" value={q} onChange={(e) => setQ(e.target.value)} maxLength={100} placeholder="ابحث بأي جزء من الاسم" className={inputCls} />
      </Field>
      {list?.items.length ? (
        <ul className="grid max-h-80 gap-1 overflow-y-auto rounded-xl border border-line p-2 sm:grid-cols-2">
          {list.items.map((s) => (
            <li key={s.id}>
              <label className="flex cursor-pointer items-center gap-2 rounded-lg px-2 py-1.5 text-sm hover:bg-navy-50">
                <input type="checkbox" checked={picked.has(s.id)} onChange={() => toggle(s)} />
                {s.full_name}
              </label>
            </li>
          ))}
        </ul>
      ) : list ? (
        <p className="text-sm text-ink-muted">{q.trim() ? 'لا طالب بهذا الاسم في مركزك خارج الدورة.' : 'كل طلاب المركز مسجَّلون في الدورة.'}</p>
      ) : (
        <p className="text-sm text-ink-muted">جارٍ التحميل…</p>
      )}
      {list?.more ? <p className="text-xs text-ink-muted">تظهر أول 50 نتيجة. اكتب جزءاً من الاسم لتضييقها.</p> : null}
      {picked.size ? <p className="text-sm text-navy"><b>المختارون {picked.size}:</b> {[...picked.values()].join('، ')}</p> : null}
      <button type="button" className={btnPrimary} disabled={busy || !ready || !picked.size}
        onClick={() => run(() => rpc<{ enrolled: number }>('enroll_course_students', { p_circle: circleId, p_students: [...picked.keys()] }), {
          success: `سُجِّل المختارون في «${circleName}»`,
          refresh: false,
          onOk: () => {
            setPicked(new Map());
            setSaved((n) => n + 1);
            router.refresh();
          },
        })}>
        {busy ? 'جارٍ التسجيل…' : `تسجيل المختارين${picked.size ? ` (${picked.size})` : ''}`}
      </button>
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </section>
  );
}
