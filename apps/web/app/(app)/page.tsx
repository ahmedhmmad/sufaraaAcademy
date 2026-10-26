import { checkedAll } from '@/lib/server/query';
import Link from 'next/link';
import { Card, PageHeader } from '@/components/ui';
import { can } from '@/lib/me';
import { requireSession } from '@/lib/server/session';

async function count(supabase: Awaited<ReturnType<typeof requireSession>>['supabase'], table: string, filter?: (q: any) => any) {
  let q = supabase.from(table).select('id', { count: 'exact', head: true });
  if (filter) q = filter(q);
  const { count: n } = await q;
  return n ?? 0;
}

export default async function Home() {
  const { supabase, me } = await requireSession();

  // الأعداد تأتي من RLS: كل مستخدم يرى أرقام ما يحق له رؤيته فقط
  const [centers, circles, students, enrollments] = await checkedAll([
    can(me, 'centers.read') ? count(supabase, 'centers', (q) => q.eq('active', true)) : null,
    can(me, 'circles.read') || me.memberships.length ? count(supabase, 'circles', (q) => q.eq('active', true)) : null,
    can(me, 'students.read') ? count(supabase, 'students', (q) => q.eq('status', 'active')) : null,
    can(me, 'students.read') ? count(supabase, 'enrollments', (q) => q.eq('status', 'active')) : null,
  ]);

  const tiles = [
    { label: 'المراكز النشطة', value: centers, href: '/centers' },
    { label: 'الحلقات النشطة', value: circles, href: '/circles' },
    { label: 'الطلاب النشطون', value: students, href: '/students' },
    { label: 'التسجيلات القائمة', value: enrollments, href: '/students' },
  ].filter((t) => t.value !== null);

  return (
    <>
      <PageHeader title={`السلام عليكم، ${me.profile.full_name}`} subtitle="لوحة الأكاديمية: ما يظهر لك هنا يقتصر على نطاق صلاحياتك" />
      {tiles.length ? (
        <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
          {tiles.map((t) => (
            <Link key={t.label} href={t.href} className="rounded-xl border border-slate-200 bg-white p-4 shadow-sm transition hover:border-gold">
              <div className="text-3xl font-bold tabular-nums text-navy">{t.value}</div>
              <div className="mt-1 text-sm text-slate-600">{t.label}</div>
            </Link>
          ))}
        </div>
      ) : (
        <Card>
          <p className="text-sm text-slate-600">لا توجد وحدات متاحة لحسابك بعد. تواصل مع إدارة الأكاديمية لتحديد صلاحياتك.</p>
        </Card>
      )}
    </>
  );
}
