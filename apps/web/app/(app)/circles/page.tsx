import { KindTag, kindStripe } from '@/components/CircleKind';
import { circleHref } from '@/lib/circle-href';
import { checkedAll } from '@/lib/server/query';
import Link from 'next/link';
import { SetUp } from '@/components/UpTarget';
import { Badge, Card, Empty, inputCls, btnGhost, Meter, PageHeader } from '@/components/ui';
import { DELIVERY_MODE } from '@/lib/labels';
import { can, centersWith } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { CircleCreateForm } from './CircleCreateForm';
import { BulkCheck, BulkDeleteBar, BulkSelectProvider } from './BulkCircleSelect';
import { QuickAssign } from './[id]/Members';
import { getTemplate } from '@/lib/server/template';
import { loadCourseStates } from '@/lib/server/course-states';
import { AcademyIcon } from '@/components/AcademyIcon';
import { lacksTeacher } from '@/lib/vacant-circle';

const GENDER_AR: Record<string, string> = { mixed: 'مختلطة', m: 'ذكور', f: 'إناث' };

export default async function CirclesPage({ searchParams }: { searchParams: Promise<{ center?: string; type?: string; state?: string }> }) {
  const { center, type, state } = await searchParams;
  const { supabase, me } = await requireSession();

  let q = supabase.from('circles').select('id, name, type, gender, capacity, active, center_id, delivery_mode, centers(name)').is('archived_at', null).order('name');
  if (center) q = q.eq('center_id', center);
  if (type === 'hifz' || type === 'course') q = q.eq('type', type);

  // حالة الدورات (spec/123): شارة «منتهية» وعدد الخريجين والتصفية بها
  const courseStates = loadCourseStates(supabase, me);
  const [{ data: allCircles }, { data: centers }, { data: teachers }, { data: enrolled }] = await checkedAll([
    q,
    supabase.from('centers').select('id, name').order('name'),
    supabase.from('circle_teachers').select('circle_id, kind, profiles(full_name)').is('valid_to', null).eq('kind', 'main'),
    supabase.from('enrollments').select('circle_id').eq('status', 'active'),
  ]);

  const finishedOf = new Map((await courseStates).filter((c) => c.state === 'finished').map((c) => [c.circle_id, c]));
  const byState = state === 'running' || state === 'finished' ? state : '';
  const circles = byState ? (allCircles ?? []).filter((c) => c.type === 'course' && finishedOf.has(c.id) === (byState === 'finished')) : allCircles;

  const teacherOf = new Map<string, string>();
  for (const t of teachers ?? []) teacherOf.set(t.circle_id, (t.profiles as unknown as { full_name: string } | null)?.full_name ?? '—');
  const enrolledCount = new Map<string, number>();
  for (const e of enrolled ?? []) enrolledCount.set(e.circle_id, (enrolledCount.get(e.circle_id) ?? 0) + 1);

  const manage = centersWith(me, 'circles.manage');
  // كتالوج البرامج والمسموح منها لكل مركز (لنموذج الإنشاء)
  const [{ data: progRows }, { data: allowedRows }] = await checkedAll([
    supabase.from('programs').select('id, name, type').eq('active', true).order('name'),
    supabase.from('center_programs').select('center_id, program_id'),
  ]);
  const programOptions = (progRows ?? []).map((p) => ({ id: p.id as string, name: p.name as string, type: p.type as string, allowedCenters: (allowedRows ?? []).filter((a) => a.program_id === p.id).map((a) => a.center_id as string) }));
  const manageable = (centerId: string) => manage === 'all' || manage.includes(centerId);
  // معلمو كل مركز (لإسناد المعلم من القائمة)
  const teachersByCenter = new Map<string, { id: string; name: string }[]>();
  if (manage === 'all' || manage.length) {
    const { data: tm } = await supabase.from('center_memberships').select('user_id, center_id, profiles(full_name)').eq('role', 'teacher').eq('active', true);
    for (const t of tm ?? []) {
      const list = teachersByCenter.get(t.center_id) ?? [];
      list.push({ id: t.user_id, name: (t.profiles as unknown as { full_name: string } | null)?.full_name ?? '—' });
      teachersByCenter.set(t.center_id, list);
    }
  }
  const creatable = (centers ?? []).filter((c) => manage === 'all' || manage.includes(c.id));

  const figma = (await getTemplate()) === 'figma';
  const stats = [
    { label: 'إجمالي الحلقات', value: circles?.length ?? 0, icon: 'layers' as const },
    { label: 'حلقات التحفيظ', value: (circles ?? []).filter((c) => c.type === 'hifz').length, icon: 'book' as const },
    { label: 'الدورات', value: (circles ?? []).filter((c) => c.type === 'course').length, icon: 'academy' as const },
    { label: 'الطلاب المسجَّلون', value: (circles ?? []).reduce((n, c) => n + (enrolledCount.get(c.id) ?? 0), 0), icon: 'users' as const },
  ];

  // الحذف الجماعي لمدير النظام وحده (spec/95)
  const isAdmin = me.global_roles.includes('admin');
  const bulkItems = isAdmin ? (circles ?? []).map((c) => ({ id: c.id, name: c.name, students: enrolledCount.get(c.id) ?? 0 })) : [];

  const centerName = center ? (centers ?? []).find((c) => c.id === center)?.name : null;
  return (
    <>
      {center && centerName ? <SetUp href={`/centers/${center}?tab=${type === 'course' ? 'courses' : 'hifz'}`} label={centerName} /> : null}
      {figma ? (
        <div className="page-heading">
          <div>
            <h1>الحلقات والدورات</h1>
            <span />
            <p>حلقات التحفيظ والدورات في مراكزك</p>
          </div>
        </div>
      ) : (
        <PageHeader
          title="الحلقات والدورات"
          subtitle="حلقات التحفيظ والدورات في مراكزك"
        />
      )}
      <div className="mb-3 text-start"><Link href="/circles/archive" className="text-sm font-bold text-gold-700 hover:underline">أرشيف الحلقات والدورات</Link></div>
      {can(me, 'circles.manage') && creatable.length ? <div className="mb-5"><CircleCreateForm centers={creatable} defaultCenterId={center} programs={programOptions} isGlobal={manage === 'all'} /></div> : null}
      {figma ? (
        <div className="stat-grid department-stats">
          {stats.map((k) => (
            <article className="stat-card" key={k.label}>
              <span className="stat-icon blue">
                <AcademyIcon name={k.icon} />
              </span>
              <div>
                <p>{k.label}</p>
                <strong>{k.value}</strong>
              </div>
            </article>
          ))}
        </div>
      ) : (
        <div className="mb-5 grid grid-cols-2 gap-4 lg:grid-cols-4">
          {stats.map((k) => (
            <div key={k.label} className="rounded-2xl border border-line bg-white p-5 shadow-card">
              <div className="text-sm font-bold text-ink-muted">{k.label}</div>
              <div className="mt-1 text-3xl font-extrabold tabular-nums text-primary-container">{k.value}</div>
            </div>
          ))}
        </div>
      )}
      <Card>
        <form method="get" className="mb-4 flex flex-wrap items-end gap-2">
          <label className="text-sm">
            <span className="mb-1 block text-ink-muted">المركز</span>
            <select name="center" defaultValue={center ?? ''} className={`${inputCls} min-w-40`}>
              <option value="">كل المراكز</option>
              {centers?.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name}
                </option>
              ))}
            </select>
          </label>
          <label className="text-sm">
            <span className="mb-1 block text-ink-muted">النوع</span>
            <select name="type" defaultValue={type ?? ''} className={`${inputCls} min-w-32`}>
              <option value="">الكل</option>
              <option value="hifz">تحفيظ</option>
              <option value="course">دورات</option>
            </select>
          </label>
          <label className="text-sm">
            <span className="mb-1 block text-ink-muted">حالة الدورة</span>
            <select name="state" defaultValue={byState} className={`${inputCls} min-w-32`}>
              <option value="">الكل</option>
              <option value="running">دورات قائمة</option>
              <option value="finished">دورات منتهية</option>
            </select>
          </label>
          <button type="submit" className={btnGhost}>
            تصفية
          </button>
        </form>
        <BulkSelectProvider items={bulkItems}>
        {circles?.length ? <BulkDeleteBar /> : null}
        {circles?.length ? (
          <div className="grid gap-4 md:grid-cols-2 2xl:grid-cols-3">
            {circles.map((c) => {
              const n = enrolledCount.get(c.id) ?? 0;
              const done = finishedOf.get(c.id);
              return (
                <article key={c.id} className={`flex min-w-0 flex-col rounded-2xl border border-line bg-white p-5 shadow-card transition hover:shadow-hover ${kindStripe(c.type)}`}>
                  <div className="flex items-start justify-between gap-2">
                    <BulkCheck id={c.id} name={c.name} />
                    <div className="min-w-0 flex-1">
                      <Link href={circleHref(c)} className="block truncate text-lg font-extrabold text-primary-container hover:underline">
                        {c.name}
                      </Link>
                      <div className="mt-0.5 text-sm text-ink-muted">{(c.centers as unknown as { name: string } | null)?.name}</div>
                    </div>
                    <div className="flex shrink-0 flex-col items-end gap-1">
                      <KindTag type={c.type} />
                      {c.delivery_mode !== 'in_person' ? <Badge tone={DELIVERY_MODE[c.delivery_mode]?.tone ?? 'gray'}>{DELIVERY_MODE[c.delivery_mode]?.label}</Badge> : null}
                      {done ? <Badge tone="gold">منتهية</Badge> : null}
                      {lacksTeacher({ active: c.active, finished: !!done, students: n, teacher: teacherOf.get(c.id) }) ? <Badge tone="gold">بلا معلم</Badge> : null}
                      {c.active ? null : <Badge>موقوفة</Badge>}
                    </div>
                  </div>
                  <dl className="mt-4 space-y-1.5 text-sm">
                    <div className="flex justify-between">
                      <dt className="text-ink-muted">المعلم الرئيسي</dt>
                      <dd className="font-bold">{teacherOf.get(c.id) ?? <span className="font-normal text-ink-muted">لم يُعيَّن</span>}</dd>
                    </div>
                    <div className="flex justify-between">
                      <dt className="text-ink-muted">الفئة</dt>
                      <dd>{GENDER_AR[c.gender]}</dd>
                    </div>
                    {done ? (
                      <div className="flex justify-between">
                        <dt className="text-ink-muted">الخريجون</dt>
                        <dd className="font-bold tabular-nums">{done.graduates}{done.exam_date ? ` · الاختبار ${done.exam_date}` : ''}</dd>
                      </div>
                    ) : null}
                  </dl>
                  <div className="mt-4">
                    <div className="mb-1.5 flex justify-between text-xs text-ink-muted">
                      <span>{done ? 'ما زال مسجَّلاً' : 'المسجَّلون'}</span>
                      <span className="font-bold tabular-nums text-primary-container">
                        {n}
                        {c.capacity ? ` / ${c.capacity}` : ''}
                      </span>
                    </div>
                    <Meter value={n} max={c.capacity ?? Math.max(n, 1)} label="نسبة الامتلاء" />
                  </div>
                  {manageable(c.center_id) ? (
                    <div className="mt-3">
                      <QuickAssign circleId={c.id} currentName={teacherOf.get(c.id) ?? null} teachers={teachersByCenter.get(c.center_id) ?? []} />
                    </div>
                  ) : null}
                  <div className="mt-4 flex gap-2 pt-1">
                    <Link href={circleHref(c, '/day')} className="inline-flex h-10 flex-1 items-center justify-center rounded-xl bg-gold-gradient text-sm font-bold text-navy-900">
                      شاشة الحلقة
                    </Link>
                    <Link href={circleHref(c)} className="inline-flex h-10 items-center rounded-xl border-[1.5px] border-primary-container px-4 text-sm font-bold text-primary-container hover:bg-navy-50">
                      التفاصيل
                    </Link>
                  </div>
                </article>
              );
            })}
          </div>
        ) : (
          <Empty>لا حلقات مطابقة.</Empty>
        )}
        </BulkSelectProvider>
      </Card>
    </>
  );
}
