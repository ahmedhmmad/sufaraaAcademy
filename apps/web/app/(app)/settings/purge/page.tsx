// D196 (spec/83): حذف البيانات المدخلة بين تاريخين. لمدير النظام وحده (الدور العام admin)؛ لا تُمنح من شاشة الصلاحيات،
// والقاعدة ترفض غيره. معاينة ← نسخة Excel تُحفظ وتُنزَّل ← كلمة المرور وعبارة التأكيد ← حذف نهائي مع قيد تدقيق.
import { notFound } from 'next/navigation';
import { Notice } from '@/components/ui';
import { ListHeader } from '@/components/ListKit';
import { requireSession } from '@/lib/server/session';
import { PurgePanel } from './PurgePanel';

export default async function PurgePage() {
  const { supabase, me } = await requireSession();
  if (!me?.global_roles.includes('admin')) notFound();
  const [{ data: centers }, { data: circles }] = await Promise.all([
    supabase.from('centers').select('id, name').order('name'),
    supabase.from('circles').select('id, name, center_id, active').order('name'),
  ]);
  return (
    <div className="space-y-6">
      <ListHeader title="حذف البيانات بين تاريخين" subtitle="لمدير النظام وحده: يحذف نهائياً ما أُدخل في مدة تختارها من البنود التي تحددها، بعد معاينة ونسخة Excel محفوظة" />
      <Notice kind="info">
        لا يُحذف شيء من شهر عليه تقرير شهري معتمد (يُعرض مستثنى؛ ألغِ اعتماد التقرير أولاً إن أردت حذفه). المالية وسجل التدقيق وبيانات الطلاب الأساسية لا تُحذف من هنا. كل عملية تُسجَّل في سجل التدقيق بمنفّذها وتفاصيلها.
      </Notice>
      <PurgePanel
        centers={(centers as { id: string; name: string }[] | null) ?? []}
        circles={(circles as { id: string; name: string; center_id: string; active: boolean }[] | null) ?? []}
      />
    </div>
  );
}
