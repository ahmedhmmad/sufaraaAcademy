import Link from 'next/link';
import { QuranMapForm } from './QuranMapForm';
import { CirclesOpenForm } from './CirclesOpenForm';
import { BackdateWindowForm } from './BackdateWindowForm';
import { Icon } from '@/components/icons';
import { Notice } from '@/components/ui';
import { ListHeader } from '@/components/ListKit';
import { can, centersWith, screenHidden } from '@/lib/me';
import { settingsTools } from '@/lib/settings-tools';
import { requireSession } from '@/lib/server/session';
import { getTemplate } from '@/lib/server/template';
import { TemplateForm } from './TemplateForm';
import { Panel } from './Panel';
import { pickTab, settingsTabs } from '@/lib/settings-tabs';
import { ContactsForm } from './ContactsForm';
import { LetterFontForm } from './LetterFontForm';
import { GuardianMonthlyAutoForm, GuardianWaForm, type GuardianWaSettings } from './GuardianWaForm';
import { HifzProgramsForm, type HifzProgram } from './HifzProgramsForm';
import { AiSettingsForm, type AiSettings } from './AiSettingsForm';
import type { AcademyContacts } from '@/lib/contacts';

interface Policy {
  mfa_enforced: boolean;
  mfa_mode: string;
}

type Tile = { href: string; title: string; text: string; icon: keyof typeof Icon; show: boolean };

function TileGrid({ tiles }: { tiles: Omit<Tile, 'show'>[] }) {
  return (
    <ul className="grid gap-4 md:grid-cols-2 xl:grid-cols-3">
      {tiles.map((t) => (
        <li key={t.href}>
          <Link href={t.href} className="group flex h-full gap-4 rounded-2xl border border-line bg-white p-5 shadow-card transition hover:border-gold hover:shadow-hover">
            <span className="flex h-11 w-11 shrink-0 items-center justify-center rounded-xl bg-navy-50 text-navy group-hover:bg-gold-soft group-hover:text-gold-700">{Icon[t.icon]('h-5 w-5')}</span>
            <span className="min-w-0">
              <span className="block text-base font-extrabold text-navy group-hover:underline">{t.title}</span>
              <span className="mt-1 block text-sm leading-6 text-ink-muted">{t.text}</span>
            </span>
          </Link>
        </li>
      ))}
    </ul>
  );
}

/**
 * الإعدادات (إعادة هيكلة بطلب المالك، spec/32): مركز واحد لكل ما يُضبط في النظام، وكان متفرقاً في صفحاته:
 * بطاقة لكل إعداد بوصف ما يفعله ورابطه، ثم القالب والأمان.
 */
