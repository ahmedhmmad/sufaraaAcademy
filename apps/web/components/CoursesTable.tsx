'use client';

// الدورات القائمة والمنتهية في جدول واحد بتبويبات (spec/136، D304): قسم الدورات وتبويب الدورات في صفحة المركز.
import Link from 'next/link';
import { useState, type ReactNode } from 'react';
import { Empty, inputCls } from '@/components/ui';
import { circleHref } from '@/lib/circle-href';
import type { CourseState, CourseView } from '@/lib/course-states';
import { courseRemaining, courseTotals, filterCourses, finishedFlags, sortCourses } from '@/lib/courses-table';
import { dmy } from '@/lib/reports/course-sheet';

const TAB_LABEL: Record<CourseView, string> = { running: 'القائمة', finished: 'المنتهية', stopped: 'الموقوفة' };
const EMPTY: Record<CourseView, string> = { running: 'لا دورات قائمة.', finished: 'لا دورات منتهية بعد.', stopped: 'لا دورات موقوفة.' };

export interface CoursesTableProps {
  /** كل دورات النطاق بحالاتها */
  courses: CourseState[];
  view: CourseView;
  hrefs: Record<CourseView, string>;
  /** المراكز لعمود المركز وتصفيته؛ بلا قيمة داخل صفحة المركز */
  centers?: { id: string; name: string }[];
}

