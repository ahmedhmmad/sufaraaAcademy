import { notFound } from 'next/navigation';
import { Empty } from '@/components/ui';
import { cell, DataTable, ListHeader } from '@/components/ListKit';
import { requireSession } from '@/lib/server/session';
import { StaffTabs } from '../StaffTabs';
import { can } from '@/lib/me';

const KIND: Record<string, string> = { staff: 'طاقم', student: 'طالب', guardian: 'ولي أمر' };

/** أرشيف المستخدمين (D166): من حذفهم مدير النظام حذفاً ناعماً؛ لا يظهرون في أي قائمة تشغيلية وتبقى سجلاتهم التاريخية. */
export default async function UsersArchivePage() {
  const { supabase, me } = await requireSession();
  if (!me.global_roles.includes('admin')) notFound();
  const { data } = await supabase
    .from('profiles')
    .select('id, full_name, username, email, account_kind, archived_at')
    .not('archived_at', 'is', null)
    .order('archived_at', { ascending: false })
    .limit(500);
  const list = data ?? [];
  const showTitles = can(me, 'role_titles.manage') || can(me, 'roles.assign_global') || can(me, 'centers.assign_supervisor');
  return (
    <div className="space-y-6">
      <ListHeader title="أرشيف المستخدمين" subtitle="مستخدمون محذوفون: لا يستطيعون الدخول ولا يظهرون في قوائم المعلمين والطاقم، وتبقى سجلاتهم التاريخية" />
      <StaffTabs current="archive" showTitles={showTitles} showArchive />
      {list.length ? (
        <DataTable head={['م', 'الاسم', 'النوع', 'اسم الدخول', 'تاريخ الحذف']} minWidth="36rem">
          {list.map((p, i) => (
            <tr key={p.id as string} className="hover:bg-paper">
              <td className={`${cell} w-12 tabular-nums text-ink-muted`}>{i + 1}</td>
              <td className={`${cell} font-bold text-navy`}>{p.full_name as string}</td>
              <td className={cell}>{KIND[p.account_kind as string] ?? (p.account_kind as string)}</td>
              <td className={cell}><span dir="ltr" className="font-mono text-xs text-ink-muted">{(p.username ?? p.email ?? '—') as string}</span></td>
              <td className={`${cell} tabular-nums`}>{new Date(p.archived_at as string).toLocaleDateString('ar-EG-u-nu-latn')}</td>
            </tr>
          ))}
        </DataTable>
      ) : (
        <Empty>لا مستخدمين محذوفين.</Empty>
      )}
    </div>
  );
}
