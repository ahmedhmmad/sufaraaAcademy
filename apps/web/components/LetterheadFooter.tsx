// ذيل ورق الأكاديمية الرسمي (D116): ورقة بلا سطر اتصال مرسوم، وسطر الاتصال يُكتب نصاً من الإعدادات
// بأيقونات ذهبية وفواصل كما في الورق الأصلي. خادم فقط (يقرأ الإعدادات بجلسة المستخدم).
import type { ReactNode } from 'react';
import { footerItems, type AcademyContacts, type ContactKey } from '@/lib/contacts';
import { createSupabaseServer } from '@/lib/supabase/server';

export const LETTERHEAD_SRC = '/letterhead-a4-blank.webp';

const P: Record<ContactKey, ReactNode> = {
  whatsapp: <path d="M12 3a9 9 0 0 0-7.8 13.5L3 21l4.6-1.2A9 9 0 1 0 12 3Zm4.4 12.4c-.2.5-1.1 1-1.6 1-.4.1-.9.1-1.5-.1a12 12 0 0 1-5.4-4.8c-.4-.6-.7-1.3-.7-2 0-.7.4-1.3.6-1.5.2-.2.4-.3.6-.3h.4c.1 0 .3 0 .5.4l.7 1.6c.1.1.1.3 0 .4l-.3.5-.3.3c-.1.1-.2.3-.1.5.4.7 1 1.4 1.6 1.9.6.5 1.2.8 1.9 1.1.2.1.4 0 .5-.1l.6-.8c.2-.2.3-.2.5-.1l1.6.8c.2.1.4.2.4.3.1.1.1.6-.1 1Z" />,
  phone: <path d="M6.6 10.8a15 15 0 0 0 6.6 6.6l2.2-2.2c.3-.3.7-.4 1-.2 1.1.4 2.3.6 3.6.6.6 0 1 .4 1 1V20c0 .6-.4 1-1 1A17 17 0 0 1 3 4c0-.6.4-1 1-1h3.5c.6 0 1 .4 1 1 0 1.3.2 2.5.6 3.6.1.3 0 .7-.2 1l-2.3 2.2Z" />,
  email: <path d="M4 5h16a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2Zm0 2v.4l8 5 8-5V7H4Zm16 2.7-8 5-8-5V17h16V9.7Z" />,
  website: <path d="M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20Zm6.9 6h-3a15 15 0 0 0-1.3-3.9A8 8 0 0 1 18.9 8ZM12 4c.8 1.1 1.5 2.5 1.9 4h-3.8c.4-1.5 1.1-2.9 1.9-4ZM4.3 14a8 8 0 0 1 0-4h3.4a16 16 0 0 0 0 4H4.3Zm.8 2h3a15 15 0 0 0 1.3 3.9A8 8 0 0 1 5.1 16Zm3-8h-3a8 8 0 0 1 4.3-3.9C8.9 5.3 8.4 6.6 8.1 8ZM12 20c-.8-1.1-1.5-2.5-1.9-4h3.8c-.4 1.5-1.1 2.9-1.9 4Zm2.3-6H9.7a14 14 0 0 1 0-4h4.6a14 14 0 0 1 0 4Zm.3 5.9c.6-1.2 1-2.5 1.3-3.9h3a8 8 0 0 1-4.3 3.9Zm1.7-5.9a16 16 0 0 0 0-4h3.4a8 8 0 0 1 0 4h-3.4Z" />,
  address: <path d="M12 2a7 7 0 0 0-7 7c0 5.2 7 13 7 13s7-7.8 7-13a7 7 0 0 0-7-7Zm0 9.5A2.5 2.5 0 1 1 12 6.5a2.5 2.5 0 0 1 0 5Z" />,
  facebook: <path d="M14 9V7c0-.6.4-1 1-1h2V2h-3a4 4 0 0 0-4 4v3H8v4h2v9h4v-9h3l1-4h-4Z" />,
  youtube: <path d="M22 8.2c-.2-1.6-1-2.7-2.6-2.9C16.8 5 12 5 12 5s-4.8 0-7.4.3C3 5.5 2.2 6.6 2 8.2a33 33 0 0 0 0 7.6c.2 1.6 1 2.7 2.6 2.9C7.2 19 12 19 12 19s4.8 0 7.4-.3c1.6-.2 2.4-1.3 2.6-2.9a33 33 0 0 0 0-7.6ZM10 15V9l5.2 3L10 15Z" />,
  telegram: <path d="M21.5 3.6 2.9 10.8c-1.3.5-1.3 1.2-.2 1.5l4.8 1.5 1.8 5.6c.2.6.4.8.8.8.4 0 .6-.2.9-.5l2.3-2.2 4.7 3.5c.9.5 1.5.2 1.7-.8l3.1-14.7c.3-1.3-.5-1.9-1.3-1.5ZM8.9 13.3l9.3-5.9c.5-.3.8-.1.4.2l-7.8 7-.3 3.5-1.6-4.8Z" />,
  instagram: <path d="M8 3h8a5 5 0 0 1 5 5v8a5 5 0 0 1-5 5H8a5 5 0 0 1-5-5V8a5 5 0 0 1 5-5Zm0 2a3 3 0 0 0-3 3v8a3 3 0 0 0 3 3h8a3 3 0 0 0 3-3V8a3 3 0 0 0-3-3H8Zm4 3.5a3.5 3.5 0 1 1 0 7 3.5 3.5 0 0 1 0-7Zm0 2a1.5 1.5 0 1 0 0 3 1.5 1.5 0 0 0 0-3ZM17 6.5a1 1 0 1 1 0 2 1 1 0 0 1 0-2Z" />,
};

export async function getAcademyContacts(): Promise<AcademyContacts | null> {
  const supabase = await createSupabaseServer();
  const { data } = await supabase.rpc('get_academy_contacts');
  return (data as AcademyContacts | null) ?? null;
}

/** سطر الاتصال أسفل الصفحة (تحت الخط الذهبي في الورق)، مطلق داخل .page بعرض A4 */
export function LetterheadFooter({ contacts }: { contacts: AcademyContacts | null }) {
  const items = footerItems(contacts);
  if (!items.length) return null;
  return (
    <div className="absolute inset-x-[10mm] flex items-center justify-center gap-2 text-navy" style={{ top: '280mm', height: '10mm' }} dir="rtl">
      {items.map((it, i) => (
        <span key={it.key} className="flex items-center gap-1.5">
          {i > 0 ? <span className="mx-1.5 h-[5mm] w-px bg-navy" aria-hidden="true" /> : null}
          <span className="flex h-[6.5mm] w-[6.5mm] items-center justify-center rounded-full bg-gold-gradient">
            <svg viewBox="0 0 24 24" className="h-[3.8mm] w-[3.8mm] fill-white" aria-hidden="true">{P[it.key]}</svg>
          </span>
          <span className="text-[10.5px] font-bold" dir={it.ltr ? 'ltr' : 'rtl'}>{it.value}</span>
        </span>
      ))}
    </div>
  );
}
