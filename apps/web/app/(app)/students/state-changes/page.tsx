// «تغيّرات حالة التسجيل» (D243، spec/100): للاطلاع فقط — كل تغيير (يدوي، أو تلقائي، أو بالحضور، أو إنهاء شهري)
// في نطاق من يقرأ الطلاب (RLS على enrollment_state_log بـ students.read). لا يُطلب من المشرف إجراء.
import Link from 'next/link';
import { Badge, Empty, PageHeader, Table, td } from '@/components/ui';
import { requireSession } from '@/lib/server/session';

const SOURCE: Record<string, string> = { manual: 'يدوي', auto: 'تلقائي', attendance: 'بالحضور', monthly_end: 'إنهاء شهري' };
const DAYS = [7, 30, 90] as const;

export default async function EnrollmentStateChangesPage({ searchParams }: { searchParams: Promise<{ days?: string; source?: string }> }) {
  const { days: daysParam, source } = await searchParams;
  const days = DAYS.find((d) => String(d) === daysParam) ?? 30;
  const since = new Date(Date.now() - days * 86400000).toISOString();
  const { supabase } = await requireSession();
  let q = supabase
    .from('enrollment_state_log')
    .select('id, student_id, from_state, to_state, source, reason, changed_at, circles(name, group_note), students(profiles!students_profile_id_fkey(full_name))')
    .gte('changed_at', since)
    .order('changed_at', { ascending: false })
    .limit(1000);
  if (source && SOURCE[source]) q = q.eq('source', source);
  const { data: rows } = await q;

  const href = (extra: Record<string, string>) =>
    `/students/state-changes?${new URLSearchParams({ days: String(days), ...(source ? { source } : {}), ...extra }).toString()}`;

  return (
    <div className="space-y-6">
      <PageHeader title="تغيّرات حالة التسجيل" subtitle="مسجّل، ومتوقف (إجازة أو متقطّع)، ومنقطع: ما تغيّر وسببه، للاطلاع" />
      <div className="flex flex-wrap gap-2 text-sm font-bold">
        {DAYS.map((d) => (
          <Link key={d} href={href({ days: String(d) })} aria-pressed={d === days}
            className={`rounded-xl border px-3 py-1.5 ${d === days ? 'border-gold bg-gold-soft text-gold-700' : 'border-line bg-white text-navy'}`}>
            آخر {d} يوماً
          </Link>
        ))}
        <span className="mx-2 border-s border-line" />
        <Link href={`/students/state-changes?days=${days}`} aria-pressed={!source}
          className={`rounded-xl border px-3 py-1.5 ${!source ? 'border-gold bg-gold-soft text-gold-700' : 'border-line bg-white text-navy'}`}>الكل</Link>
        {Object.entries(SOURCE).map(([k, v]) => (
          <Link key={k} href={href({ source: k })} aria-pressed={source === k}
            className={`rounded-xl border px-3 py-1.5 ${source === k ? 'border-gold bg-gold-soft text-gold-700' : 'border-line bg-white text-navy'}`}>{v}</Link>
        ))}
      </div>
      {rows?.length ? (
        <Table head={['التاريخ', 'الطالب', 'الحلقة', 'من', 'إلى', 'المصدر', 'السبب']}>
          {rows.map((r) => {
            const c = r.circles as unknown as { name: string; group_note: string | null } | null;
            const name = (r.students as unknown as { profiles: { full_name: string } | null } | null)?.profiles?.full_name ?? '—';
            return (
              <tr key={r.id}>
                <td className={`${td} tabular-nums text-ink-muted`}>{String(r.changed_at).slice(0, 10)}</td>
                <td className={td}><Link href={`/students/${r.student_id}`} className="font-bold text-navy hover:underline">{name}</Link></td>
                <td className={td}>{c ? `${c.name}${c.group_note ? ` - ${c.group_note}` : ''}` : '—'}</td>
                <td className={td}>{r.from_state}</td>
                <td className={td}><Badge tone={r.to_state === 'مسجّل' ? 'green' : r.to_state.startsWith('متوقف') ? 'amber' : 'gray'}>{r.to_state}</Badge></td>
                <td className={td}>{SOURCE[r.source as string] ?? r.source}</td>
                <td className={`${td} text-ink-muted`}>{r.reason ?? '—'}</td>
              </tr>
            );
          })}
        </Table>
      ) : (
        <Empty>لا تغيّرات في هذه الفترة.</Empty>
      )}
    </div>
  );
}
