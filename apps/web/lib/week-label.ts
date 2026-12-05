// عنوان الأسبوع: خارج components/WeeklyAttendance.tsx (ملف 'use client') لأن صفحة اليوم (خادم) تستدعيه.
const fmt = (d: string) => new Date(`${d}T12:00:00Z`).toLocaleDateString('ar-EG', { day: 'numeric', month: 'long', timeZone: 'UTC' });
/** «من 1 ديسمبر إلى 7 ديسمبر» (لا شرطة: تنقلب في السطر العربي) */
export const weekLabel = (w: { start: string; end: string }) => `من ${fmt(w.start)} إلى ${fmt(w.end)}`;
