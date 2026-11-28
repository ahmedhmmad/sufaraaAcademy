'use server';

import { revalidatePath } from 'next/cache';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';

export type ActivationState = { message: string; success: boolean };

const errors: Record<string, string> = {
  subscription_forbidden: 'لا تملك صلاحية تفعيل الاشتراك لهذا التسجيل.',
  subscription_invalid_details: 'تحقّق من تاريخ بداية الفترة والبريد وبيانات السداد.',
  subscription_period_conflict: 'تتعارض البيانات مع فترة اشتراك مسجّلة لهذه الدورة.',
  subscription_enrollment_inactive: 'يتطلب التفعيل تسجيلًا قائمًا وطالبًا ودورة نشطين.',
};

export async function activateSubscription(studentId: string, _state: ActivationState, form: FormData): Promise<ActivationState> {
  const enrollment = form.get('enrollment');
  const start = form.get('start');
  if (!UUID_RE.test(studentId) || typeof enrollment !== 'string' || !UUID_RE.test(enrollment)
    || typeof start !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(start)) {
    return { success: false, message: 'اختر التسجيل وأدخل تاريخ بداية صحيحًا.' };
  }

  const { supabase } = await requireSession();
  const { error } = await supabase.rpc('activate_learning_subscription', {
    p_student: studentId,
    p_enrollment: enrollment,
    p_start: start,
    p_kind: form.get('payment'),
    p_reference: form.get('reference'),
    p_email: form.get('email'),
    p_language: form.get('language'),
  });
  if (error) return { success: false, message: errors[error.message] ?? 'تعذّر تفعيل الاشتراك. تحقّق من البيانات وأعد المحاولة.' };
  revalidatePath(`/students/${studentId}/learning-subscriptions`);
  return { success: true, message: 'الاشتراك مفعّل. تظهر حالة رسالة التأكيد في سجل الاشتراكات أدناه.' };
}
