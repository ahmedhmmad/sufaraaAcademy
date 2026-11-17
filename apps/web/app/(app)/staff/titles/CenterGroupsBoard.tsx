'use client';

import { useState } from 'react';
import { btnDanger, btnGhost, btnPrimary, Field, inputCls, Notice } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';

export interface CenterGroup { id: string; name: string; centers: string[]; amir: string | null }
interface Opt { id: string; name: string }

/** أمراء المراكز (D120): مجموعة باسمها، ومراكزها، وأميرها. اللقب = مسمّى «أمير مراكز» + اسم المجموعة */
function GroupForm({ group, centers, staff, taken, amirTitle, onDone }: {
  group: CenterGroup | null; centers: Opt[]; staff: Opt[]; taken: Set<string>; amirTitle: string; onDone?: () => void;
}) {
  const { busy, error, done, ready, run } = useAction();
  const [name, setName] = useState(group?.name ?? '');
  const [sel, setSel] = useState<string[]>(group?.centers ?? []);
  const [amir, setAmir] = useState(group?.amir ?? '');
  const toggle = (id: string) => setSel(sel.includes(id) ? sel.filter((x) => x !== id) : [...sel, id]);

  async function save() {
    const g = await rpc<{ id: string }>('save_center_group', { p_id: group?.id ?? null, p_name: name, p_centers: sel });
    if (!g.ok) return g;
    if ((group?.amir ?? '') === amir) return g;
    return rpc('set_group_amir', { p_group: g.data.id, p_user: amir || null });
  }

  return (
    <div className="space-y-3 rounded-xl border border-line p-4">
      <div className="grid gap-3 sm:grid-cols-2">
        <Field label="اسم المجموعة" htmlFor={`g-n-${group?.id ?? 'new'}`} hint={name.trim() ? `اللقب: ${amirTitle} ${name.trim()}` : 'مثل: الدرداء'}>
          <input id={`g-n-${group?.id ?? 'new'}`} value={name} onChange={(e) => setName(e.target.value)} className={inputCls} />
        </Field>
        <Field label="الأمير" htmlFor={`g-a-${group?.id ?? 'new'}`}>
          <select id={`g-a-${group?.id ?? 'new'}`} value={amir} onChange={(e) => setAmir(e.target.value)} className={inputCls}>
            <option value="">بلا أمير</option>
            {staff.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}
          </select>
        </Field>
      </div>
      <fieldset>
        <legend className="mb-1 text-sm font-bold text-gold-700">مراكز المجموعة :</legend>
        <div className="flex flex-wrap gap-2">
          {centers.map((c) => {
            const other = taken.has(c.id) && !(group?.centers ?? []).includes(c.id);
            return (
              <label key={c.id} className={`flex items-center gap-1.5 rounded-full border px-3 py-1 text-sm ${sel.includes(c.id) ? 'border-gold bg-gold-soft font-bold text-navy' : 'border-line'} ${other ? 'opacity-50' : ''}`}>
                <input type="checkbox" checked={sel.includes(c.id)} disabled={other} onChange={() => toggle(c.id)} /> {c.name}
                {other ? <span className="text-xs text-ink-muted">(في مجموعة أخرى)</span> : null}
              </label>
            );
          })}
        </div>
      </fieldset>
      <div className="flex flex-wrap gap-2">
        <button type="button" className={btnPrimary} disabled={busy || !ready || name.trim().length < 2}
          onClick={() => run(save, { success: 'حُفظت المجموعة', onOk: () => { if (!group) { setName(''); setSel([]); setAmir(''); onDone?.(); } } })}>
          {group ? 'حفظ' : 'إنشاء المجموعة'}
        </button>
        {group ? (
          <button type="button" className={btnDanger} disabled={busy || !ready}
            onClick={() => window.confirm(`حذف مجموعة «${group.name}»؟ يفقد أميرها صلاحياته في مراكزها.`) && run(() => rpc('delete_center_group', { p_group: group.id }), { success: 'حُذفت المجموعة' })}>
            حذف المجموعة
          </button>
        ) : onDone ? <button type="button" className={btnGhost} onClick={onDone}>إلغاء</button> : null}
      </div>
      {error ? <Notice kind="error">{error}</Notice> : done ? <Notice kind="success">{done}</Notice> : null}
    </div>
  );
}

export function CenterGroupsBoard({ groups, centers, staff, amirTitle }: { groups: CenterGroup[]; centers: Opt[]; staff: Opt[]; amirTitle: string }) {
  const [adding, setAdding] = useState(false);
  const taken = new Set(groups.flatMap((g) => g.centers));
  return (
    <section className="space-y-3 rounded-2xl border border-line bg-white p-5 shadow-card">
      <div className="flex flex-wrap items-center gap-3">
        <h2 className="text-lg font-extrabold text-navy">أمراء المراكز</h2>
        <p className="text-sm text-ink-muted">للأمير صلاحيات مشرف المركز في كل مراكز مجموعته، ولا يحل محل مشرفها. لقبه: «{amirTitle}» واسم المجموعة.</p>
        {!adding ? <button type="button" className={`${btnGhost} ms-auto`} onClick={() => setAdding(true)}>مجموعة جديدة</button> : null}
      </div>
      {adding ? <GroupForm group={null} centers={centers} staff={staff} taken={taken} amirTitle={amirTitle} onDone={() => setAdding(false)} /> : null}
      {groups.map((g) => (
        <div key={g.id}>
          <p className="mb-1 font-bold text-navy">{amirTitle} {g.name}</p>
          <GroupForm group={g} centers={centers} staff={staff} taken={taken} amirTitle={amirTitle} />
        </div>
      ))}
      {!groups.length && !adding ? <p className="text-sm text-ink-muted">لا مجموعات بعد.</p> : null}
    </section>
  );
}
