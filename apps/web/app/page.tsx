import { redirect } from 'next/navigation';
import { SignOutButton } from '@/components/SignOutButton';
import { gateFor, ROLE_LABELS_AR, type MeSummary } from '@/lib/gate';
import { createSupabaseServer } from '@/lib/supabase/server';

export default async function Home() {
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) redirect('/login');

  const { data } = await supabase.rpc('me');
  const me = data as MeSummary | null;
  const gate = gateFor(me);

  if (gate === '/login' || !me?.profile) {
    // حساب في Auth بلا ملف نشط: لا نعيد التوجيه إلى /login (حلقة)، بل نشرح
    return (
      <main className="flex min-h-screen flex-col items-center justify-center gap-4 px-4 text-center">
        <h1 className="text-xl font-bold text-navy">حسابك غير مفعّل</h1>
        <p className="max-w-md text-slate-600">تواصل مع مشرف مركزك أو إدارة الأكاديمية لتفعيل الحساب.</p>
        <SignOutButton className="rounded-lg border border-navy px-4 py-2 text-navy hover:bg-gold-soft" />
      </main>
    );
  }
  if (gate) redirect(gate);

  const roles = [...me.global_roles, ...new Set(me.memberships.map((m) => m.role))];

  return (
    <div className="min-h-screen">
      <header className="bg-navy text-white">
        <div className="mx-auto flex max-w-5xl items-center justify-between gap-4 px-4 py-4">
          <div className="flex items-center gap-3">
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img src="/logo.jpg" alt="" width={40} height={40} className="h-10 w-10 rounded-md bg-white object-contain" />
            <span className="text-lg font-bold">أكاديمية سفراء القرآن</span>
          </div>
          <SignOutButton className="rounded-lg border border-white/40 px-3 py-1.5 text-sm hover:bg-white/10" />
        </div>
      </header>
      <main className="mx-auto max-w-5xl px-4 py-8">
        <h1 className="text-2xl font-bold text-navy">السلام عليكم، {me.profile.full_name}</h1>
        <p className="mt-2 text-slate-600">
          {roles.length ? (
            <>
              صلاحياتك: {roles.map((r) => ROLE_LABELS_AR[r] ?? r).join('، ')}
            </>
          ) : (
            'حسابك بلا دور إداري بعد.'
          )}
        </p>
        <p className="mt-8 rounded-xl border border-gold/40 bg-gold-soft px-4 py-3 text-sm text-slate-700">
          هذه لوحة المرحلة 1 (الأساس والأمان). وحدات المراكز والحلقات والتسميع تُضاف في المراحل التالية.
        </p>
      </main>
    </div>
  );
}