export function CoursesTable({ courses, view, hrefs, centers }: CoursesTableProps) {
  const [center, setCenter] = useState('');
  const [q, setQ] = useState('');
  const names = new Map((centers ?? []).map((c) => [c.id, c.name]));
  const centerName = (id: string) => names.get(id) ?? '—';
  const finished = view === 'finished';
  const inView = courses.filter((c) => c.state === view);
  const rows = sortCourses(filterCourses(inView, center, q, centerName), view, centerName);
  const total = courseTotals(rows);
  const used = (centers ?? []).filter((c) => courses.some((x) => x.center_id === c.id));

  const title = (c: CourseState) => (
    <>
      <Link href={circleHref({ id: c.circle_id, type: 'course' })} className="font-bold text-navy hover:underline">
        {c.name}
        {c.sub_code ? <span className="ms-1.5 whitespace-nowrap rounded bg-gold-soft px-1.5 text-xs font-bold text-gold-700">{c.sub_code}</span> : null}
      </Link>
      {c.group_note ? <span className="block text-xs text-ink-muted">{c.group_note}</span> : null}
      {finished && finishedFlags(c) ? <span className="block text-xs text-ink-muted">{finishedFlags(c)}</span> : null}
    </>
  );
  const centerLink = (c: CourseState) => (names.has(c.center_id) ? <Link href={`/centers/${c.center_id}`} className="text-navy hover:underline">{centerName(c.center_id)}</Link> : '—');
  const teacher = (c: CourseState) => c.teacher ?? <span className="text-ink-muted">لم يُعيَّن</span>;
  const examDate = (c: CourseState) => (c.exam_date ? <bdi dir="ltr" className="whitespace-nowrap tabular-nums">{dmy(c.exam_date)}</bdi> : '—');
  const students = (c: CourseState) => (
    <span className="whitespace-nowrap tabular-nums">
      <b className="text-navy">{c.enrolled}</b>
      {c.capacity ? <span className="text-ink-muted"> من {c.capacity}</span> : null}
    </span>
  );

  const heads = ['الدورة', ...(centers ? ['المركز'] : []), 'المدرب', ...(finished ? ['تاريخ الاختبار', 'الخريجون'] : ['الطلاب / السعة', 'ما بقي لإنهائها'])];
  const td = 'px-4 py-3 text-start align-middle';

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <nav aria-label="حالة الدورات" className="flex flex-wrap gap-2">
          {(['running', 'finished', 'stopped'] as const).map((v) => {
            const n = courses.filter((c) => c.state === v).length;
            const on = v === view;
            if (v === 'stopped' && !n && !on) return null;
            return (
              <Link key={v} href={hrefs[v]} scroll={false} aria-current={on ? 'page' : undefined} className={`inline-flex h-11 items-center gap-2 rounded-xl border-[1.5px] px-4 text-sm font-bold transition ${on ? 'border-navy bg-navy text-white' : 'border-line bg-white text-navy hover:border-gold'}`}>
                {TAB_LABEL[v]}
                <span className={`rounded-lg px-2 py-0.5 text-sm font-extrabold tabular-nums ${on ? 'bg-gold text-navy' : 'bg-navy-50 text-navy'}`}>{n}</span>
              </Link>
            );
          })}
        </nav>
        <div className="flex w-full flex-wrap gap-2 sm:w-auto">
          {used.length > 1 ? (
            <select value={center} onChange={(e) => setCenter(e.target.value)} aria-label="تصفية بالمركز" className={`${inputCls} sm:w-56`}>
              <option value="">كل المراكز</option>
              {used.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
            </select>
          ) : null}
          <input type="search" value={q} onChange={(e) => setQ(e.target.value)} placeholder="ابحث باسم الدورة أو المدرب…" aria-label="بحث في الدورات" className={`${inputCls} sm:w-64`} />
        </div>
      </div>

      {!rows.length ? <Empty>{inView.length ? 'لا نتائج مطابقة.' : EMPTY[view]}</Empty> : (
        <>
          <div className="hidden overflow-x-auto rounded-2xl border border-navy bg-white shadow-card md:block">
            <table className="w-full text-sm">
              <thead className="bg-gold text-navy">
                <tr>{heads.map((h) => <th key={h} scope="col" className="px-4 py-3 text-start font-extrabold">{h}</th>)}</tr>
              </thead>
              <tbody className="divide-y divide-line">
                {rows.map((c) => (
                  <tr key={c.circle_id} className="even:bg-navy-50">
                    <td className={td}>{title(c)}</td>
                    {centers ? <td className={td}>{centerLink(c)}</td> : null}
                    <td className={td}>{teacher(c)}</td>
                    {finished ? (
                      <>
                        <td className={td}>{examDate(c)}</td>
                        <td className={`${td} text-base font-extrabold tabular-nums text-navy`}>{c.graduates}</td>
                      </>
                    ) : (
                      <>
                        <td className={td}>{students(c)}</td>
                        <td className={`${td} font-bold text-gold-700`}>{courseRemaining(c)}</td>
                      </>
                    )}
                  </tr>
                ))}
              </tbody>
              <tfoot className="border-t border-navy bg-gold-soft font-extrabold text-navy">
                <tr>
                  <td className={td} colSpan={heads.length - 2}>عدد الدورات: <span className="tabular-nums">{total.courses}</span></td>
                  {finished ? <><td /><td className={`${td} text-base tabular-nums`}>{total.graduates}</td></> : <><td className={`${td} tabular-nums`}>{total.enrolled}</td><td /></>}
                </tr>
              </tfoot>
            </table>
          </div>

          <ul className="space-y-3 md:hidden">
            {rows.map((c) => (
              <li key={c.circle_id} className="rounded-2xl border border-line bg-white p-4 text-sm shadow-card">
                {title(c)}
                <dl className="mt-3 grid grid-cols-[auto_1fr] gap-x-3 gap-y-1.5">
                  {([
                    ...(centers ? [['المركز', centerLink(c)]] : []),
                    ['المدرب', teacher(c)],
                    ...(finished ? [['تاريخ الاختبار', examDate(c)], ['الخريجون', <b key="g" className="tabular-nums text-navy">{c.graduates}</b>]] : [['الطلاب / السعة', students(c)], ['ما بقي لإنهائها', courseRemaining(c)]]),
                  ] as [string, ReactNode][]).map(([k, v]) => (
                    <div key={k} className="contents"><dt className="font-bold text-gold-700">{k}</dt><dd>{v}</dd></div>
                  ))}
                </dl>
              </li>
            ))}
            <li className="rounded-xl bg-gold-soft px-4 py-3 text-sm font-extrabold text-navy">
              عدد الدورات: {total.courses} · {finished ? `الخريجون: ${total.graduates}` : `الطلاب: ${total.enrolled}`}
            </li>
          </ul>
        </>
      )}
    </div>
  );
}
