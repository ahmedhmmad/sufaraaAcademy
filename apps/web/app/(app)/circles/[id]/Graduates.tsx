import Link from 'next/link';
import { Section } from '@/components/PageKit';
import { Badge } from '@/components/ui';
import { GRADUATE_OUTCOME, graduatesSubtitle, type GraduateRow } from '@/lib/course-states';
import { CERT_STATUS } from '@/lib/labels';

/** قسم «الخريجون» (spec/123): الناجحون بنتيجتهم وشهادتهم، ومن انتهى تسجيله أو نُقل بحالته */
export function Graduates({ rows, isCourse }: { rows: GraduateRow[]; isCourse: boolean }) {
  const heads = isCourse ? ['الطالب', 'الحالة', 'الدرجة', 'التقدير', 'تاريخ الاختبار', 'الشهادة', 'مدة التسجيل'] : ['الطالب', 'الحالة', 'مدة التسجيل'];
  const td = 'px-4 py-3 text-start';
  return (
    <Section title="الخريجون" subtitle={graduatesSubtitle(rows)}>
      <div className="overflow-x-auto rounded-2xl border border-line bg-white shadow-card">
        <table className={`w-full text-sm ${isCourse ? 'min-w-[48rem]' : 'min-w-[28rem]'}`}>
          <thead className="bg-gold-soft text-navy">
            <tr>{heads.map((h) => <th key={h} className="px-4 py-3 text-start text-xs font-extrabold">{h}</th>)}</tr>
          </thead>
          <tbody className="divide-y divide-line">
            {rows.map((r) => {
              const out = GRADUATE_OUTCOME[r.outcome];
              const cert = r.certificate ? CERT_STATUS[r.certificate] : undefined;
              return (
                <tr key={r.student_id} className="hover:bg-paper">
                  <td className={td}><Link href={`/students/${r.student_id}`} className="font-bold text-navy hover:underline">{r.name}</Link></td>
                  <td className={td}><Badge tone={out.tone}>{out.label}</Badge></td>
                  {isCourse ? (
                    <>
                      <td className={`${td} font-bold tabular-nums text-navy`}>{r.mark ?? '—'}</td>
                      <td className={`${td} font-bold text-gold-700`}>{r.grade ?? '—'}</td>
                      <td className={`${td} tabular-nums text-ink-muted`}>{r.exam_date ?? '—'}</td>
                      <td className={td}>{cert ? <Badge tone={cert.tone}>{cert.label}</Badge> : <span className="text-ink-muted">{r.outcome === 'passed' ? 'لم تُطلب' : '—'}</span>}</td>
                    </>
                  ) : null}
                  <td className={`${td} tabular-nums text-ink-muted`}>
                    {r.start_date ? `من ${r.start_date}` : '—'} {r.end_date ? `إلى ${r.end_date}` : r.enrolled ? '(ما زال مسجَّلاً)' : ''}
                  </td>
                </tr>
              );
            })}
          </tbody>
        </table>
      </div>
    </Section>
  );
}
