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
import { FigmaSection } from './FigmaSection';
import { CourseStateTiles } from '@/components/CourseStateTiles';
import { COURSE_VIEW_TITLE, courseNote, courseView, splitCourses } from '@/lib/course-states';
import { loadCourseStates } from '@/lib/server/course-states';

const KINDS = {
  hifz: { type: 'hifz', title: 'قسم التحفيظ', sub: 'يشرف على مراكز التحفيظ وحلقاتها', role: 'hifz_supervisor', circleWord: 'حلقة تحفيظ' },
  courses: { type: 'course', title: 'قسم الدورات', sub: 'يشرف على الدورات في المراكز', role: 'courses_supervisor', circleWord: 'دورة' },
} as const;

export default async function SectionPage({ params, searchParams }: { params: Promise<{ kind: string }>; searchParams: Promise<{ state?: string }> }) {
  const [{ kind }, { state }] = await Promise.all([params, searchParams]);
  const k = KINDS[kind as keyof typeof KINDS];
  if (!k) notFound();
  const { supabase, me } = await requireSession();
  const isCourses = kind === 'courses';
  const view = courseView(state);
  const [RT, template, { data: sup }, [{ data: centers }, { data: hifzCircles }, { data: teachers }], courseRows] = await Promise.all([
    getRoleTitles(supabase),
    getTemplate(),
    supabase.from('user_global_roles').select('user_id, role, profiles(full_name)').eq('role', k.role),
    checkedAll([
      supabase.from('centers').select('id, name').order('name'),
      isCourses ? { data: [] } : supabase.from('circles').select('id, name, capacity, active, center_id, sub_code, group_note, enrollments(count)').eq('enrollments.status', 'active').eq('type', k.type).is('archived_at', null).order('name'),
      supabase.from('circle_teachers').select('circle_id, profiles(full_name)').is('valid_to', null).eq('kind', 'main'),
    ]),
    isCourses ? loadCourseStates(supabase, me) : [],
  ]);
  // الدورات (spec/116): القائمة أو المنتهية بحسب العرض المختار، من تعريف القاعدة الواحد
  const byState = splitCourses(courseRows);
  const courseOf = new Map(courseRows.map((c) => [c.circle_id, c]));
  const noteOf = (id: string) => { const c = courseOf.get(id); return c ? courseNote(c) : null; };
  const circles = isCourses
    ? byState[view].map((c) => ({ id: c.circle_id, name: c.name, capacity: c.capacity, active: c.active, center_id: c.center_id, sub_code: c.sub_code, group_note: c.group_note, enrollments: [{ count: c.enrolled }] }))
    : hifzCircles;
  const tiles = isCourses ? (
    <div className="mb-5">
      <CourseStateTiles counts={{ running: byState.running.length, finished: byState.finished.length, stopped: byState.stopped.length }} hrefOf={(v) => `/sections/courses?state=${v}`} current={view} />
      <h2 className="mt-5 text-lg font-extrabold text-navy">{COURSE_VIEW_TITLE[view]} ({byState[view].length})</h2>
    </div>
  ) : null;
  const emptyText = isCourses ? (view === 'finished' ? 'لا دورات منتهية بعد.' : view === 'stopped' ? 'لا دورات موقوفة.' : 'لا دورات قائمة.') : 'لا حلقات تحفيظ بعد.';

  const teacherOf = new Map<string, string>();
  for (const t of teachers ?? []) teacherOf.set(t.circle_id, (t.profiles as unknown as { full_name: string } | null)?.full_name ?? '—');
  const count = new Map<string, number>();
  for (const c of courseRows) if (c.teacher) teacherOf.set(c.circle_id, c.teacher);
  for (const circle of circles ?? []) count.set(circle.id, circle.enrollments[0]?.count ?? 0);

  // كشف الحلقات أو الدورات القائمة (D112): Excel و PDF
  const listType = kind === 'hifz' ? 'hifz' : 'course';
  const exportBtn = (
    <div className="flex flex-wrap gap-2">
      <a href={`/circles-list-print?type=${listType}&auto=1`} target="_blank" rel="noopener" className="inline-flex h-11 items-center rounded-xl border-[1.5px] border-primary-container bg-white px-4 text-sm font-bold text-primary-container hover:bg-navy-50">
        {kind === 'hifz' ? 'كشف الحلقات PDF' : 'كشف الدورات PDF'}
      </a>
      <PdfDownload path={`/circles-list-print?type=${listType}`} label={kind === 'hifz' ? 'تنزيل كشف الحلقات PDF' : 'تنزيل كشف الدورات PDF'} />
      <a href={`/reports/circles-list/excel?type=${listType}`} className="inline-flex h-11 items-center rounded-xl border border-gold/40 bg-gold-gradient px-4 text-sm font-bold text-navy-900">
        {kind === 'hifz' ? 'كشف الحلقات Excel' : 'كشف الدورات Excel'}
      </a>
    </div>
  );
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
    const isHifz = kind === 'hifz';
    return (
      <>
        <PageHeader title={k.title} subtitle={k.sub} actions={exportBtn} />
        {tiles}
        <FigmaSection
          isHifz={isHifz}
          supervisorTitle={RT.center_supervisor ?? 'مشرف المركز'}
          stats={[
            ['المراكز', byCenter.length, 'structure', isHifz ? 'تضم حلقات تحفيظ' : 'تستضيف دورات', 'navy'],
            [isHifz ? 'حلقات التحفيظ' : COURSE_VIEW_TITLE[view], list.length, 'book', `${list.filter((c) => c.active).length} نشطة`, 'gold'],
            ['الطلاب المسجَّلون', students, 'students', capacity ? `من سعة ${capacity} طالباً` : 'سعة مفتوحة', 'green'],
            [isHifz ? 'معلمو التحفيظ' : 'المدربون', new Set(list.map((c) => teacherOf.get(c.id)).filter(Boolean)).size, 'staff', `${sup?.length ?? 0} مشرف على القسم`, 'amber'],
          ]}
          centers={byCenter.map((c) => ({
            id: c.id,
            name: c.name,
            supervisor: supOf.get(c.id) || null,
            amir: amirOf.get(c.id) ?? null,
            enrolled: c.circles.reduce((n, x) => n + (count.get(x.id) ?? 0), 0),
            capacity: c.circles.reduce((n, x) => n + (x.capacity ?? 0), 0),
            circles: c.circles.map((x) => ({ id: x.id, name: x.name, sub_code: x.sub_code, group_note: x.group_note, teacher: teacherOf.get(x.id) ?? null, enrolled: count.get(x.id) ?? 0, capacity: x.capacity, active: x.active || view === 'finished', note: noteOf(x.id) })),
          }))}
          emptyText={emptyText}
        />
      </>
    );
  }

  return (
    <>
      <PageHeader title={k.title} subtitle={k.sub} actions={exportBtn} />
      {tiles}
      <div className="mb-5 grid grid-cols-2 gap-4 lg:grid-cols-4">
        {[
          ['المراكز', byCenter.length],
          [kind === 'hifz' ? 'حلقات التحفيظ' : COURSE_VIEW_TITLE[view], circles?.length ?? 0],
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
                  noun={kind === 'hifz' ? 'حلقة' : 'دورة'}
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
                          {noteOf(x.id) ? <div className="text-xs font-bold text-gold-700">{noteOf(x.id)}</div> : null}
                        </div>
                        <div className="flex items-center gap-2">
                          <Badge tone="gray">
                            {count.get(x.id) ?? 0}
                            {x.capacity ? ` / ${x.capacity}` : ''} طالباً
                          </Badge>
                          {x.active || view === 'finished' ? null : <Badge>موقوفة</Badge>}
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
