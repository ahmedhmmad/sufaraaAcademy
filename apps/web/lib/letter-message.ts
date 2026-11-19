// رسالة الحث على الاطلاع (D131/D133): نصها واحد في زر واتساب اليدوي والإرسال الآلي عبر SendWhats.

export const LETTER_KIND_AR: Record<string, string> = { circular: 'تعميم', letter: 'كتاب', minutes: 'محضر اجتماع' };

export interface LetterMessageInput {
  id: string;
  kind: string;
  title: string;
  subject: string | null;
  ref_number: string | null;
}

export function siteBase(): string {
  return (process.env.NEXT_PUBLIC_SITE_URL || 'https://app.sufaraaalquran.com').replace(/\/+$/, '');
}

/** قالب فيه {name} يُستبدل باسم المستلم (باللقب) */
export function letterMessageTemplate(l: LetterMessageInput, base = siteBase()): string {
  const kind = LETTER_KIND_AR[l.kind] ?? 'كتاب';
  const link = `${base.replace(/\/+$/, '')}/correspondence/read/${l.id}`;
  return `السلام عليكم ورحمة الله {name}،\nصدر ${kind} رقم ${l.ref_number ?? ''} بعنوان «${l.title}»${l.subject ? ` ${l.subject}` : ''}.\nيُرجى الدخول إلى موقع الأكاديمية للاطلاع عليه والإقرار بالاطلاع:\n${link}`;
}

export function fillName(template: string, name: string): string {
  return template.replace('{name}', name);
}
