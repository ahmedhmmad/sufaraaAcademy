'use server';
import { cookies } from 'next/headers';
import { revalidatePath } from 'next/cache';
import { ACTIVE_ROLE_COOKIE } from '@/lib/active-role';

/** يحفظ الدور النشط لسنة؛ صحته تُفحص عند القراءة (resolveActiveRole) فلا يصير دوراً لا يملكه */
export async function setActiveRole(role: string) {
  const store = await cookies();
  store.set(ACTIVE_ROLE_COOKIE, role.slice(0, 40), { path: '/', maxAge: 60 * 60 * 24 * 365, sameSite: 'lax', httpOnly: true });
  revalidatePath('/', 'layout');
}
