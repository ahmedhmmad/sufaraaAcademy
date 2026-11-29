import { EntitySkeleton } from '@/components/PageSkeleton';

// يظهر فوراً عند الانتقال بين الحلقات والدورات (/courses يُعاد كتابته إلى هنا) حتى تصل البيانات (spec/89)
export default function CircleLoading() {
  return <EntitySkeleton label="جارٍ تحميل الحلقة…" />;
}
