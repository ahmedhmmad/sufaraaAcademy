import { redirect } from 'next/navigation';
import { AuthShell } from '@/components/AuthShell';
import { createSupabaseServer } from '@/lib/supabase/server';
import { MfaForm } from './MfaForm';

export default async function MfaPage() {
  const supabase = await createSupabaseServer();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) redirect('/login');
  return (
    <AuthShell title="التحقق بخطوتين" subtitle="مطلوب لحسابك قبل المتابعة">
      <MfaForm />
    </AuthShell>
  );
}
