import { redirect } from 'next/navigation';
import { AuthShell } from '@/components/AuthShell';
import { createSupabaseServer } from '@/lib/supabase/server';
import { ChangePasswordForm } from './ChangePasswordForm';

export default async function ChangePasswordPage() {
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) redirect('/login');
  return (
    <AuthShell title="تغيير كلمة المرور" subtitle="يلزم اختيار كلمة مرور جديدة قبل المتابعة">
      <ChangePasswordForm />
    </AuthShell>
  );
}
