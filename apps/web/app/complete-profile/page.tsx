import { redirect } from 'next/navigation';
import { SignOutButton } from '@/components/SignOutButton';
import { TeacherProfileForm } from '@/components/TeacherProfileForm';
import { gateFor } from '@/lib/gate';
import { sessionState } from '@/lib/server/session';
import { loadTeacherProfile } from '@/lib/server/teacher-profile';

export const metadata = { title: 'أكمل بياناتك' };

// D277: يصلها المعلم الذي لم يحدّث بياناته من أي صفحة، ولا يدخل الموقع قبل الحفظ. خارج (app) كي لا تدور إعادة التوجيه.
export default async function CompleteProfilePage() {
  const { supabase, user, me } = await sessionState();
  if (!user) redirect('/login');
  const gate = gateFor(me);
  if (gate === '/login') redirect('/inactive');
  if (gate !== '/complete-profile') redirect(gate ?? '/');
  const values = await loadTeacherProfile(supabase, user.id);
  return (
    <main className="min-h-screen bg-paper px-4 py-8">
      <section className="mx-auto w-full max-w-2xl rounded-3xl border border-line bg-white p-6 shadow-card sm:p-9">
        <header className="mb-7">
          <h1 className="text-2xl font-extrabold text-navy">حدّث بياناتك لتدخل الموقع</h1>
          <p className="mt-2 text-sm leading-7 text-ink">
            راجع بياناتك وصحّح ما تغيّر منها ثم احفظها. الاسم ورقم الجوال ورقم الواتساب مطلوبة، والباقي اختياري. لا يُفتح الموقع ولا التسجيل فيه قبل الحفظ، ويُطلب ذلك مرة واحدة.
          </p>
        </header>
        <TeacherProfileForm userId={user.id} values={values} gate />
        <div className="mt-6 border-t border-line pt-4 text-center">
          <SignOutButton className="text-sm font-bold text-ink-muted underline" />
        </div>
      </section>
    </main>
  );
}
