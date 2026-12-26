import { notFound } from 'next/navigation';
import { EntityHero } from '@/components/PageKit';
import { Badge } from '@/components/ui';
import { cairoDay, longDay, periodLabel, reportTitle, statusLabel, type WeeklyReport } from '@/lib/reports/weekly-admin';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';
import { WeeklyEditor } from './WeeklyEditor';

/** صفحة التقرير الإداري (spec/127، spec/128): النص، ثم أرقام الموقع القابلة للتعديل، ثم المتابعة والاعتماد وPDF. */
export default async function WeeklyReportPage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  if (!UUID_RE.test(id)) notFound();
  const { supabase } = await requireSession();
  const { data, error } = await supabase.rpc('get_weekly_admin_report', { p_report: id });
  if (error) {
    if (error.message === 'forbidden' || error.message === 'not_found') notFound();
    throw new Error(error.message);
  }
  const r = data as WeeklyReport;
  return (
    <div className="space-y-6">
      <EntityHero
        back={{ href: '/reports/weekly', label: 'التقارير الإدارية' }}
        title={reportTitle(r)}
        meta={
          <>
            <span>{periodLabel(r.period_type, r.week_start, r.week_end)}</span>
            {r.printed_at ? <span>طبعه {r.printed_by ?? '—'} في {longDay(cairoDay(r.printed_at))}{r.printed_stale ? '، وعُدّل بعد الطباعة' : ''}</span> : null}
            {r.approved_at ? <span>اعتمده {r.approved_by ?? '—'} في {longDay(r.approved_at.slice(0, 10))}</span> : null}
          </>
        }
        badges={<Badge tone={r.status === 'approved' ? 'green' : 'gold'}>{statusLabel(r)}</Badge>}
      />
      <WeeklyEditor key={r.status} report={r} />
    </div>
  );
}