export default async function SettingsPage({ searchParams }: { searchParams: Promise<{ tab?: string }> }) {
  const { supabase, me } = await requireSession();
  const tools = settingsTools(me, me.global_roles.length > 0 || me.memberships.length > 0);
  const manages = can(me, 'settings.manage') && !screenHidden(me, 'settings');
  const tabs = settingsTabs(tools.length > 0, manages);
  const tab = pickTab(tabs, (await searchParams).tab);

  const tiles: Record<'education' | 'print' | 'comms' | 'admin', Tile[]> = {
    education: [
      { href: '/centers', title: 'المراكز', text: 'إضافة مركز، وبلده وعملته، ومشرفه، وسماح المشرف بإضافة المعلمين والطلاب', icon: 'structure', show: can(me, 'centers.manage') },
      { href: '/programs', title: 'برامج الأكاديمية', text: 'برامج حلقات التحفيظ والدورات، والسماح لكل مركز بتنفيذها، وإسناد معلميها', icon: 'book', show: centersWith(me, 'circles.manage') === 'all' },
      { href: '/evaluation-templates', title: 'قوالب التقييم', text: 'معايير الاختبارات وأوزانها ودرجة النجاح وخصم الأخطاء والتنبيهات', icon: 'exams', show: can(me, 'evaluation_templates.manage') },
    ],
    print: [
      { href: '/certificates/settings', title: 'الشهادات', text: 'قوالب الشهادات وأنواعها، والموقّعون وصور توقيعاتهم', icon: 'star', show: can(me, 'certificates.approve') },
    ],
    comms: [
      // D231: مزامنة مدرسة الركيزة عبر واجهة تصديرها (المفتاح، وربط الشعب والمحفّظين والطلاب، وسجل التشغيلات)
      { href: '/settings/rakeeza', title: 'التكامل مع الركيزة', text: 'مفتاح واجهة الركيزة، والمزامنة اليومية للشعب والمحفّظين والطلاب والحضور، وربط ما يحتاج قراراً', icon: 'import', show: can(me, 'settings.rakeeza') },
      { href: '/settings/mobile', title: 'تطبيق الجوال', text: 'صحة التطبيق على أجهزة المعلمين، وإدارة التحديثات', icon: 'today', show: true },
    ],
    admin: [
      { href: '/settings/workflows', title: 'مسارات الاعتماد', text: 'من يعتمد الطلبيات وبأي ترتيب، ومدة كل خطوة قبل التذكير، وأنواع الطلبيات', icon: 'clipboard', show: true },
      { href: '/settings/data-quality', title: 'جودة البيانات ونقطة الانطلاق', text: 'ما يحتاج إكمالاً قبل يناير: حلقات بلا جدول أو معلم، وطلاب بلا موضع، وتقارير فيها أخطاء، وتطبيق نقطة الانطلاق', icon: 'clipboard', show: true },
      // D196: لمدير النظام وحده (لا تُمنح من شاشة الصلاحيات)
      { href: '/settings/purge', title: 'حذف البيانات بين تاريخين', text: 'حذف نهائي لما أُدخل في مدة تختارها: حضور الطلاب أو المعلمين، أو أعمال التسميع، أو سجلات التسجيل، بعد معاينة ونسخة Excel', icon: 'alert', show: me.global_roles.includes('admin') },
    ],
  };

  return (
    <div className="space-y-6">
      <ListHeader title="الإعدادات" subtitle={manages ? 'اختر القسم، ثم الإعداد الذي تريد ضبطه' : 'أدوات النظام المتاحة لك'} />
      {tab === null ? <Notice kind="error">إعدادات النظام للإدارة (المدير والمشرف العام والسكرتير).</Notice> : null}
      {tabs.length > 1 ? (
        <nav className="flex flex-wrap gap-2 border-b border-line pb-3" aria-label="أقسام الإعدادات">
          {tabs.map((t) => (
            <Link
              key={t.key}
              href={`/settings?tab=${t.key}`}
              aria-current={t.key === tab ? 'page' : undefined}
              className={`inline-flex h-10 items-center rounded-xl px-4 text-sm font-bold ${t.key === tab ? 'bg-navy text-white' : 'border border-line bg-white text-navy hover:bg-navy-50'}`}
            >
              {t.label}
            </Link>
          ))}
        </nav>
      ) : null}
      {tab === 'tools' ? <TileGrid tiles={tools} /> : null}
      {tab && tab !== 'tools' ? <TileGrid tiles={tiles[tab].filter((t) => t.show)} /> : null}
      {tab === 'education' ? <EducationPanels supabase={supabase} admin={me.global_roles.includes('admin')} /> : null}
      {tab === 'print' ? <PrintPanels supabase={supabase} /> : null}
      {tab === 'comms' ? <CommsPanels supabase={supabase} ai={can(me, 'settings.ai')} /> : null}
      {tab === 'admin' ? <SecurityPanel supabase={supabase} /> : null}
    </div>
  );
}

type Db = Awaited<ReturnType<typeof requireSession>>['supabase'];

async function EducationPanels({ supabase, admin }: { supabase: Db; admin: boolean }) {
  const [programs, backdate, open, quran] = await Promise.all([
    supabase.from('hifz_programs').select('code, name, measure, book_title, book_pages, active, has_exam, exam_pass_mark, exam_template_id, exam_template:evaluation_templates!hifz_programs_exam_template_id_fkey(criteria, grade_bands)').is('course_program_id', null).order('position'),
    admin ? supabase.rpc('backdate_window_settings') : null,
    supabase.rpc('circles_open_settings'),
    supabase.rpc('quran_map_settings'),
  ]);
  const list = (programs.data as HifzProgram[] | null) ?? [];
  const days = (backdate?.data as { days?: number } | null)?.days ?? 7;
  const isOpen = (open.data as { open?: boolean } | null)?.open !== false;
  const style = (quran.data as { previous_style?: string } | null)?.previous_style === 'confirmed' ? 'confirmed' : 'distinct';
  return (
    <div className="space-y-3">
      <Panel title="برامج التحفيظ" text="البرامج التي يُسجَّل فيها طالب حلقة التحفيظ (تحفيظ، قراءة عربية، تثبيت…)، وطريقة قياس كل برنامج" value={`${list.filter((p) => p.active).length} مفعّلة`}>
        <HifzProgramsForm programs={list} />
      </Panel>
      {admin ? (
        <Panel title="مهلة التسجيل لأيام سابقة" text="رقم واحد للأكاديمية كلها، لمدير النظام وحده" value={`الأيام: ${days}`}>
          <BackdateWindowForm initial={days} />
        </Panel>
      ) : null}
      <Panel title="فتح الحلقات بلا جدول" text="مؤقت لبدء العمل: الرصد في أي يوم وإن لم يُضبط جدول الحلقة" value={isOpen ? 'مفعّل' : 'متوقف'}>
        <CirclesOpenForm initial={isOpen} />
      </Panel>
      <Panel title="خريطة المصحف" text="ألوان المحفوظ سابقاً والمستورد من التقارير مقابل ما سُجّل في النظام">
        <QuranMapForm initial={style} />
      </Panel>
    </div>
  );
}

