import Link from 'next/link';
import { notFound } from 'next/navigation';
import { Notice } from '@/components/ui';
import { ListHeader } from '@/components/ListKit';
import { Section, TabBar } from '@/components/PageKit';
import { centersWith } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { ImportClient } from './ImportClient';
import { StudentsFormImport, type Batch } from './StudentsFormImport';
import { WorkImportClient, type ImportJob } from './WorkImportClient';
import { TeacherSheetsBulk } from './TeacherSheetsBulk';
import type { SheetCircle } from '@/lib/import/teacher-month-sheet';

/**
 * الاستيراد من Excel (إعادة هيكلة بطلب المالك، spec/32): دليل الترتيب الصحيح لمركز جديد،
 * ثم تبويبان: الحسابات (المعلمون والطلاب مع حلقاتهم) والسجلات السابقة.
 */
export default async function ImportPage({ searchParams }: { searchParams: Promise<{ tab?: string }> }) {
  const { tab: tabParam } = await searchParams;
  const { supabase, me } = await requireSession();
  const students = centersWith(me, 'users.create_student');
  const staff = centersWith(me, 'users.create_staff');
  const work = centersWith(me, 'work.record_past_day');
  const attendance = centersWith(me, 'teacher_attendance.correct');
  const summary = centersWith(me, 'circles.manage');
  // D225 م-4: تقارير المعلمين الشهرية كما هي (المعلم يرفع من صفحة حلقته، والتبويب للرفع الجماعي)
  const sheets = centersWith(me, 'reports.import_teacher_sheet');
  const any = [students, staff, work, attendance, summary, sheets].some((s) => s === 'all' || s.length > 0);
  if (!any) notFound();

  const { data: centers, error } = await supabase.from('centers').select('id, name').order('name');
  if (error) throw new Error(error.message);
  const pick = (scope: 'all' | string[]) => (centers ?? []).filter((c) => scope === 'all' || scope.includes(c.id));
  const canAccounts = pick(students).length > 0 || pick(staff).length > 0;
  const canWorkImport = [work, attendance, summary].some((s) => s === 'all' || s.length > 0);

  let jobs: ImportJob[] = [];
  if (canWorkImport) {
    const { data, error: jobsError } = await supabase
      .from('import_jobs')
      .select('id, kind, center_id, row_count, status, created_at')
      .neq('kind', 'teacher_sheet')
      .order('created_at', { ascending: false })
      .limit(20);
    if (jobsError) throw new Error(jobsError.message);
    const names = new Map((centers ?? []).map((c) => [c.id, c.name]));
    jobs = (data ?? []).map((j) => ({ ...j, center_name: names.get(j.center_id) ?? '—' })) as ImportJob[];
  }

  // D182: استيراد بيانات الطلاب من ملف النموذج، وسجل دفعاته
  const canForm = pick(students).length > 0;
  let batches: Batch[] = [];
  let openReview = 0;
  if (canForm) {
    const { count } = await supabase.from('student_import_review').select('id', { count: 'exact', head: true }).eq('status', 'open');
    openReview = count ?? 0;
    const { data } = await supabase.from('student_import_batches').select('id, file_name, total_rows, summary, created_at, created_by').order('created_at', { ascending: false }).limit(20);
    const ids = [...new Set((data ?? []).map((b) => b.created_by).filter((x): x is string => !!x))];
    const { data: who } = ids.length ? await supabase.from('profiles').select('id, full_name').in('id', ids) : { data: [] };
    const nm = new Map((who ?? []).map((w) => [w.id, w.full_name]));
    batches = (data ?? []).map((b) => ({ ...b, by: nm.get(b.created_by ?? '') ?? '—' })) as Batch[];
  }

  const TABS = [...(canAccounts ? [['accounts', 'المعلمون والطلاب']] : []), ...(canForm ? [['form', 'بيانات الطلاب (نموذج)']] : []), ...(canWorkImport ? [['records', 'السجلات السابقة']] : []), ...(sheets === 'all' || sheets.length ? [['sheets', 'تقارير المعلمين الشهرية']] : [])] as [string, string][];
  const tab = TABS.some(([k]) => k === tabParam) ? (tabParam as string) : TABS[0]![0];

  const steps: [string, string, string | null][] = [
    ['أنشئ المركز', 'باسمه وبلده وعملته', '/centers'],
    ['أنشئ الحلقات', 'من برامج الأكاديمية، واسمح للمركز بها', '/programs'],
    ['استورد المعلمين', 'مع عمود «الحلقة» ليُعيَّن كل معلم لحلقته', null],
    ['استورد الطلاب', 'مع عمود «الحلقة» ليُسجَّل كل طالب في حلقته', null],
    ['السجلات السابقة', 'أعمال الطلاب وحضور المعلمين لأيام مضت (اختياري)', null],
  ];

  return (
    <div className="space-y-6">
      <ListHeader title="الاستيراد من Excel" subtitle="أضف المعلمين والطلاب وسجلاتهم دفعة واحدة؛ يُتحقق من الملف كاملاً قبل أي إنشاء" />

      {/* الترتيب الصحيح لمركز جديد: ما احتاج سكربتاً يدوياً في مركز العاشر من رمضان */}
      <Section title="لمركز جديد: الترتيب الصحيح" subtitle="الحلقات قبل الاستيراد، حتى يُسجَّل كل شخص في حلقته تلقائياً">
        <ol className="grid gap-3 sm:grid-cols-2 xl:grid-cols-5">
          {steps.map(([title, text, href], i) => {
            const body = (
              <>
                <span className="flex h-8 w-8 items-center justify-center rounded-full bg-gold-gradient text-sm font-extrabold text-navy-900">{i + 1}</span>
                <span className="mt-2 block font-extrabold text-navy">{title}</span>
                <span className="mt-1 block text-xs leading-5 text-ink-muted">{text}</span>
              </>
            );
            return (
              <li key={title}>
                {href ? (
                  <Link href={href} className="block h-full rounded-2xl border border-line bg-white p-4 shadow-card transition hover:border-gold">{body}</Link>
                ) : (
                  <div className="h-full rounded-2xl border border-line bg-white p-4 shadow-card">{body}</div>
                )}
              </li>
            );
          })}
        </ol>
      </Section>

      {TABS.length > 1 ? <TabBar base="/import" tabs={TABS} current={tab} label="نوع الاستيراد" /> : null}

      {tab === 'accounts' ? (
        <Section title="المعلمون والطلاب" subtitle="نزّل القالب، واملأه، وارفعه؛ ثم راجع الأخطاء قبل الإنشاء">
          <Notice>كلمات المرور المؤقتة تُولَّد لكل حساب وتظهر مرة واحدة في نهاية الاستيراد، ولا تُرسل بأي وسيلة. نزّل ملف النتائج واحفظه، وسلّم كل كلمة لصاحبها مباشرة.</Notice>
          <ImportClient studentCenters={pick(students)} teacherCenters={pick(staff)} />
        </Section>
      ) : null}

      {tab === 'form' ? (
        <Section title="بيانات الطلاب من ملف النموذج" subtitle="إضافة الجديد وتحديث المتغيّر وترك غير المتغيّر، بمعاينة قبل التأكيد وسجل لكل استيراد">
          {openReview > 0 ? (
            <Notice kind="error">
              <Link href="/import/review" className="font-extrabold underline">
                {openReview} صفاً محجوزاً ينتظر المراجعة ←
              </Link>{' '}
              لكل صف اقتراح حل وصندوق للتصحيح.
            </Notice>
          ) : null}
          <StudentsFormImport centers={pick(students)} history={batches} />
        </Section>
      ) : null}

      {tab === 'sheets' ? (
        <Section title="تقارير المعلمين الشهرية" subtitle="ملفات Excel كما عبّأها المعلمون بنموذج الأكاديمية: تُقرأ وتُعاين ثم تُحفظ في سجلات طلاب الشهر">
          <TeacherSheetsBulk circles={(((await supabase.rpc('teacher_sheet_circles')).data as SheetCircle[] | null) ?? [])} defaultMonth={new Date().toISOString().slice(0, 7)} />
        </Section>
      ) : null}

      {tab === 'records' ? (
        <Section title="السجلات السابقة" subtitle="أعمال الطلاب وحضور المعلمين لأيام مضت؛ ويمكن إلغاء أي استيراد كاملاً">
          <WorkImportClient workCenters={pick(work)} attendanceCenters={pick(attendance)} summaryCenters={pick(summary)} jobs={jobs} />
        </Section>
      ) : null}
    </div>
  );
}
