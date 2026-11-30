import { circleName } from '@/lib/circle-label';
// «نقل الطالب» (D154، spec/64 §7): لمعلم حلقته أو من يدير التسجيل في مركزه. الوجهات من الخادم (transfer_destinations)
// لكل تسجيل قائم يحق للمستخدم نقله؛ وإن كان له طلب قائم يُعرض بدل النموذج.
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { PageHeader } from '@/components/ui';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';
import { TransferRequests, type TransferRequestRow } from '../../../circles/[id]/TransferRequest';
import { TransferForm, type TransferSource } from './TransferForm';

export default async function StudentTransferPage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  if (!UUID_RE.test(id)) notFound();
  const { supabase } = await requireSession();
  const [{ data: student }, { data: enrollments }, { data: reqs }] = await Promise.all([
    supabase.from('students').select('id, profiles!students_profile_id_fkey(full_name)').eq('id', id).maybeSingle(),
    supabase.from('enrollments').select('id, circles(name, group_note)').eq('student_id', id).eq('status', 'active'),
    supabase.rpc('student_transfer_requests', { p_student: id }),
  ]);
  if (!student) notFound();
  const name = (student.profiles as unknown as { full_name: string } | null)?.full_name ?? '';
  const open = ((reqs ?? []) as TransferRequestRow[]).filter((r) => r.status === 'pending' || r.status === 'pending_target');

  const sources: TransferSource[] = [];
  for (const e of enrollments ?? []) {
    const { data } = await supabase.rpc('transfer_destinations', { p_enrollment: e.id });
    if (Array.isArray(data) && data.length) sources.push({ enrollmentId: e.id as string, circle: circleName(e.circles), centers: data as TransferSource['centers'] });
  }
  if (!sources.length && !open.length) notFound();

  return (
    <div className="space-y-5">
      <PageHeader title={`نقل الطالب: ${name}`} />
      {open.length ? (
        <>
          <TransferRequests rows={open} />
          <Link href={`/students/${id}`} className="text-sm font-bold text-navy hover:underline">العودة إلى ملف الطالب</Link>
        </>
      ) : (
        <TransferForm studentId={id} sources={sources} />
      )}
    </div>
  );
}
