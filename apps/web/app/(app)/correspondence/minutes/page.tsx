import { CorrespondenceTabs, type CorrSp } from '../CorrespondenceTabs';

// محاضر الاجتماعات (spec/43): تُكتب وتُعتمد وتصدر PDF مختوماً كالكتب، وتُرسل للحاضرين؛ والأرشيف للمحاضر المرفوعة ملفات
export default async function MinutesPage({ searchParams }: { searchParams: Promise<CorrSp> }) {
  return (
    <CorrespondenceTabs
      group="minutes"
      basePath="/correspondence/minutes"
      title="محاضر الاجتماعات"
      subtitle="اكتب المحضر بحاضريه وجدول أعماله وقراراته، ليعتمده رئيس الاجتماع ومقرّره ويصدر PDF مختوماً ويُرسل للحاضرين"
      archive={{ title: 'محاضر الاجتماعات', categories: [{ value: 'minutes', label: 'محضر اجتماع' }] }}
      sp={await searchParams}
    />
  );
}
