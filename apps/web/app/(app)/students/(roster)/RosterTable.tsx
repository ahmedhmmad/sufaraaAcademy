'use client';

import Link from 'next/link';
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
}

// Send the visible row values once; the table markup is shared across rows and visits.
export function RosterTable({ rows, offset, teacherOnly }: { rows: RosterRow[]; offset: number; teacherOnly: boolean }) {
  const prefetch = teacherOnly ? false : undefined;
  return (
    <DataTable head={['م', 'الطالب', 'المركز', 'الحلقة', 'الجزء الحالي', 'حفظ الشهر', 'الحالة', '']}>
      {rows.map((row, i) => {
        const status = STUDENT_STATUS[row.status]!;
        return (
          <tr key={row.id} className="hover:bg-paper">
            <td className={`${cell} w-12 tabular-nums text-ink-muted`}>{offset + i + 1}</td>
            <td className={cell}>
              <Link href={`/students/${row.id}`} prefetch={prefetch} className="font-bold text-navy hover:underline">{row.name}</Link>
              {row.alert ? <PlanAlertBadge alert={row.alert} /> : null}
              {row.username ? <div dir="ltr" className="text-end font-mono text-[11px] text-ink-muted">{row.username}</div> : null}
            </td>
            <td className={cell}>{row.center ?? '—'}</td>
            <td className={cell}>{row.circles.length ? row.circles.join('، ') : <span className="font-bold text-gold-700">غير مسجَّل</span>}</td>
            <td className={`${cell} tabular-nums`}>{row.juz ? `الجزء ${row.juz}` : '—'}</td>
            <td className={`${cell} font-bold tabular-nums text-gold-700`}>{row.quarters ? formatQuarters(row.quarters) : '—'}</td>
            <td className={cell}><Badge tone={status.tone}>{status.label}</Badge></td>
            <td className={cell}>
              <Link href={`/students/${row.id}?tab=info`} prefetch={prefetch} className="text-xs font-bold text-gold-700 hover:underline">{row.circles.length ? 'البيانات' : 'تسجيل في حلقة'}</Link>
            </td>
          </tr>
        );
      })}
    </DataTable>
  );
}
