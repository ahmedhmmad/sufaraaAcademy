'use server';

import { revalidatePath } from 'next/cache';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';

export type SettingsResult = { ok: boolean; message: string };

export async function saveMeetingSettings(_previous: SettingsResult, form: FormData): Promise<SettingsResult> {
  const { supabase } = await requireSession();
  const provider = form.get('provider');
  if (provider !== 'google_meet' && provider !== 'zoom') return { ok: false, message: 'اختر مزوّد اللقاءات.' };
  const teacher = form.get('teacher');
  const host = String(form.get('host') ?? '').trim().toLowerCase();
  const setDefault = form.get('operation') === 'default';
  if (!setDefault && (typeof teacher !== 'string' || !UUID_RE.test(teacher) || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(host) || host.length > 254)) {
    return { ok: false, message: 'اختر المعلم وأدخل بريد حسابه لدى المزوّد.' };
  }
  const { error } = setDefault
    ? await supabase.rpc('learning_set_meeting_provider', { p_provider: provider })
    : await supabase.rpc('learning_link_meeting_host', { p_provider: provider, p_teacher: teacher, p_email: host });
  if (error) {
    const errors: Record<string, string> = {
      learning_host_has_bookings: 'لهذا المعلم حجوزات قائمة. يمكن تغيير حساب المضيف بعد انتهائها.',
      learning_host_in_use: 'حساب المضيف هذا مرتبط بمعلم آخر.',
      learning_forbidden: 'يتطلب ربط المعلمين صلاحية إدارة الإعدادات.',
    };
    return { ok: false, message: errors[error.message] ?? 'تعذّر حفظ الربط.' };
  }
  revalidatePath('/elrean/settings');
  revalidatePath('/elrean/schedule');
  revalidatePath('/elrean');
  return { ok: true, message: setDefault ? 'حُفظ المزوّد للمواعيد الجديدة.' : 'حُفظ ربط حساب المعلم.' };
}
