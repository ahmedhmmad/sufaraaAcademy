export type CourseOffer = {
  description_ar: string;
  outline_ar: string;
  title_en: string;
  description_en: string;
  outline_en: string;
  language: 'ar' | 'en' | 'both';
  mode: 'live' | 'self' | 'mixed';
  pricing: 'free' | 'monthly';
  amount: number | null;
  currency: string | null;
};

export type CatalogCourse = CourseOffer & { code: string; title: string };
export const courseCode = /^C[0-9]{2,3}$/;

export function coursePrice(offer: CourseOffer, english: boolean) {
  if (offer.pricing === 'free' || offer.amount === null || !offer.currency) return english ? 'Free' : 'مجانية';
  const price = new Intl.NumberFormat(english ? 'en' : 'ar', { style: 'currency', currency: offer.currency }).format(offer.amount);
  return english ? `${price} per month` : `${price} شهريًا`;
}

export function coursePresentation(offer: CatalogCourse, english: boolean) {
  const translated = english && Boolean(offer.title_en && offer.description_en && offer.outline_en);
  return {
    title: translated ? offer.title_en : offer.title,
    description: translated ? offer.description_en : offer.description_ar,
    outline: translated ? offer.outline_en : offer.outline_ar,
    lang: translated ? 'en' : 'ar',
    direction: translated ? 'ltr' : 'rtl',
  } as const;
}
