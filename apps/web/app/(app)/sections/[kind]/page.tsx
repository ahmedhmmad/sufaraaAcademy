import { PdfDownload } from '@/components/PdfDownload';
import Link from 'next/link';
import { circleHref } from '@/lib/circle-href';
import { notFound } from 'next/navigation';
import { CollapsibleList } from '@/components/CollapsibleList';
import { Badge, Card, Empty, PageHeader } from '@/components/ui';
import { getRoleTitles } from '@/lib/server/role-titles';
import { requireSession } from '@/lib/server/session';
import { checkedAll } from '@/lib/server/query';
import { getTemplate } from '@/lib/server/template';
import { lacksTeacher } from '@/lib/vacant-circle';
import { FigmaSection } from './FigmaSection';
import { CoursesView } from '@/components/CoursesView';
import { courseView } from '@/lib/course-states';
import { loadCourseRows } from '@/lib/server/course-states';

const KINDS = {
  hifz: { type: 'hifz', title: 'قسم التحفيظ', sub: 'يشرف على مراكز التحفيظ وحلقاتها', role: 'hifz_supervisor', circleWord: 'حلقة تحفيظ' },
  courses: { type: 'course', title: 'قسم الدورات', sub: 'يشرف على الدورات في المراكز', role: 'courses_supervisor', circleWord: 'دورة' },
} as const;

const heroAction = 'inline-flex h-11 items-center rounded-lg border border-white/30 px-3.5 text-sm font-bold text-white transition hover:bg-white/10 disabled:opacity-60';

