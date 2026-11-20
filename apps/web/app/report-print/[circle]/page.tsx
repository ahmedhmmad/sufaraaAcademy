import type { Metadata } from 'next';
import { getAcademyContacts } from '@/components/LetterheadFooter';
import { notFound } from 'next/navigation';
import { monthParam, type CircleExport } from '@/lib/reports/circle-export';
import { requireSession } from '@/lib/server/session';
import { UUID_RE } from '@/lib/uuid';
import { withMonthActivities } from '@/lib/server/month-activities';
import { CircleReportSheet } from './CircleReportSheet';

export const metadata: Metadata = { title: 'تقرير PDF' };

// نسخة PDF لتقرير الحلقة/الدورة الشهري (D80) على ورق الأكاديمية الرسمي (letterhead-a4.webp خلفية لكل صفحة A4).
// المحتوى بين ترويسة الورقة وتذييلها؛ ورأس الجدول وهامشا الصفحة يتكرران تلقائياً في الصفحات التالية.
// الحفظ PDF من نافذة الطباعة في المتصفح (نص حقيقي قابل للبحث، وعربية سليمة).
export default async function CircleReportPrint({
  params,
  searchParams,
}: {
  params: Promise<{ circle: string }>;
  searchParams: Promise<{ m?: string; auto?: string }>;
}) {
  const { circle } = await params;
  const sp = await searchParams;
  const period = monthParam(sp.m);
  if (!UUID_RE.test(circle) || !period) notFound();
  const { supabase } = await requireSession();
  const { data, error } = await supabase.rpc('get_circle_month_export', { p_circle: circle, p_period: period });
  if (error || !data) notFound();
  return <CircleReportSheet d={await withMonthActivities(supabase, data as CircleExport)} auto={sp.auto === '1'} contacts={await getAcademyContacts()} />;
}
