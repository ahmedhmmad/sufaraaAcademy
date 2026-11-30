'use client';

import Link from 'next/link';
import { useRouter } from 'next/navigation';
import type { MouseEvent } from 'react';
import { cell, DataTable } from '@/components/ListKit';
import { Badge } from '@/components/ui';
import { STUDENT_STATUS } from '@/lib/labels';
import { formatQuarters } from '@/lib/quarters';
import { PlanAlertBadge, type PlanAlert } from '../TeacherStudentsBar';

interface RosterRow {
  id: string;
  name: string;
  username: string | null;
  center: string | null;
  circles: string[];
  juz: number | null;
  quarters: number;
  status: string;
  alert: PlanAlert | null;
  /** D228: طالب سُجِّل من تقرير المعلم بلا رقم هوية */
  pending?: boolean;
}

// Send the visible row values once; the table markup is shared across rows and visits.
export function RosterTable({ rows, offset, teacherOnly }: { rows: RosterRow[]; offset: number; teacherOnly: boolean }) {
  const router = useRouter();
  const StudentLink = teacherOnly ? 'a' : Link;

  function openStudent(event: MouseEvent<HTMLTableElement>) {
    if (event.defaultPrevented || event.button !== 0 || event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return;
    const anchor = event.target instanceof Element ? event.target.closest('a') : null;
    if (!anchor || anchor.target || anchor.hasAttribute('download') || anchor.origin !== window.location.origin) return;
    event.preventDefault();
    router.push(anchor.pathname + anchor.search + anchor.hash);
  }
  return (
    <DataTable onClick={teacherOnly ? openStudent : undefined} head={['م', 'الطالب', 'المركز', 'الحلقة', 'الجزء الحالي', 'حفظ الشهر', 'الحالة', '']}>
      {rows.map((row, i) => {
        const status = STUDENT_STATUS[row.status]!;
        return (
          <tr key={row.id} className="hover:bg-paper">
            <td className={`${cell} w-12 tabular-nums text-ink-muted`}>{offset + i + 1}</td>
            <td className={cell}>
              <StudentLink {...(i === 0 ? { elementtiming: 'first-roster-name' } : {})} href={`/students/${row.id}`} className="font-bold text-navy hover:underline">{row.name}</StudentLink>
              {row.alert ? <PlanAlertBadge alert={row.alert} /> : null}
              {row.pending ? <Badge tone="gold">بيانات ناقصة</Badge> : null}
              {row.username ? <div dir="ltr" className="text-end font-mono text-[11px] text-ink-muted">{row.username}</div> : null}
            </td>
            <td className={cell}>{row.center ?? '—'}</td>
            <td className={cell}>{row.circles.length ? row.circles.join('، ') : <span className="font-bold text-gold-700">غير مسجَّل</span>}</td>
            <td className={`${cell} tabular-nums`}>{row.juz ? `الجزء ${row.juz}` : '—'}</td>
            <td className={`${cell} font-bold tabular-nums text-gold-700`}>{row.quarters ? formatQuarters(row.quarters) : '—'}</td>
            <td className={cell}><Badge tone={status.tone}>{status.label}</Badge></td>
            <td className={cell}>
              <StudentLink href={`/students/${row.id}?tab=info`} className="text-xs font-bold text-gold-700 hover:underline">{row.circles.length ? 'البيانات' : 'تسجيل في حلقة'}</StudentLink>
            </td>
          </tr>
        );
      })}
    </DataTable>
  );
}
