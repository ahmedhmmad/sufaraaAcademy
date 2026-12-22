import { notFound } from 'next/navigation';
import { TeacherProfileForm } from '@/components/TeacherProfileForm';
import { Card, PageHeader } from '@/components/ui';
import { requireSession } from '@/lib/server/session';
import { loadTeacherProfile } from '@/lib/server/teacher-profile';

// D277: «بياناتي» من زر رئيسية المعلم ومن قائمة «حسابي»
export default async function MyProfilePage() {
  const { supabase, user, me } = await requireSession();
  if (!me.memberships.length && !me.global_roles.length) notFound();
  const values = await loadTeacherProfile(supabase, user.id);
  return (
    <>
      <PageHeader title="بياناتي" subtitle="بياناتك الشخصية والعلمية وسيرتك الذاتية" />
      <div className="max-w-3xl">
        <Card title="تحديث البيانات">
          <TeacherProfileForm userId={user.id} values={values} />
        </Card>
      </div>
    </>
  );
}
