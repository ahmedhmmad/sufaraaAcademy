// بلدان شائعة للمراكز: العملة والمنطقة الزمنية الافتراضيتان (قابلتان للتعديل). D7: العملة حسب بلد المركز.
export interface CountryDef {
  code: string;
  name: string;
  currency: string;
  timezone: string;
}

export const COUNTRIES: CountryDef[] = [
  { code: 'EG', name: 'مصر', currency: 'EGP', timezone: 'Africa/Cairo' },
  { code: 'SA', name: 'السعودية', currency: 'SAR', timezone: 'Asia/Riyadh' },
  { code: 'PS', name: 'فلسطين', currency: 'ILS', timezone: 'Asia/Gaza' },
  { code: 'JO', name: 'الأردن', currency: 'JOD', timezone: 'Asia/Amman' },
  { code: 'AE', name: 'الإمارات', currency: 'AED', timezone: 'Asia/Dubai' },
  { code: 'KW', name: 'الكويت', currency: 'KWD', timezone: 'Asia/Kuwait' },
  { code: 'QA', name: 'قطر', currency: 'QAR', timezone: 'Asia/Qatar' },
  { code: 'BH', name: 'البحرين', currency: 'BHD', timezone: 'Asia/Bahrain' },
  { code: 'OM', name: 'عُمان', currency: 'OMR', timezone: 'Asia/Muscat' },
  { code: 'SD', name: 'السودان', currency: 'SDG', timezone: 'Africa/Khartoum' },
  { code: 'LY', name: 'ليبيا', currency: 'LYD', timezone: 'Africa/Tripoli' },
  { code: 'DZ', name: 'الجزائر', currency: 'DZD', timezone: 'Africa/Algiers' },
  { code: 'MA', name: 'المغرب', currency: 'MAD', timezone: 'Africa/Casablanca' },
  { code: 'TN', name: 'تونس', currency: 'TND', timezone: 'Africa/Tunis' },
  { code: 'TR', name: 'تركيا', currency: 'TRY', timezone: 'Europe/Istanbul' },
];

export const countryName = (code: string) => COUNTRIES.find((c) => c.code === code)?.name ?? code;
