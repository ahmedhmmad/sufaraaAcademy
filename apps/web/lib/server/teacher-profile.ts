// D277: قيم نموذج «بياناتي» لصاحب الحساب (صفحة الإكمال الإلزامية وصفحة «بياناتي»)
import type { SupabaseClient } from '@supabase/supabase-js';
import type { TeacherProfileValues } from '@/components/TeacherProfileForm';

export async function loadTeacherProfile(supabase: SupabaseClient, userId: string): Promise<TeacherProfileValues> {
  const [profile, details, cv] = await Promise.all([
    supabase.from('profiles').select('full_name, phone, birth_date').eq('id', userId).single(),
    supabase.rpc('get_staff_details', { p_user: userId }),
    supabase.rpc('get_staff_cv', { p_user: userId }),
  ]);
  // لا يُعرض نموذج فارغ عند فشل القراءة: حفظه كان سيمسح المحفوظ
  const error = profile.error ?? details.error ?? cv.error;
  if (error) throw new Error(error.message);
  const p = profile.data as { full_name: string; phone: string | null; birth_date: string | null };
  const d = (details.data ?? {}) as Partial<TeacherProfileValues>;
  return {
    full_name: p.full_name, phone: p.phone, birth_date: p.birth_date,
    whatsapp: d.whatsapp ?? null, national_id: d.national_id ?? null, marital_status: d.marital_status ?? null, residence: d.residence ?? null,
    qualification: d.qualification ?? null, specialization: d.specialization ?? null,
    quran_memorized_parts: d.quran_memorized_parts ?? null, quran_mastered_parts: d.quran_mastered_parts ?? null,
    full_quran_mastered: d.full_quran_mastered ?? false, tajweed_courses: d.tajweed_courses ?? [], quran_ijazat: d.quran_ijazat ?? [],
    cv_name: (cv.data as { name: string } | null)?.name ?? null,
  };
}
