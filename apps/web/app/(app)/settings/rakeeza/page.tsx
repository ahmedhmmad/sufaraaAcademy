// التكامل مع الركيزة (D231، spec/93 §3): «مزامنة الآن» وسجل التشغيلات لمن يملك sync.rakeeza (المدير والمشرف العام ومدير الأكاديمية
// ومشرف مركز الركيزة)، والإعداد والجدولة والربط والتعارضات لمن يملك settings.rakeeza (المدير، وتُمنح لغيره منحةً فردية).
import Link from 'next/link';
import { Notice } from '@/components/ui';
import { ListHeader } from '@/components/ListKit';
import { Section } from '@/components/PageKit';
import { can } from '@/lib/me';
import { requireSession } from '@/lib/server/session';
import { DOW_LABELS } from './labels';
import { RakeezaConflicts, type Conflict } from './RakeezaConflicts';
import { RakeezaSyncOptions, type SyncOptions } from './RakeezaSyncOptions';
import { RakeezaLinks, type LinkList, type SectionPrograms } from './RakeezaLinks';
import { RakeezaRuns, type Run } from './RakeezaRuns';
import { RakeezaSettingsForm, type RakeezaSettings } from './RakeezaSettingsForm';
import { RakeezaSyncPanel } from './RakeezaSyncPanel';

type SyncStatus = {
  can_manage: boolean;
  configured: boolean;
  running: boolean;
  center_name: string | null;
  schedule: RakeezaSettings['schedule'];
  enabled: boolean;
};

const FREQ = { daily: 'يومياً', weekly: 'أسبوعياً', monthly: 'شهرياً' } as const;

export default async function RakeezaPage() {
  const { supabase, me } = await requireSession();
  const manage = can(me, 'settings.rakeeza');
  const status = manage || can(me, 'sync.rakeeza') ? await supabase.rpc('rakeeza_sync_status') : null;
  if (!status || status.error) {
    return (
      <div className="space-y-5">
        <ListHeader title="التكامل مع الركيزة" subtitle="مزامنة مدرسة الركيزة" />
        <Notice kind="error">مزامنة الركيزة لمن يملك صلاحية «مزامنة الركيزة» (المدير والمشرف العام ومدير الأكاديمية ومشرف مركز الركيزة).</Notice>
      </div>
    );
  }
  const st = status.data as SyncStatus;
  const runs = await supabase.rpc('rakeeza_runs_list');
  const sc = st.schedule;
  const when = sc.freq === 'weekly' ? ` (${DOW_LABELS[sc.dow]})` : sc.freq === 'monthly' ? ` (يوم ${sc.dom})` : '';
  const scheduleText = st.enabled ? `${FREQ[sc.freq]}${when} الساعة ${String(sc.hour).padStart(2, '0')}:00 بتوقيت القاهرة` : 'المزامنة المجدولة موقوفة';

  const header = (
    <ListHeader
      title="التكامل مع الركيزة"
      subtitle={`مزامنة باتجاه واحد من نظام مدرسة الركيزة${st.center_name ? ` إلى «${st.center_name}»` : ''}: الشعب، والمحفّظون، والطلاب وتسجيلاتهم، والحضور`}
      action={manage ? <Link href="/settings" className="text-sm font-bold text-navy underline">الإعدادات</Link> : undefined}
    />
  );
  const syncSection = (
    <Section title="المزامنة" subtitle={scheduleText}>
      <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
        <RakeezaSyncPanel ready={st.configured} running={st.running} />
      </div>
    </Section>
  );
  const runsSection = (
    <Section title="سجل التشغيلات" subtitle="آخر 20 تشغيلاً بأعدادها وأخطائها">
      <RakeezaRuns runs={(runs.data ?? []) as Run[]} />
    </Section>
  );

  if (!manage) {
    return (
      <div className="space-y-6">
        {header}
        {syncSection}
        {runsSection}
      </div>
    );
  }

  const [settings, conflicts, sections, teachers, students, centers, sectionPrograms, syncOptions] = await Promise.all([
    supabase.rpc('get_rakeeza_settings'),
    supabase.rpc('rakeeza_conflicts_list'),
    supabase.rpc('rakeeza_links_list', { p_kind: 'section' }),
    supabase.rpc('rakeeza_links_list', { p_kind: 'teacher' }),
    supabase.rpc('rakeeza_links_list', { p_kind: 'student' }),
    supabase.from('centers').select('id, name').order('name'),
    supabase.rpc('rakeeza_section_programs'),
    supabase.rpc('rakeeza_sync_options'),
  ]);
  if (settings.error) throw new Error(settings.error.message);
  const s = settings.data as RakeezaSettings;
  const pending = s.pending ?? {};
  const conflictItems = (conflicts.data ?? []) as Conflict[];

  return (
    <div className="space-y-6">
      {header}

      {syncSection}

      <Section
        title={`التعارضات${conflictItems.length ? ` (${conflictItems.length})` : ''}`}
        subtitle="حقل عُدِّل في سفراء ثم تغيّر في الركيزة: قيمة سفراء باقية حتى تختار. وأول مزامنة لطالب قائم تعرض هنا كل ما يختلف عن الركيزة"
      >
        <RakeezaConflicts items={conflictItems} />
      </Section>

      <Section title="خيارات المزامنة" subtitle="أجزاء المزامنة المجدولة، وكيف يُحدَّث كل حقل شخصي من ملف الطالب في الركيزة">
        <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
          <RakeezaSyncOptions initial={(syncOptions.data ?? null) as SyncOptions | null} />
        </div>
      </Section>

      <Section title="الاتصال والجدولة" subtitle="المفتاح يُحفظ مشفّراً ولا يُعرض؛ والمزامنة المجدولة يومية أو أسبوعية أو شهرية، و«مزامنة الآن» في أي وقت">
        <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
          <RakeezaSettingsForm initial={s} centers={(centers.data ?? []) as { id: string; name: string }[]} />
        </div>
      </Section>

      <Section title="ربط الشعب" subtitle="لكل شعبة نوع تختاره: «حلقة تحفيظ» تُنشأ تلقائياً ويُدار محفّظها وأيامها، و«دورة» تُطابَق بالاسم أو تُنشأ بلا معلم. الافتراضي من برنامجها: التحفيظ حلقات، والقراءة العربية دورات">
        <RakeezaLinks kind="section" list={(sections.data ?? { items: [], options: [] }) as LinkList} pending={pending.section ?? 0} programs={(sectionPrograms.data ?? null) as SectionPrograms | null} />
      </Section>

      <Section title="ربط المحفّظين" subtitle="بالجوال آلياً؛ وغير المطابَق يُختار له موظف (يُضاف معلماً في المركز ومحفّظاً لحلقته)">
        <RakeezaLinks kind="teacher" list={(teachers.data ?? { items: [], options: [] }) as LinkList} pending={pending.teacher ?? 0} />
      </Section>

      <Section title="طلاب للمراجعة" subtitle="من يشبه طالباً قائماً بالاسم أو الجوال، أو بلا هوية صالحة: اربطه، أو أنشئه جديداً، أو تخطَّه. قرارك يُطبَّق في المزامنة التالية">
        <RakeezaLinks kind="student" list={(students.data ?? { items: [], options: [] }) as LinkList} pending={pending.student ?? 0} />
      </Section>

      {runsSection}
    </div>
  );
}
