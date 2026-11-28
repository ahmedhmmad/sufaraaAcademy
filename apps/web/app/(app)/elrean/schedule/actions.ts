'use server';

import { revalidatePath } from 'next/cache';
import { requireSession } from '@/lib/server/session';
import { meetingProvidersConfigured } from '@/lib/server/learning-meeting';
import { UUID_RE } from '@/lib/uuid';

export type ScheduleResult = { ok: boolean; text: string };
type SlotBookingPolicy = { provider: keyof ReturnType<typeof meetingProvidersConfigured>; before_link: boolean };

const messages: Record<string, string> = {
  learning_forbidden: 'يتطلب هذا الإجراء صلاحية على الطالب أو الحلقة.',
  learning_invalid: 'تحقّق من الموعد والمدة والسعة والتوقيت.',
  learning_conflict: 'يتعارض هذا الموعد مع حصة أو حجز قائم.',
  learning_unavailable: 'انتهت مهلة الحجز أو لم يعد الموعد متاحًا.',
  learning_subscription_required: 'يلزم اشتراك نشط يغطي موعد الحصة.',
  learning_provider_unavailable: 'يُفتح الحجز عند اكتمال إعداد المزوّد وربط حساب المعلم.',
  learning_phone_required: 'أضف رقم جوالك الدولي إلى ملف حسابك أولًا.',
  learning_reminder_unavailable: 'التذكير اليدوي متاح خلال آخر 24 ساعة، خارج نافذة التذكير الآلي، ولجهة اتصال وافقت على المراسلة.',
  learning_schedule_changed: 'تغيّر الموعد أو انتهت صلاحيته. أعد تحميل الصفحة.',
  learning_reschedule_bookings: 'يتعارض الوقت الجديد مع حجز أو اشتراك. يجب أيضًا أن يسبق تعديل موعد محجوز الحصة الجديدة بساعة على الأقل.',
  learning_reschedule_linked: 'بدأ تجهيز رابط اللقاء أو أُنشئ بالفعل. استخدم الإلغاء ثم نشر موعد بديل.',
  learning_reschedule_reminded: 'بدأ إرسال تذكير بالموعد الحالي. استخدم الإلغاء ثم نشر موعد بديل.',
};

export async function scheduleAction(_state: ScheduleResult, form: FormData): Promise<ScheduleResult> {
  const { supabase } = await requireSession();
  const operation = form.get('operation');
  const slot = form.get('slot');
  const student = form.get('student');
  const timezone = String(form.get('timezone') ?? '');
  const validSlot = typeof slot === 'string' && UUID_RE.test(slot);
  const validStudent = typeof student === 'string' && UUID_RE.test(student);
  const response = async () => {
    if ((operation === 'book' || operation === 'cancel_booking' || operation === 'remind') && (!validSlot || !validStudent)) return null;
    if (operation === 'book') {
      const { data, error } = await supabase.rpc('learning_slot_booking_policy', { p_slot: slot, p_student: student });
      if (error) return { error, data: null };
      const policy = data as SlotBookingPolicy | null;
      const configured = meetingProvidersConfigured();
      if (policy && !policy.before_link && !configured[policy.provider]) {
        return { error: { message: 'learning_provider_unavailable' }, data: null };
      }
      return supabase.rpc('learning_book', { p_slot: slot, p_student: student });
    }
    if (operation === 'remind') return supabase.rpc('learning_manual_reminder', { p_slot: slot, p_student: student });
    if (operation === 'whatsapp_on' || operation === 'whatsapp_off') {
      return supabase.rpc('learning_whatsapp_preference', { p_enabled: operation === 'whatsapp_on', p_timezone: timezone });
    }
    if (operation === 'reschedule' && validSlot) {
      const local = String(form.get('local') ?? '');
      const expected = String(form.get('expected') ?? '');
      const end = String(form.get('expected_end') ?? '');
      if (!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/.test(local) || !Number.isFinite(Date.parse(expected)) || !Number.isFinite(Date.parse(end))) return null;
      return supabase.rpc('learning_reschedule_slot', { p_slot: slot, p_local: local, p_timezone: timezone,
        p_minutes: Number(form.get('minutes')), p_expected: expected, p_expected_end: end });
    }
    if (operation === 'publish' || operation === 'admin_publish') {
      const circle = form.get('circle');
      const local = String(form.get('local') ?? '');
      if (typeof circle !== 'string' || !UUID_RE.test(circle) || !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/.test(local)) return null;
      const args = { p_circle: circle, p_local: local, p_timezone: timezone,
        p_minutes: Number(form.get('minutes')), p_capacity: Number(form.get('capacity')), p_weeks: Number(form.get('weeks')) };
      if (operation === 'admin_publish') {
        const teacher = form.get('teacher');
        if (typeof teacher !== 'string' || !UUID_RE.test(teacher)) return null;
        return supabase.rpc('learning_admin_publish_slots', { ...args, p_teacher: teacher });
      }
      return supabase.rpc('learning_publish_slots', { ...args, p_teams_url: null });
    }
    if ((operation === 'cancel_slot' || operation === 'cancel_booking') && validSlot) {
      return supabase.rpc('learning_manage_slot', { p_slot: slot, p_student: student, p_action: operation, p_url: null });
    }
    return null;
  };
  const result = await response();
  if (!result) return { ok: false, text: 'تحقّق من البيانات المدخلة.' };
  if (result.error) return { ok: false, text: messages[result.error.message] ?? 'تعذّر حفظ التغيير. حاول مرة أخرى.' };
  revalidatePath('/elrean/schedule');
  revalidatePath('/elrean/schedule/manage');
  if (operation === 'remind') return { ok: true, text: result.data ? 'أُضيف التذكير إلى طابور الإرسال.' : 'سبق طلب تذكير لهذا الطالب في هذه الحصة.' };
  return { ok: true, text: 'تم حفظ التغيير.' };
}
