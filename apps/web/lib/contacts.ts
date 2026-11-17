// وسائل اتصال الأكاديمية (D116): أسماء الحقول وتسمياتها وترتيبها في ذيل المطبوعات.
export const CONTACT_FIELDS = [
  { key: 'whatsapp', label: 'الواتساب', ltr: true },
  { key: 'phone', label: 'الهاتف', ltr: true },
  { key: 'email', label: 'البريد', ltr: true },
  { key: 'website', label: 'الموقع', ltr: true },
  { key: 'address', label: 'العنوان', ltr: false },
  { key: 'facebook', label: 'فيسبوك', ltr: true },
  { key: 'youtube', label: 'يوتيوب', ltr: true },
  { key: 'telegram', label: 'تيليجرام', ltr: true },
  { key: 'instagram', label: 'إنستغرام', ltr: true },
] as const;

export type ContactKey = (typeof CONTACT_FIELDS)[number]['key'];
export interface AcademyContacts {
  fields: Partial<Record<ContactKey, string | null>>;
  show: ContactKey[];
}

/** ما يظهر في الذيل بالترتيب المعتمد، والجوال بصيغة 00 (لا ينقلب في سطر عربي) */
export function footerItems(c: AcademyContacts | null | undefined): { key: ContactKey; value: string; ltr: boolean }[] {
  if (!c) return [];
  return CONTACT_FIELDS.filter((f) => c.show?.includes(f.key) && c.fields?.[f.key])
    .map((f) => {
      let v = String(c.fields[f.key]).trim();
      if ((f.key === 'whatsapp' || f.key === 'phone') && v.startsWith('+')) v = `00${v.slice(1).replace(/\D/g, '')}`;
      return { key: f.key, value: v, ltr: f.ltr };
    });
}
