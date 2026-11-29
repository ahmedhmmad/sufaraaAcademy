import { PageSkeleton } from '@/components/PageSkeleton';

// هيكل التحميل العام لصفحات التطبيق (spec/89): القائمة الجانبية باقية، والمحتوى يُستبدل فور النقر
export default function AppLoading() {
  return <PageSkeleton label="جارٍ التحميل…" />;
}