export default async function SectionPage({ params, searchParams }: { params: Promise<{ kind: string }>; searchParams: Promise<{ state?: string }> }) {
  const [{ kind }, { state }] = await Promise.all([params, searchParams]);
  const k = KINDS[kind as keyof typeof KINDS];
  if (!k) notFound();
  const { supabase, me } = await requireSession();
  const isCourses = kind === 'courses';
  const [RT, template, { data: sup }, [{ data: centers }, { data: circles }, { data: teachers }], courseRows] = await Promise.all([
    getRoleTitles(supabase),
    getTemplate(),
    supabase.from('user_global_roles').select('user_id, role, profiles(full_name)').eq('role', k.role),
    checkedAll([
      supabase.from('centers').select('id, name').order('name'),
      isCourses ? { data: [] } : supabase.from('circles').select('id, name, capacity, active, center_id, sub_code, group_note, enrollments(count)').eq('enrollments.status', 'active').eq('type', k.type).is('archived_at', null).order('name'),
      supabase.from('circle_teachers').select('circle_id, profiles(full_name)').is('valid_to', null).eq('kind', 'main'),
    ]),
    isCourses ? loadCourseRows(supabase, me) : [],
  ]);
  const teacherOf = new Map<string, string>();
  for (const t of teachers ?? []) teacherOf.set(t.circle_id, (t.profiles as unknown as { full_name: string } | null)?.full_name ?? '—');
  const count = new Map<string, number>();
  for (const circle of circles ?? []) count.set(circle.id, circle.enrollments[0]?.count ?? 0);

  // كشف الحلقات أو الدورات القائمة (D112): Excel و PDF
  const exportBtn = (
    <div className="flex flex-wrap gap-2">
      <a href={`/circles-list-print?type=hifz&auto=1`} target="_blank" rel="noopener" className="inline-flex h-11 items-center rounded-xl border-[1.5px] border-primary-container bg-white px-4 text-sm font-bold text-primary-container hover:bg-navy-50">
        كشف الحلقات PDF
      </a>
      <PdfDownload path="/circles-list-print?type=hifz" label="تنزيل كشف الحلقات PDF" />
      <a href={`/reports/circles-list/excel?type=hifz`} className="inline-flex h-11 items-center rounded-xl border border-gold/40 bg-gold-gradient px-4 text-sm font-bold text-navy-900">
        كشف الحلقات Excel
      </a>
    </div>
  );
  if (isCourses) {
    // spec/136: تصميم المالك من فيجما، في القالبين
    const supervisors = (sup ?? []).map((s) => (s.profiles as unknown as { full_name: string } | null)?.full_name).filter(Boolean);
    return (
      <>
        <header className="mb-6 flex flex-wrap items-end justify-between gap-4 rounded-2xl bg-navy-900 px-5 py-6 text-white sm:px-8 sm:py-7">
          <div>
            <h1 className="text-3xl font-extrabold leading-tight sm:text-[2.5rem]">{k.title}</h1>
            <p className="mt-2 flex items-center gap-2 text-sm font-bold text-gold-soft">
              <span className="h-px w-5 shrink-0 bg-gold" aria-hidden="true" />
              {supervisors.length ? `المشرف على القسم: ${supervisors.join('، ')}` : k.sub}
            </p>
          </div>
          <div className="flex flex-wrap items-start gap-2">
            <PdfDownload path="/circles-list-print?type=course" label="كشف الدورات PDF" className={heroAction} />
            <a href="/reports/circles-list/excel?type=course" className={heroAction}>كشف الدورات Excel</a>
            <a href="/circles-list-print?type=course&auto=1" target="_blank" rel="noopener" className={heroAction}>طباعة الكشف</a>
          </div>
        </header>
        <CoursesView
          courses={courseRows}
          view={courseView(state)}
          hrefs={{ running: '/sections/courses?state=running', finished: '/sections/courses?state=finished', stopped: '/sections/courses?state=stopped' }}
          centers={(centers ?? []) as { id: string; name: string }[]}
        />
      </>
    );
  }

  const emptyText = 'لا حلقات تحفيظ بعد.';
  const byCenter = (centers ?? []).map((c) => ({ ...c, circles: (circles ?? []).filter((x) => x.center_id === c.id) })).filter((c) => c.circles.length);
  const students = (circles ?? []).reduce((n, c) => n + (count.get(c.id) ?? 0), 0);

  // قالب Figma: نفس البيانات بشكل آخر (D60)
  if (template === 'figma') {
    // مشرف المركز وأمير المراكز كلٌّ باسمه ولقبه: عضوية الأمير معلَّمة بـamir_group_id (D120) ولا تحل محل المشرف
    const [{ data: cs }, { data: groups }] = await checkedAll([
      supabase.from('center_memberships').select('center_id, amir_group_id, profiles(full_name)').eq('role', 'center_supervisor').eq('active', true),
      supabase.from('center_groups').select('id, name'),
    ]);
    const groupName = new Map((groups ?? []).map((g) => [g.id as string, g.name as string]));
    const supOf = new Map<string, string>();
    const amirOf = new Map<string, { name: string; title: string }>();
    for (const m of cs ?? []) {
      const name = (m.profiles as unknown as { full_name: string } | null)?.full_name ?? '';
      if (!name) continue;
      if (m.amir_group_id) {
        const g = groupName.get(m.amir_group_id as string);
        if (!amirOf.has(m.center_id)) amirOf.set(m.center_id, { name, title: `${RT.centers_amir ?? 'أمير مراكز'}${g ? ` ${g}` : ''}` });
      } else if (!supOf.has(m.center_id)) supOf.set(m.center_id, name);
    }
    const list = circles ?? [];
    const capacity = list.reduce((n, c) => n + (c.capacity ?? 0), 0);
    return (
      <>
        <PageHeader title={k.title} subtitle={k.sub} actions={exportBtn} />
        <FigmaSection
          supervisorTitle={RT.center_supervisor ?? 'مشرف المركز'}
          stats={[
            ['المراكز', byCenter.length, 'structure', 'تضم حلقات تحفيظ', 'navy'],
            ['حلقات التحفيظ', list.length, 'book', `${list.filter((c) => c.active).length} نشطة`, 'gold'],
            ['الطلاب المسجَّلون', students, 'students', capacity ? `من سعة ${capacity} طالباً` : 'سعة مفتوحة', 'green'],
            ['معلمو التحفيظ', new Set(list.map((c) => teacherOf.get(c.id)).filter(Boolean)).size, 'staff', `${sup?.length ?? 0} مشرف على القسم`, 'amber'],
          ]}
          centers={byCenter.map((c) => ({
            id: c.id,
            name: c.name,
            supervisor: supOf.get(c.id) || null,
            amir: amirOf.get(c.id) ?? null,
            enrolled: c.circles.reduce((n, x) => n + (count.get(x.id) ?? 0), 0),
            capacity: c.circles.reduce((n, x) => n + (x.capacity ?? 0), 0),
            circles: c.circles.map((x) => ({ id: x.id, name: x.name, sub_code: x.sub_code, group_note: x.group_note, teacher: teacherOf.get(x.id) ?? null, enrolled: count.get(x.id) ?? 0, capacity: x.capacity, active: x.active })),
          }))}
          emptyText={emptyText}
        />
      </>
    );
  }

  return (
    <>
      <PageHeader title={k.title} subtitle={k.sub} actions={exportBtn} />
      <div className="mb-5 grid grid-cols-2 gap-4 lg:grid-cols-4">
        {[
          ['المراكز', byCenter.length],
          ['حلقات التحفيظ', circles?.length ?? 0],
          ['الطلاب المسجَّلون', students],
          ['المشرفون', sup?.length ?? 0],
        ].map(([label, v]) => (
          <div key={label as string} className="rounded-2xl border border-line bg-white p-5 shadow-card">
            <div className="text-sm font-bold text-ink-muted">{label}</div>
            <div className="mt-1 text-3xl font-extrabold tabular-nums text-primary-container">{v}</div>
          </div>
        ))}
      </div>

      <div className="grid gap-5 xl:grid-cols-[1fr_20rem]">
        <div className="space-y-5">
          {byCenter.length ? (
            byCenter.map((c) => (
              <Card key={c.id} title={c.name} action={<Link href={`/centers/${c.id}`} className="text-sm font-bold text-primary-container hover:underline">صفحة المركز</Link>}>
                <CollapsibleList
                  limit={5}
                  noun="حلقة"
                  items={c.circles.map((x) => ({
                    key: x.id,
                    text: `${x.name} ${x.sub_code ?? ''} ${x.group_note ?? ''} ${teacherOf.get(x.id) ?? ''}`,
                    node: (
                      <li className="flex flex-wrap items-center justify-between gap-3 py-3">
                        <div className="min-w-0">
                          <Link href={circleHref({ id: x.id, type: k.type })} className="font-bold text-primary-container hover:underline">
                            {x.name}
                            {x.sub_code ? <span className="ms-1.5 rounded bg-gold-soft px-1.5 text-[11px] font-bold text-gold-700">{x.sub_code}</span> : null}{x.group_note ? <span className="ms-1.5 text-[11px] font-normal text-ink-muted">- {x.group_note}</span> : null}
                          </Link>
                          <div className="text-xs text-ink-muted">{teacherOf.get(x.id) ?? 'لم يُعيَّن معلم'}</div>
                        </div>
                        <div className="flex items-center gap-2">
                          <Badge tone="gray">
                            {count.get(x.id) ?? 0}
                            {x.capacity ? ` / ${x.capacity}` : ''} طالباً
                          </Badge>
                          {lacksTeacher({ active: x.active, students: count.get(x.id) ?? 0, teacher: teacherOf.get(x.id) }) ? <Badge tone="gold">بلا معلم</Badge> : null}
                          {x.active ? null : <Badge>موقوفة</Badge>}
                          <Link href={circleHref({ id: x.id, type: k.type }, '/day')} className="inline-flex h-9 items-center rounded-xl bg-gold-gradient px-3 text-xs font-bold text-navy-900">
                            شاشة الحلقة
                          </Link>
                        </div>
                      </li>
                    ),
                  }))}
                />
              </Card>
            ))
          ) : (
            <Card>
              <Empty>{emptyText}</Empty>
            </Card>
          )}
        </div>
        <aside>
          <Card title={`المشرفون على ${k.title}`}>
            {sup?.length ? (
              <ul className="space-y-2 text-sm">
                {sup.map((s) => (
                  <li key={s.user_id} className="flex items-center justify-between">
                    <span className="font-bold text-primary-container">{(s.profiles as unknown as { full_name: string } | null)?.full_name ?? '—'}</span>
                    <Badge tone="gold">{RT[s.role] ?? s.role}</Badge>
                  </li>
                ))}
              </ul>
            ) : (
              <p className="text-sm text-ink-muted">لا مشرف معيَّن للقسم بعد، أو لا تملك صلاحية عرضه.</p>
            )}
          </Card>
        </aside>
      </div>
    </>
  );
}
