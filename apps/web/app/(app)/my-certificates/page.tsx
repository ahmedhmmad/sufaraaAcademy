import { Badge, Card, Empty, PageHeader } from '@/components/ui';
import { requireSession } from '@/lib/server/session';

interface Row { id: string; serial: string; status: string; title: string; student: string; issued_at: string | null; related: string | null; verify_code: string | null; revoke_reason: string | null }

/** شهادات الطالب وأبناء ولي الأمر الصادرة (والملغاة بسببها)، بتنزيل PDF ورابط التحقق */
export default async function MyCertificatesPage() {
  const { supabase } = await requireSession();
  const { data } = await supabase.rpc('list_certificates', { p_limit: 200 });
  const rows = ((data ?? []) as Row[]).filter((r) => r.status === 'issued' || r.status === 'revoked');
  return (
    <>
      <PageHeader title="شهاداتي" subtitle="الشهادات الصادرة لك أو لأبنائك" />
      {rows.length ? (
        <div className="grid gap-4 md:grid-cols-2">
          {rows.map((r) => (
            <Card key={r.id} title={r.title} action={<Badge tone={r.status === 'issued' ? 'green' : 'red'}>{r.status === 'issued' ? 'صادرة' : 'ملغاة'}</Badge>}>
              <p className="text-sm">
                <b className="text-navy">{r.student}</b>
                {r.related ? ` · ${r.related}` : ''}
              </p>
              <p className="mt-1 text-xs text-ink-muted" dir="ltr">{r.serial}</p>
              {r.revoke_reason ? <p className="mt-2 text-sm text-bad-fg">أُلغيت: {r.revoke_reason}</p> : null}
              <div className="mt-3 flex gap-4 text-sm font-bold">
                {r.status === 'issued' ? <a href={`/api/v1/certificates/${r.id}/pdf`} className="text-gold-700 hover:underline">تنزيل PDF</a> : null}
                {r.verify_code ? <a href={`/verify/${r.verify_code}`} className="text-primary-container hover:underline">صفحة التحقق</a> : null}
              </div>
            </Card>
          ))}
        </div>
      ) : (
        <Empty>لا شهادات صادرة بعد.</Empty>
      )}
    </>
  );
}
