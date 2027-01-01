import { can } from '@/lib/me';
import { buildCenterRows, centerFiltersFrom, periodRange, statsMap, type CentersSource } from '@/lib/centers-directory';
import { checkedAll } from '@/lib/server/query';
import { requireSession } from '@/lib/server/session';
import { CentersDirectory } from './CentersDirectory';

/** «المراكز» بتصميم المالك من فيجما (spec/139): جدول يقارن المراكز، والتصفية في المتصفح. */
export default async function CentersPage({ searchParams }: { searchParams: Promise<Record<string, string | string[] | undefined>> }) {
  const sp = await searchParams;
  const { supabase, me } = await requireSession();
  const initial = centerFiltersFrom(sp);
  // تاريخ القاعدة نفسه (current_date بتوقيت UTC)
  const today = new Date().toISOString().slice(0, 10);
  const range = periodRange(initial.period, today);

  const [[{ data: centers }, { data: hifz }, { count: students }, { data: members }, { data: enrollments }, { data: courses }], { data: overview, error: overviewError }] = await Promise.all([
    checkedAll([
      supabase.from('centers').select('id, name, code, country_code, currency, active, is_online').order('name'),
      supabase.from('circles').select('id, center_id').eq('active', true).eq('type', 'hifz'),
      supabase.from('students').select('id', { count: 'exact', head: true }).eq('status', 'active'),
      supabase.from('center_memberships').select('center_id, role, amir_group_id, profiles(full_name)').eq('active', true),
      supabase.from('enrollments').select('circle_id, student_id').eq('status', 'active'),
      supabase.rpc('course_states'),
    ]),
    // تعذّر أرقام الفترة لا يمنع القائمة
    supabase.rpc('center_overview', { p_from: range.from, p_to: range.to }),
  ]);

  const rows = buildCenterRows({
    centers: (centers ?? []) as CentersSource['centers'],
    hifz: (hifz ?? []) as CentersSource['hifz'],
    courses: (courses ?? []) as CentersSource['courses'],
    enrollments: (enrollments ?? []) as CentersSource['enrollments'],
    members: (members ?? []) as CentersSource['members'],
    canAssign: (id) => can(me, 'centers.assign_supervisor', id),
  });

  return <CentersDirectory rows={rows} students={students ?? 0} initial={initial} loaded={{ period: initial.period, stats: statsMap(overview), failed: !!overviewError }} today={today} canCreate={can(me, 'centers.manage')} />;
}
