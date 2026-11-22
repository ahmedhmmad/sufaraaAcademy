// سطر التاريخ الميلادي والهجري (D124، D151). المدخل يوم المركز YYYY-MM-DD، فيُنسَّق بـUTC ولا يزيحه توقيت الخادم أو الجهاز.

function dayParts(iso: string, locale: string, options: Intl.DateTimeFormatOptions) {
  const parts = new Intl.DateTimeFormat(locale, { ...options, timeZone: 'UTC' }).formatToParts(new Date(`${iso.slice(0, 10)}T12:00:00Z`));
  return (type: Intl.DateTimeFormatPartTypes) => parts.find((p) => p.type === type)?.value ?? '';
}

/** التاريخ الهجري (أم القرى): 28 جمادى الأولى 1448هـ */
export function hijriLine(iso: string): string {
  const get = dayParts(iso, 'ar-SA-u-ca-islamic-umalqura-nu-latn', { day: 'numeric', month: 'long', year: 'numeric' });
  return `${get('day')} ${get('month')} ${get('year')}هـ`;
}

/** التاريخ الميلادي باليوم: الأحد، 22 نوفمبر 2026م */
export function gregorianDayLine(iso: string): string {
  const get = dayParts(iso, 'ar-EG-u-nu-latn', { weekday: 'long', day: 'numeric', month: 'long', year: 'numeric' });
  return `${get('weekday')}، ${get('day')} ${get('month')} ${get('year')}م`;
}
