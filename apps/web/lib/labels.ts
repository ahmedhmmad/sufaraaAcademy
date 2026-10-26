// تسميات عربية مشتركة لواجهة الإدارة
export const STUDENT_STATUS: Record<string, { label: string; tone: 'green' | 'gold' | 'gray' | 'navy' }> = {
  active: { label: 'نشط', tone: 'green' },
  suspended: { label: 'موقوف', tone: 'gold' },
  left: { label: 'غادر', tone: 'gray' },
  graduated: { label: 'متخرج', tone: 'navy' },
};

export const GUARDIAN_RELATION: Record<string, string> = { father: 'الأب', mother: 'الأم', other: 'ولي أمر' };
export const GENDER: Record<string, string> = { m: 'ذكر', f: 'أنثى' };
