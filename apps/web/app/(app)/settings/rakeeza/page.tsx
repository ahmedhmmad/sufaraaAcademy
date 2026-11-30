// التكامل مع الركيزة (D230، spec/93 §2): مفتاح واجهة التصدير، والمزامنة (يومياً وبزر)، وربط ما يحتاج قراراً، وسجل التشغيلات.
// الصفحة والإجراءات بصلاحية settings.rakeeza (للمدير، وتُمنح لغيره منحةً فردية).
import Link from 'next/link';
import { Notice } from '@/components/ui';
import { ListHeader } from '@/components/ListKit';
import { Section } from '@/components/PageKit';
import { can } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { RakeezaLinks, type LinkList } from './RakeezaLinks';
import { RakeezaRuns, type Run } from './RakeezaRuns';
import { RakeezaSettingsForm, type RakeezaSettings } from './RakeezaSettingsForm';

export default async function RakeezaPage() {
  const { supabase, me } = await requireSession();
  if (!can(me, 'settings.rakeeza')) {
    return (
      <div className="space-y-5">
        <ListHeader title="التكامل مع الركيزة" subtitle="مزامنة مدرسة الركيزة" />
        <Notice kind="error">التكامل مع الركيزة للمدير (صلاحية «التكامل مع الركيزة»).</Notice>
      </div>
    );
  }
  const [settings, runs, sections, teachers, students, centers] = await Promise.all([
    supabase.rpc('get_rakeeza_settings'),
    supabase.rpc('rakeeza_runs_list'),
    supabase.rpc('rakeeza_links_list', { p_kind: 'section' }),
    supabase.rpc('rakeeza_links_list', { p_kind: 'teacher' }),
    supabase.rpc('rakeeza_links_list', { p_kind: 'student' }),
    supabase.from('centers').select('id, name').order('name'),
  ]);
  if (settings.error) throw new Error(settings.error.message);
  const s = settings.data as RakeezaSettings;
  const pending = s.pending ?? {};

  return (
    <div className="space-y-6">
      <ListHeader
        title="التكامل مع الركيزة"
        subtitle="مزامنة باتجاه واحد من نظام مدرسة الركيزة: الشعب، والمحفّظون، والطلاب وتسجيلاتهم، والحضور"
        action={<Link href="/settings" className="text-sm font-bold text-navy underline">الإعدادات</Link>}
      />

      <Section title="الاتصال والمزامنة" subtitle="المفتاح يُحفظ مشفّراً ولا يُعرض؛ والمزامنة يومية الساعة 21:00 بتوقيت القاهرة، وبزر «مزامنة الآن»">
        <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
          <RakeezaSettingsForm initial={s} centers={(centers.data ?? []) as { id: string; name: string }[]} />
        </div>
      </Section>

      <Section title="ربط الشعب" subtitle="«قراءة عربية» ← دورة في المركز، و«تحفيظ القرآن الكريم» ← حلقة تحفيظ تُنشأ تلقائياً لكل شعبة">
        <RakeezaLinks kind="section" list={(sections.data ?? { items: [], options: [] }) as LinkList} pending={pending.section ?? 0} />
      </Section>

      <Section title="ربط المحفّظين" subtitle="بالجوال آلياً؛ وغير المطابَق يُختار له موظف (يُضاف معلماً في المركز ومحفّظاً لحلقة شعبته)">
        <RakeezaLinks kind="teacher" list={(teachers.data ?? { items: [], options: [] }) as LinkList} pending={pending.teacher ?? 0} />
      </Section>

      <Section title="طلاب للمراجعة" subtitle="من يشبه طالباً قائماً بالاسم أو الجوال، أو بلا هوية صالحة: اربطه، أو أنشئه جديداً، أو تخطَّه. قرارك يُطبَّق في المزامنة التالية">
        <RakeezaLinks kind="student" list={(students.data ?? { items: [], options: [] }) as LinkList} pending={pending.student ?? 0} />
      </Section>

      <Section title="سجل التشغيلات" subtitle="آخر 20 تشغيلاً بأعدادها وأخطائها">
        <RakeezaRuns runs={(runs.data ?? []) as Run[]} />
      </Section>
    </div>
  );
}
