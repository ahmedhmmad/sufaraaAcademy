'use server';

import { revalidatePath } from 'next/cache';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';

export type CatalogResult = { ok: boolean; message: string };

const errors: Record<string, string> = {
  catalog_forbidden: 'تحتاج إلى صلاحية إدارة الإعدادات.',
  catalog_invalid: 'تحقّق من بيانات العرض.',
  catalog_conflict: 'تغيّر العرض منذ فتح الصفحة. أعد تحميلها قبل متابعة التعديل.',
  catalog_incomplete: 'أدخل الوصف والمحاور بالعربية، وأكمل الترجمة الإنجليزية إذا بدأت إدخالها.',
  catalog_invalid_price: 'أدخل سعرًا شهريًا أكبر من صفر وحدد العملة.',
};

export async function saveCatalogOffer(_previous: CatalogResult, form: FormData): Promise<CatalogResult> {
  const program = form.get('program');
  const rawVersion = form.get('version');
  const operation = form.get('operation');
  if (typeof program !== 'string' || !UUID_RE.test(program) || typeof rawVersion !== 'string'
    || !/^\d{1,9}$/.test(rawVersion) || (operation !== 'save' && operation !== 'publish' && operation !== 'withdraw')) {
    return { ok: false, message: 'تعذّر قراءة بيانات العرض. أعد تحميل الصفحة.' };
  }
  const fields = ['description_ar','outline_ar','title_en','description_en','outline_en','language','mode','pricing','amount','currency'] as const;
  const offer = Object.fromEntries(fields.map((key) => [key, String(form.get(key) ?? '').trim()]));
  const { supabase } = await requireSession();
  const { error } = await supabase.rpc('learning_catalog_save',
    { p_program: program, p_version: Number(rawVersion), p_action: operation, p_offer: offer });
  if (error) return { ok: false, message: errors[error.message] ?? 'تعذّر حفظ العرض.' };
  revalidatePath('/elrean/catalog/manage');
  revalidatePath('/elrean/catalog');
  revalidatePath('/elrean/catalog/[code]', 'page');
  return { ok: true, message: operation === 'publish' ? 'نُشر العرض في الكتالوج.' : operation === 'withdraw' ? 'أُوقف نشر العرض.' : 'حُفظت المسوّدة.' };
}
