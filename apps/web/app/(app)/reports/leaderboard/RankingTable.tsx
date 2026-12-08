'use client';

export interface Row {
  student_id: string;
  name: string;
  center: string;
  program: string | null;
  new_pages: number;
  review_pages: number;
  reading_pages: number;
  tathbeet_pages: number;
  work_days: number;
  sessions: number;
  attendance_days: number;
  score: number;
}

const num = (n: number) => String(Math.round(Number(n) * 100) / 100);

export function RankingTable({ rows, programNames }: { rows: Row[]; programNames: Record<string, string> }) {
  return (
    <div className="overflow-x-auto" style={{ contentVisibility: 'auto', containIntrinsicBlockSize: `auto ${(rows.length + 1) * 36}px` }}>
      <table className="w-full min-w-[44rem] table-fixed border border-navy text-sm">
        <colgroup>
          <col style={{ width: '5%' }} /><col style={{ width: '19%' }} /><col style={{ width: '18%' }} /><col style={{ width: '13%' }} />
          <col span={6} />
        </colgroup>
        <thead>
          <tr className="bg-gold text-navy">
            {['#', 'الطالب', 'المركز', 'البرنامج', 'حفظ', 'مراجعة', 'قراءة', 'تثبيت', 'الحضور', 'النقاط'].map((h) => <th key={h} className="px-3 py-2 text-start font-bold">{h}</th>)}
          </tr>
        </thead>
        <tbody>
          {rows.map((r, i) => (
            <tr key={r.student_id} className={i % 2 ? 'bg-navy-50' : 'bg-white'}>
              <td className="px-3 py-2 tabular-nums">{i + 1}</td>
              <td className="px-3 py-2 font-bold text-navy">{r.name}</td>
              <td className="px-3 py-2">{r.center}</td>
              <td className="px-3 py-2">{r.program ? programNames[r.program] ?? r.program : '—'}</td>
              <td className="px-3 py-2 tabular-nums">{num(r.new_pages)}</td>
              <td className="px-3 py-2 tabular-nums">{num(r.review_pages)}</td>
              <td className="px-3 py-2 tabular-nums">{num(r.reading_pages)}</td>
              <td className="px-3 py-2 tabular-nums">{num(r.tathbeet_pages)}</td>
              <td className="px-3 py-2 tabular-nums">{r.attendance_days}</td>
              <td className="px-3 py-2 font-bold tabular-nums text-gold-700">{num(r.score)}</td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}
