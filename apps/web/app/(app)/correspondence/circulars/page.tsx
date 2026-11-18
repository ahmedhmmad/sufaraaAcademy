import { CorrespondenceTabs, type CorrSp } from '../CorrespondenceTabs';

// التعاميم والكتب (D124، spec/43): الواردة، والصادرة، والمسودات والتوقيع، والملغاة، والأرشيف المرفوع
export default async function CircularsPage({ searchParams }: { searchParams: Promise<CorrSp> }) {
  return (
    <CorrespondenceTabs
      group="letters"
      basePath="/correspondence/circulars"
      title="التعاميم والكتب"
      subtitle="تُنشأ هنا وتصدر PDF مختوماً على ورق الأكاديمية برقم وتاريخ ورمز تحقق، وتُرسل للمشرفين والإدارة؛ والأرشيف للتعاميم والخطط المرفوعة ملفات"
      archive={{ title: 'التعاميم والخطط', categories: [{ value: 'circular', label: 'تعميم' }, { value: 'plan', label: 'خطة' }] }}
      sp={await searchParams}
    />
  );
}
