import Link from 'next/link';
import { Card } from '@/components/ui';
import { formatQuarters } from '@/lib/quarters';
import type { requireSession } from '@/lib/server/session';

type Supabase = Awaited<ReturnType<typeof requireSession>>['supabase'];

interface Row {
  id: string;
  name: string;
  students: number;
  att_total: number;
  att_present: number;
  new_quarters: number;
  review_quarters: number;
  exams: number;
  results: number;
  passed: number;
}

const pct = (a: number, b: number) => (b > 0 ? `${Math.round((a / b) * 100)}%` : '—');

/** 10-1 (D97): لوحة الإدارة ومشرف المركز: سطر لكل مركز في نطاق صلاحيته لهذا الشهر */
export async function loadCenterOverview(supabase: Supabase): Promise<Row[]> {
  const { data, error } = await supabase.rpc('center_overview');
  return error ? [] : (data as { centers?: Row[] } | null)?.centers ?? [];
}

export function CenterOverview({ rows }: { rows: Row[] }) {
  if (!rows.length) return null;
  const sum = (k: keyof Row) => rows.reduce((s, r) => s + (r[k] as number), 0);
  return (
    <Card title="ملخص المراكز هذا الشهر" action={<Link href="/reports/metrics" className="text-sm font-bold text-gold-700 hover:underline">المقاييس والمقارنة</Link>}>
      <div className="overflow-x-auto">
        <table className="w-full min-w-[40rem] text-sm">
          <thead>
            <tr className="bg-gold text-start text-navy">
              {['المركز', 'الطلاب النشطون', 'الحضور', 'الحفظ', 'المراجعة', 'اختبارات معتمدة', 'النجاح'].map((h) => (
                <th key={h} className="px-3 py-2 text-start font-bold">{h}</th>
              ))}
            </tr>
          </thead>
          <tbody>
            {rows.map((r, i) => (
              <tr key={r.id} className={i % 2 ? 'bg-navy-50' : 'bg-white'}>
                <td className="px-3 py-2 font-bold text-navy">
                  <Link href={`/centers/${r.id}`} className="hover:underline">{r.name}</Link>
                </td>
                <td className="px-3 py-2 tabular-nums">{r.students}</td>
                <td className="px-3 py-2 tabular-nums">{pct(r.att_present, r.att_total)}</td>
                <td className="px-3 py-2 tabular-nums">{formatQuarters(r.new_quarters)}</td>
                <td className="px-3 py-2 tabular-nums">{formatQuarters(r.review_quarters)}</td>
                <td className="px-3 py-2 tabular-nums">{r.exams}</td>
                <td className="px-3 py-2 tabular-nums">{pct(r.passed, r.results)}</td>
              </tr>
            ))}
          </tbody>
          {rows.length > 1 ? (
            <tfoot>
              <tr className="border-t-2 border-navy font-bold text-navy">
                <td className="px-3 py-2">المجموع</td>
                <td className="px-3 py-2 tabular-nums">{sum('students')}</td>
                <td className="px-3 py-2 tabular-nums">{pct(sum('att_present'), sum('att_total'))}</td>
                <td className="px-3 py-2 tabular-nums">{formatQuarters(sum('new_quarters'))}</td>
                <td className="px-3 py-2 tabular-nums">{formatQuarters(sum('review_quarters'))}</td>
                <td className="px-3 py-2 tabular-nums">{sum('exams')}</td>
                <td className="px-3 py-2 tabular-nums">{pct(sum('passed'), sum('results'))}</td>
              </tr>
            </tfoot>
          ) : null}
        </table>
      </div>
      <p className="mt-2 text-xs text-ink-muted">الحفظ والمراجعة بالصفحات من المقدار المعتمد؛ والحضور من سجلات حضور الطلاب.</p>
    </Card>
  );
}
