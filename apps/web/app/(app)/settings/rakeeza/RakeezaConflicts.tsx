'use client';

// تعارضات مزامنة الركيزة (D231 ب، spec/93 §2): حقل عُدِّل في سفراء وتغيّر في الركيزة. لكل صف «احتفظ بسفراء» أو «اعتمد الركيزة»،
// و«للكل» (الهوية المكررة لا تُعتمد جماعياً). القرار في سجل التعديلات. الهوية تظهر بآخر 4 أرقام فقط.
import { Badge, btnGhost, btnPrimary, Empty } from '@/components/ui';
import { rpc } from '@/lib/client-api';
import { useAction } from '@/lib/use-action';
import { FIELD_LABELS } from './labels';

export interface Conflict {
  id: string;
  kind: 'student' | 'section' | 'attendance' | 'attendance_hifz';
  field: string;
  subject: string;
  reason: string | null;
  local: unknown;
  remote: unknown;
  local_name: string | null;
  remote_name: string | null;
  created_at: string;
}

const GENDER: Record<string, string> = { m: 'ذكر', f: 'أنثى' };
const STATUS: Record<string, string> = { present: 'حاضر', absent: 'غائب' };

function show(c: Conflict, v: unknown, name: string | null): string {
  if (v === null || v === undefined) return '—';
  if (c.field === 'teacher') return name ?? '—';
  if (v === 'deleted') return 'محذوف';
  if (c.field === 'gender' && typeof v === 'string') return GENDER[v] ?? v;
  if (c.field === 'national_id' && typeof v === 'string') return `…${v}`;
  if (c.field === 'attendance' && typeof v === 'object') {
    const a = v as { status?: string; note?: string | null };
    return [STATUS[a.status ?? ''] ?? a.status, a.note].filter(Boolean).join(' · ');
  }
  return String(v);
}

export function RakeezaConflicts({ items }: { items: Conflict[] }) {
  const one = useAction();
  const all = useAction();
  if (!items.length) return <Empty>لا تعارضات: كل ما عُدِّل في سفراء لم يتغيّر في الركيزة.</Empty>;
  return (
    <div className="space-y-3">
      <div className="flex flex-wrap items-center gap-3">
        <button
          type="button"
          className={btnPrimary}
          disabled={all.busy || !all.ready}
          onClick={() => {
            if (!window.confirm(`اعتماد قيمة الركيزة في ${items.length} تعارض؟ تُكتب فوق قيم سفراء (عدا الهوية المكررة).`)) return;
            void all.run(() => rpc('rakeeza_conflicts_resolve_all', { p_choice: 'remote' }), { success: 'اعتُمدت قيم الركيزة' });
          }}
        >
          اعتمد الركيزة للكل
        </button>
        <button
          type="button"
          className={btnGhost}
          disabled={all.busy || !all.ready}
          onClick={() => {
            if (!window.confirm(`الاحتفاظ بقيم سفراء في ${items.length} تعارض؟`)) return;
            void all.run(() => rpc('rakeeza_conflicts_resolve_all', { p_choice: 'local' }), { success: 'بقيت قيم سفراء' });
          }}
        >
          احتفظ بسفراء للكل
        </button>
        {all.error ? <span role="alert" className="text-sm font-bold text-bad-fg">{all.error}</span> : null}
        {one.error ? <span role="alert" className="text-sm font-bold text-bad-fg">{one.error}</span> : null}
      </div>
      <div className="overflow-x-auto rounded-xl border border-line bg-white">
        <table className="w-full text-sm">
          <thead className="bg-gold text-navy">
            <tr>
              <th className="p-2 text-start">السجل</th>
              <th className="p-2 text-start">الحقل</th>
              <th className="p-2 text-start">في سفراء</th>
              <th className="p-2 text-start">في الركيزة</th>
              <th className="p-2" />
            </tr>
          </thead>
          <tbody>
            {items.map((c, i) => (
              <tr key={c.id} className={i % 2 ? 'bg-navy-50' : ''}>
                <td className="p-2 font-bold text-navy">
                  {c.subject}
                  {c.reason ? (
                    <span className="ms-2">
                      <Badge tone="red">{c.reason}</Badge>
                    </span>
                  ) : null}
                </td>
                <td className="p-2 text-gold-700">{FIELD_LABELS[c.field] ?? c.field}</td>
                <td className="p-2">{show(c, c.local, c.local_name)}</td>
                <td className="p-2">{show(c, c.remote, c.remote_name)}</td>
                <td className="whitespace-nowrap p-2">
                  <div className="flex gap-2">
                    <button
                      type="button"
                      className={btnGhost}
                      disabled={one.busy || !one.ready}
                      onClick={() => void one.run(() => rpc('rakeeza_conflict_resolve', { p_id: c.id, p_choice: 'local' }), { success: 'بقيت قيمة سفراء' })}
                    >
                      احتفظ بسفراء
                    </button>
                    <button
                      type="button"
                      className={btnPrimary}
                      disabled={one.busy || !one.ready}
                      onClick={() => void one.run(() => rpc('rakeeza_conflict_resolve', { p_id: c.id, p_choice: 'remote' }), { success: 'اعتُمدت قيمة الركيزة' })}
                    >
                      اعتمد الركيزة
                    </button>
                  </div>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </div>
  );
}
