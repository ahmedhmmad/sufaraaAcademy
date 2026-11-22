// ذيل ورق الأكاديمية الرسمي (D116): ورقة بلا سطر اتصال مرسوم، وسطر الاتصال يُكتب نصاً من الإعدادات
// بأيقونات ذهبية وفواصل كما في الورق الأصلي. خادم فقط (يقرأ الإعدادات بجلسة المستخدم).
import { CONTACT_ICON_D } from '@/lib/contact-icons';
import { footerItems, type AcademyContacts } from '@/lib/contacts';
import { createSupabaseServer } from '@/lib/supabase/server';

export const LETTERHEAD_SRC = '/letterhead-a4-blank.webp';



export async function getAcademyContacts(): Promise<AcademyContacts | null> {
  const supabase = await createSupabaseServer();
  const { data } = await supabase.rpc('get_academy_contacts');
  return (data as AcademyContacts | null) ?? null;
}

/** سطر الاتصال أسفل الصفحة (تحت الخط الذهبي في الورق)، مطلق داخل .page بعرض A4 */
export function LetterheadFooter({ contacts, top = '280mm' }: { contacts: AcademyContacts | null; top?: string }) {
  const items = footerItems(contacts);
  if (!items.length) return null;
  return (
    <div className="absolute inset-x-[10mm] flex items-center justify-center gap-2 text-navy" style={{ top, height: '10mm' }} dir="rtl">
      {items.map((it, i) => (
        <span key={it.key} className="flex items-center gap-1.5">
          {i > 0 ? <span className="mx-1.5 h-[5mm] w-px bg-navy" aria-hidden="true" /> : null}
          <span className="flex h-[6.5mm] w-[6.5mm] items-center justify-center rounded-full bg-gold-gradient">
            <svg viewBox="0 0 24 24" className="h-[3.8mm] w-[3.8mm] fill-white" aria-hidden="true"><path d={CONTACT_ICON_D[it.key]} /></svg>
          </span>
          <span className="text-[10.5px] font-bold" dir={it.ltr ? 'ltr' : 'rtl'}>{it.value}</span>
        </span>
      ))}
    </div>
  );
}
