'use client';

import { useRouter } from 'next/navigation';
import { createSupabaseBrowser } from '@/lib/supabase/client';

export function SignOutButton({ className = '' }: { className?: string }) {
  const router = useRouter();
  return (
    <button
      type="button"
      className={className}
      onClick={async () => {
        await createSupabaseBrowser().auth.signOut();
        router.replace('/login');
        router.refresh();
      }}
    >
      تسجيل الخروج
    </button>
  );
}
