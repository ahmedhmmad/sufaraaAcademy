'use server';

import { redirect } from 'next/navigation';
import { revalidatePath } from 'next/cache';
import { courseCode } from '@/lib/learning-catalog';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';

export type ApplicationAction = { ok: boolean; message: string };

const messages: Record<string, string> = {
  application_forbidden: 'لا يسمح حسابك بهذا الإجراء لهذا الطالب أو الطلب.',
  application_offer_unavailable: 'هذا العرض غير متاح للتقديم الآن.',
  application_offer_changed: 'تغيّرت رسوم الدورة. أعد فتح صفحة الطلب لمراجعة السعر الحالي.',
  application_invalid: 'تحقّق من بيانات الطلب.',
  application_already_active: 'للطالب اشتراك نشط في هذه الدورة.',
  application_duplicate: 'يوجد طلب مفتوح لهذا الطالب في هذه الدورة.',
  application_group_unavailable: 'اختر مجموعة نشطة ومرتبطة بالدورة ضمن صلاحيات التسجيل.',
  application_group_full: 'اكتملت سعة المجموعة منذ الموافقة. الطلب ما زال بانتظار التفعيل.',
  application_student_inactive: 'ملف الطالب غير نشط.',
  application_state_changed: 'تغيّرت حالة الطلب. أعد تحميل الصفحة.',
  application_payment_required: 'أدخل مرجع السداد بعد التحقق منه.',
  application_rejection_reason: 'اكتب سبب الرفض ليظهر لصاحب الطلب.',
  subscription_period_conflict: 'تتعارض فترة الاشتراك مع فترة مسجّلة.',
};

export async function submitApplication(code: string, _state: ApplicationAction, form: FormData): Promise<ApplicationAction> {
  const student = form.get('student');
  const email = form.get('email');
  const language = form.get('language');
  const pricing = form.get('pricing');
  const currency = form.get('currency');
  const amount = form.get('amount');
  if (!courseCode.test(code) || typeof student !== 'string' || !UUID_RE.test(student) || typeof email !== 'string'
    || (language !== 'ar' && language !== 'en') || (pricing !== 'free' && pricing !== 'monthly')
    || (pricing === 'monthly' && (typeof currency !== 'string' || !/^[A-Z]{3}$/.test(currency)
      || typeof amount !== 'string' || !/^\d{1,6}(\.\d{1,2})?$/.test(amount)))) {
    return { ok: false, message: messages.application_invalid! };
  }
  const { supabase } = await requireSession();
  const { error } = await supabase.rpc('learning_submit_application', { p_code: code, p_student: student, p_email: email.trim(),
    p_language: language, p_pricing: pricing, p_amount: pricing === 'monthly' ? Number(amount) : null,
    p_currency: pricing === 'monthly' ? currency : null });
  if (error) return { ok: false, message: messages[error.message] ?? 'تعذّر إرسال الطلب.' };
  revalidatePath('/elrean/applications');
  redirect('/elrean/applications');
}

export async function changeApplication(id: string, _state: ApplicationAction, form: FormData): Promise<ApplicationAction> {
  const action = form.get('action');
  const circle = form.get('circle');
  if (!UUID_RE.test(id) || (action !== 'cancel' && action !== 'approve' && action !== 'reject' && action !== 'activate')
    || (action === 'approve' && (typeof circle !== 'string' || !UUID_RE.test(circle)))) {
    return { ok: false, message: messages.application_invalid! };
  }
  const { supabase } = await requireSession();
  const { error } = action === 'cancel'
    ? await supabase.rpc('learning_cancel_application', { p_application: id })
    : await supabase.rpc('learning_review_application', {
      p_application: id, p_action: action, p_circle: action === 'approve' ? circle : null,
      p_note: String(form.get('note') ?? '').trim(), p_reference: String(form.get('reference') ?? '').trim(),
    });
  if (error) return { ok: false, message: messages[error.message] ?? 'تعذّر تحديث الطلب. تحقّق من المجموعة وملف الطالب.' };
  revalidatePath('/elrean/applications');
  revalidatePath('/elrean/applications/manage');
  revalidatePath('/elrean/my-courses');
  return { ok: true, message: action === 'activate' ? 'تم تفعيل الاشتراك وإدراج التأكيد للإرسال.' : 'حُدّثت حالة الطلب.' };
}
