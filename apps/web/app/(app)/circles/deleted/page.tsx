import Link from 'next/link';
import { notFound } from 'next/navigation';
import { KindTag, kindStripe } from '@/components/CircleKind';
import { Empty, PageHeader } from '@/components/ui';
import { circleHref } from '@/lib/circle-href';
import { requireSession } from '@/lib/server/session';
import { DeletedCircleActions } from './DeletedCircleActions';
import { BulkCheck, BulkDeletedBar, BulkSelectProvider } from '../BulkCircleSelect';

interface DeletedCircle {
  id: string;
  name: string;
  type: string;
  center: string;
  deleted_at: string;
  deleted_by: string | null;
  reason: string | null;
  students: number;
  attendance: number;
  work: number;
  reports: number;
  exams: number;
  has_certificates: boolean;
}

/** المحذوفات (spec/94): الحلقات والدورات المحذوفة حذفاً ناعماً، لمدير النظام وحده: استعادة أو حذف نهائي */
export default async function DeletedCirclesPage() {
  const { supabase, me } = await requireSession();
  if (!me.global_roles.includes('admin')) notFound();
  const { data } = await supabase.rpc('deleted_circles').throwOnError();
  const rows = (data ?? []) as DeletedCircle[];

  return (
    <div className="space-y-5">
      <PageHeader
        title="الحلقات والدورات المحذوفة"
        subtitle="حُذفت لأنها أُنشئت خطأً. سجلاتها محفوظة: الاستعادة تعيدها موقوفة بطلابها، والحذف النهائي يمحوها مع سجلاتها"
      />
      <Link href="/circles/archive" className="text-sm font-bold text-gold-700 hover:underline">← أرشيف الحلقات والدورات</Link>
      {!rows.length ? <Empty>لا حلقات ولا دورات محذوفة.</Empty> : (
        <BulkSelectProvider items={rows.map((c) => ({ id: c.id, name: c.name, students: c.students, noPurge: c.has_certificates }))}>
        <BulkDeletedBar />
        <div className="space-y-3">
          {rows.map((c) => {
            const records = [
              c.attendance ? `${c.attendance} حضور` : '',
              c.work ? `${c.work} عمل` : '',
              c.reports ? `${c.reports} تقرير` : '',
              c.exams ? `${c.exams} اختبار` : '',
            ].filter(Boolean);
            return (
              <div key={c.id} className={`flex flex-wrap items-center gap-3 rounded-2xl border border-line bg-white p-4 shadow-card ${kindStripe(c.type)}`}>
                <BulkCheck id={c.id} name={c.name} />
                <div className="min-w-0 flex-1">
                  <Link href={circleHref({ id: c.id, type: c.type })} className="font-bold text-navy hover:underline">{c.name}</Link>
                  <div className="text-xs text-ink-muted">
                    {c.center} · حُذفت {c.deleted_at.slice(0, 10)}{c.deleted_by ? ` بيد ${c.deleted_by}` : ''} · {c.students} طالباً أُنهي تسجيلهم
                    {records.length ? ` · محفوظ: ${records.join('، ')}` : ' · بلا سجلات'}
                  </div>
                  {c.has_certificates ? <div className="mt-1 text-xs font-bold text-gold-700">لها شهادة صادرة: تُستعاد ولا تُحذف نهائياً</div> : null}
                  {c.reason ? (
                    <div className="mt-1 text-xs">
                      <span className="font-bold text-gold-700">السبب :</span> <span className="text-navy">{c.reason}</span>
                    </div>
                  ) : null}
                </div>
                <KindTag type={c.type} />
                <DeletedCircleActions circleId={c.id} name={c.name} />
              </div>
            );
          })}
        </div>
        </BulkSelectProvider>
      )}
    </div>
  );
}
