import { notFound } from 'next/navigation';
import { Notice, PageHeader } from '@/components/ui';
import { centersWith } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { ImportClient } from './ImportClient';
import { WorkImportClient, type ImportJob } from './WorkImportClient';

export default async function ImportPage() {
  const { supabase, me } = await requireSession();
  const students = centersWith(me, 'users.create_student');
  const staff = centersWith(me, 'users.create_staff');
  const work = centersWith(me, 'work.record_past_day');
  const attendance = centersWith(me, 'teacher_attendance.correct');
  const any = [students, staff, work, attendance].some((s) => s === 'all' || s.length > 0);
  if (!any) notFound();

  const { data: centers, error } = await supabase.from('centers').select('id, name').order('name');
  if (error) throw new Error(error.message);
  const pick = (scope: 'all' | string[]) => (centers ?? []).filter((c) => scope === 'all' || scope.includes(c.id));
  const canWorkImport = [work, attendance].some((s) => s === 'all' || s.length > 0);

  let jobs: ImportJob[] = [];
  if (canWorkImport) {
    const { data, error: jobsError } = await supabase
      .from('import_jobs')
      .select('id, kind, center_id, row_count, status, created_at')
      .order('created_at', { ascending: false })
      .limit(20);
    if (jobsError) throw new Error(jobsError.message);
    const names = new Map((centers ?? []).map((c) => [c.id, c.name]));
    jobs = (data ?? []).map((j) => ({ ...j, center_name: names.get(j.center_id) ?? '—' })) as ImportJob[];
  }

  return (
    <>
      <PageHeader title="الاستيراد من Excel" subtitle="أضف طلاباً أو معلمين أو سجلات سابقة دفعة واحدة. يُتحقق من الملف كاملاً قبل أي إنشاء" />
      <div className="space-y-8">
        {pick(students).length || pick(staff).length ? (
          <section aria-labelledby="imp-accounts">
            <h2 id="imp-accounts" className="mb-3 text-lg font-bold text-navy">
              الحسابات: طلاب ومعلمون
            </h2>
            <Notice>كلمات المرور المؤقتة تُولَّد لكل حساب وتظهر مرة واحدة في نهاية الاستيراد، ولا تُرسل بأي وسيلة. سلّمها لأصحابها مباشرة.</Notice>
            <div className="mt-4">
              <ImportClient studentCenters={pick(students)} teacherCenters={pick(staff)} />
            </div>
          </section>
        ) : null}
        {canWorkImport ? (
          <section aria-labelledby="imp-records">
            <h2 id="imp-records" className="mb-3 text-lg font-bold text-navy">
              السجلات السابقة
            </h2>
            <WorkImportClient workCenters={pick(work)} attendanceCenters={pick(attendance)} jobs={jobs} />
          </section>
        ) : null}
      </div>
    </>
  );
}