async function PrintPanels({ supabase }: { supabase: Db }) {
  const [contacts, fonts, template] = await Promise.all([supabase.rpc('get_academy_contacts'), supabase.rpc('letter_font_names'), getTemplate()]);
  const c = (contacts.data as AcademyContacts | null) ?? { fields: {}, show: [] };
  return (
    <div className="space-y-3">
      <Panel title="وسائل اتصال الأكاديمية" text="تظهر المعلَّمة منها أسفل الورق الرسمي في كل المطبوعات" value={`الظاهرة: ${c.show.length}`}>
        <ContactsForm initial={c} />
      </Panel>
      <Panel title="خط الكتب الرسمية" text="الخط الذي تُطبع به الكتب والتعاميم الصادرة">
        <LetterFontForm names={(fonts.data as { regular: string | null; bold: string | null } | null) ?? { regular: null, bold: null }} />
      </Panel>
      <Panel title="قالب التصميم" text="يغيّر الشكل فقط؛ العمل والصلاحيات والبيانات كما هي، ويسري على الجميع فوراً" value={template === 'figma' ? 'Figma' : 'الكلاسيكي'}>
        <TemplateForm current={template} />
      </Panel>
    </div>
  );
}

async function CommsPanels({ supabase, ai }: { supabase: Db; ai: boolean }) {
  const [wa, monthly, aiRes] = await Promise.all([
    supabase.rpc('guardian_wa_settings'),
    supabase.rpc('guardian_monthly_auto_settings'),
    ai ? supabase.rpc('get_ai_settings') : null,
  ]);
  const guardian = (wa.data as GuardianWaSettings | null) ?? { enabled: true, delay_minutes: 30, batch_max: 40 };
  const settings = (aiRes?.data as AiSettings | null) ?? { enabled: false, model: 'meta-llama/llama-3.3-70b-instruct:free', fallback_model: null, monthly_limit: 500, has_key: false, key_last4: null, key_set_at: null, key_set_by: null, used_this_month: 0 };
  return (
    <div className="space-y-3">
      <Panel title="ملخص ولي الأمر بواتساب" text="رسالة واحدة لكل طالب بعد الحفظ بالمدة المحددة، والملخص الشهري التلقائي" value={guardian.enabled ? 'مفعّل' : 'متوقف'}>
        <GuardianWaForm initial={guardian} />
        <div className="mt-4">
          <GuardianMonthlyAutoForm initial={(monthly.data as { enabled?: boolean } | null)?.enabled !== false} />
        </div>
      </Panel>
      {ai ? (
        <Panel title="الذكاء الاصطناعي (OpenRouter)" text="لقراءة الخلايا غير المفهومة في تقارير المعلمين المرفوعة؛ المفتاح يُحفظ مشفّراً ولا يُعرض" value={settings.enabled ? 'مفعّل' : 'متوقف'}>
          <AiSettingsForm initial={settings} />
        </Panel>
      ) : null}
    </div>
  );
}

async function SecurityPanel({ supabase }: { supabase: Db }) {
  const { data, error } = await supabase.rpc('get_security_policy');
  if (error) throw new Error(error.message);
  const policy = data as Policy;
  return (
    <Panel title="المصادقة الثنائية" text="تحقق إضافي عند الدخول" value={policy.mfa_enforced ? 'إلزامية' : 'اختيارية'}>
      <p className="text-sm leading-7 text-ink-muted">
        اختيارية (D77): يفعّلها كل مستخدم لحسابه أو يعطّلها من{' '}
        <Link href="/security" className="font-bold text-navy underline">أمان الحساب</Link>، ولا يتوقف عليها الدخول ولا الصلاحيات. من فقد جهاز المصادقة يُعاد تعيينه من ملفه.
      </p>
    </Panel>
  );
}
