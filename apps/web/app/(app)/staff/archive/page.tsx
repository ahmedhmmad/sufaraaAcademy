import { notFound } from 'next/navigation';
import { Empty } from '@/components/ui';
import { cell, DataTable, ListHeader } from '@/components/ListKit';
import { requireSession } from '@/lib/server/session';
import { RestoreUserButton } from '@/components/RestoreUserButton';
import { StaffTabs } from '../StaffTabs';
import { can } from '@/lib/me';

const KIND: Record<string, string> = { staff: 'طاقم', student: 'طالب', guardian: 'ولي أمر' };

/** أرشيف المستخدمين (D166): من حذفهم مدير النظام حذفاً ناعماً؛ لا يظهرون في أي قائمة تشغيلية وتبقى سجلاتهم التاريخية. */
export default async function UsersArchivePage() {
  const { supabase, me } = await requireSession();
  if (!me.global_roles.includes('admin')) notFound();
  const { data } = await supabase
    .from('profiles')
    .select('id, full_name, username, email, account_kind, archived_at, pseudonymized_at, released_identity')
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
        <DataTable head={['م', 'الاسم', 'النوع', 'اسم الدخول', 'تاريخ الحذف', 'إجراء']} minWidth="44rem">
          {list.map((p, i) => (
            <tr key={p.id as string} className="hover:bg-paper">
              <td className={`${cell} w-12 tabular-nums text-ink-muted`}>{i + 1}</td>
              <td className={`${cell} font-bold text-navy`}>{p.full_name as string}</td>
              <td className={cell}>{KIND[p.account_kind as string] ?? (p.account_kind as string)}</td>
              <td className={cell}><span dir="ltr" className="font-mono text-xs text-ink-muted">{loginOf(p)}</span></td>
              <td className={`${cell} tabular-nums`}>{new Date(p.archived_at as string).toLocaleDateString('ar-EG-u-nu-latn')}</td>
              <td className={cell}>{p.pseudonymized_at ? <span className="text-xs text-ink-muted">مُحي نهائياً</span> : <RestoreUserButton userId={p.id as string} login={loginOf(p)} />}</td>
            </tr>
          ))}
        </DataTable>
      ) : (
        <Empty>لا مستخدمين محذوفين.</Empty>
      )}
    </div>
  );
}

/** اسم الدخول الأصلي: بعد الحذف يُحرَّر الحقل ويُحفظ الأصل في released_identity (D271). */
function loginOf(p: Record<string, unknown>): string {
  const ri = (p.released_identity ?? {}) as { username?: string; email?: string };
  return ri.username ?? ri.email ?? (p.username as string | null) ?? (p.email as string | null) ?? '—';
}
