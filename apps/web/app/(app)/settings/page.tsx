import Link from 'next/link';
import { QuranMapForm } from './QuranMapForm';
import { CirclesOpenForm } from './CirclesOpenForm';
import { BackdateWindowForm } from './BackdateWindowForm';
import { Icon } from '@/components/icons';
import { Badge, Notice } from '@/components/ui';
import { ListHeader } from '@/components/ListKit';
import { Section } from '@/components/PageKit';
import { can, centersWith, screenHidden } from '@/lib/me';
import { settingsTools } from '@/lib/settings-tools';
import { requireSession } from '@/lib/server/session';
import { getTemplate } from '@/lib/server/template';
import { TemplateForm } from './TemplateForm';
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

function TileGrid({ tiles }: { tiles: { href: string; title: string; text: string; icon: keyof typeof Icon }[] }) {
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
export default async function SettingsPage() {
  const { supabase, me } = await requireSession();
  const tools = settingsTools(me, me.global_roles.length > 0 || me.memberships.length > 0);
  const toolsSection = tools.length ? (
    <Section title="أدوات النظام">
      <TileGrid tiles={tools} />
    </Section>
  ) : null;
  if (!can(me, 'settings.manage') || screenHidden(me, 'settings')) {
    return (
      <div className="space-y-6">
        <ListHeader title="الإعدادات" subtitle="أدوات النظام المتاحة لك" />
        {toolsSection ?? <Notice kind="error">إعدادات النظام للإدارة (المدير والمشرف العام والسكرتير).</Notice>}
      </div>
    );
  }
  const { data, error } = await supabase.rpc('get_security_policy');
  if (error) throw new Error(error.message);
  const policy = data as Policy;
  const template = await getTemplate();
  const { data: contacts } = await supabase.rpc('get_academy_contacts');
  const { data: hifzPrograms } = await supabase.from('hifz_programs').select('code, name, measure, book_title, book_pages, active, has_exam, exam_pass_mark, exam_template_id, exam_template:evaluation_templates!hifz_programs_exam_template_id_fkey(criteria, grade_bands)').is('course_program_id', null).order('position');

  const tiles: { href: string; title: string; text: string; icon: keyof typeof Icon; show: boolean }[] = [
    { href: '/centers', title: 'المراكز', text: 'إضافة مركز، وبلده وعملته، ومشرفه، وسماح المشرف بإضافة المعلمين والطلاب', icon: 'structure', show: can(me, 'centers.manage') },
    { href: '/programs', title: 'برامج الأكاديمية', text: 'برامج حلقات التحفيظ والدورات، والسماح لكل مركز بتنفيذها، وإسناد معلميها', icon: 'book', show: centersWith(me, 'circles.manage') === 'all' },
    { href: '/settings/workflows', title: 'مسارات الاعتماد', text: 'من يعتمد الطلبيات وبأي ترتيب، ومدة كل خطوة قبل التذكير، وأنواع الطلبيات', icon: 'clipboard', show: true },
    { href: '/evaluation-templates', title: 'قوالب التقييم', text: 'معايير الاختبارات وأوزانها ودرجة النجاح وخصم الأخطاء والتنبيهات', icon: 'exams', show: can(me, 'evaluation_templates.manage') },
    { href: '/certificates/settings', title: 'الشهادات', text: 'قوالب الشهادات وأنواعها، والموقّعون وصور توقيعاتهم', icon: 'star', show: can(me, 'certificates.approve') },
    { href: '/settings/data-quality', title: 'جودة البيانات ونقطة الانطلاق', text: 'ما يحتاج إكمالاً قبل يناير: حلقات بلا جدول أو معلم، وطلاب بلا موضع، وتقارير فيها أخطاء، وتطبيق نقطة الانطلاق', icon: 'clipboard', show: true },
    // D196: لمدير النظام وحده (لا تُمنح من شاشة الصلاحيات)
    { href: '/settings/purge', title: 'حذف البيانات بين تاريخين', text: 'حذف نهائي لما أُدخل في مدة تختارها: حضور الطلاب أو المعلمين، أو أعمال التسميع، أو سجلات التسجيل، بعد معاينة ونسخة Excel', icon: 'alert', show: me.global_roles.includes('admin') },
    // D231: مزامنة مدرسة الركيزة عبر واجهة تصديرها (المفتاح، وربط الشعب والمحفّظين والطلاب، وسجل التشغيلات)
    { href: '/settings/rakeeza', title: 'التكامل مع الركيزة', text: 'مفتاح واجهة الركيزة، والمزامنة اليومية للشعب والمحفّظين والطلاب والحضور، وربط ما يحتاج قراراً', icon: 'import', show: can(me, 'settings.rakeeza') },
  ];

  return (
    <div className="space-y-6">
      <ListHeader title="الإعدادات" subtitle="كل ما يُضبط في الأكاديمية في مكان واحد" />
      {toolsSection}
      <Link href="/settings/mobile" className="block rounded-xl border bg-white p-4 font-bold">صحة تطبيق الجوال وإدارة التحديثات ←</Link>

      <Section title="إعدادات الأكاديمية">
        <TileGrid tiles={tiles.filter((t) => t.show)} />
      </Section>

      <Section title="برامج التحفيظ" subtitle="البرامج التي يُسجَّل فيها طالب حلقة التحفيظ (تحفيظ، قراءة عربية، تثبيت…)، وطريقة قياس كل برنامج">
        <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
          <HifzProgramsForm programs={(hifzPrograms as HifzProgram[] | null) ?? []} />
        </div>
      </Section>

      <Section title="وسائل اتصال الأكاديمية" subtitle="تظهر المعلَّمة منها أسفل الورق الرسمي في كل المطبوعات">
        <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
          <ContactsForm initial={(contacts as AcademyContacts | null) ?? { fields: {}, show: [] }} />
        </div>
      </Section>

      <Section title="خط الكتب الرسمية" subtitle="الخط الذي تُطبع به الكتب والتعاميم الصادرة">
        <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
          <LetterFontForm names={((await supabase.rpc('letter_font_names')).data as { regular: string | null; bold: string | null } | null) ?? { regular: null, bold: null }} />
        </div>
      </Section>

      {me.global_roles.includes('admin') ? (
        <Section title="مهلة التسجيل لأيام سابقة" subtitle="رقم واحد للأكاديمية كلها، لمدير النظام وحده">
          <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
            <BackdateWindowForm initial={((await supabase.rpc('backdate_window_settings')).data as { days?: number } | null)?.days ?? 7} />
          </div>
        </Section>
      ) : null}

      <Section title="فتح الحلقات بلا جدول" subtitle="مؤقت لبدء العمل: الرصد في أي يوم وإن لم يُضبط جدول الحلقة">
        <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
          <CirclesOpenForm initial={((await supabase.rpc('circles_open_settings')).data as { open?: boolean } | null)?.open !== false} />
        </div>
      </Section>

      <Section title="خريطة المصحف" subtitle="ألوان المحفوظ سابقاً والمستورد من التقارير مقابل ما سُجّل في النظام">
        <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
          <QuranMapForm initial={(((await supabase.rpc('quran_map_settings')).data as { previous_style?: string } | null)?.previous_style === 'confirmed' ? 'confirmed' : 'distinct')} />
        </div>
      </Section>

      <Section title="ملخص ولي الأمر بواتساب" subtitle="رسالة واحدة لكل طالب بعد الحفظ بالمدة المحددة">
        <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
          <GuardianWaForm initial={((await supabase.rpc('guardian_wa_settings')).data as GuardianWaSettings | null) ?? { enabled: true, delay_minutes: 30, batch_max: 40 }} />
          <div className="mt-4">
            <GuardianMonthlyAutoForm initial={((await supabase.rpc('guardian_monthly_auto_settings')).data as { enabled?: boolean } | null)?.enabled !== false} />
          </div>
        </div>
      </Section>

      {can(me, 'settings.ai') ? (
        <Section title="الذكاء الاصطناعي (OpenRouter)" subtitle="لقراءة الخلايا غير المفهومة في تقارير المعلمين المرفوعة (D225)؛ المفتاح يُحفظ مشفّراً ولا يُعرض">
          <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
            <AiSettingsForm initial={((await supabase.rpc('get_ai_settings')).data as AiSettings | null) ?? { enabled: false, model: 'meta-llama/llama-3.3-70b-instruct:free', fallback_model: null, monthly_limit: 500, has_key: false, key_last4: null, key_set_at: null, key_set_by: null, used_this_month: 0 }} />
          </div>
        </Section>
      ) : null}

      <div className="grid gap-6 lg:grid-cols-2">
        <Section title="قالب التصميم" subtitle="يغيّر الشكل فقط؛ العمل والصلاحيات والبيانات كما هي، ويسري على الجميع فوراً">
          <div className="rounded-2xl border border-line bg-white p-5 shadow-card">
            <TemplateForm current={template} />
          </div>
        </Section>
        <Section title="المصادقة الثنائية" action={<Badge tone="gray">{policy.mfa_enforced ? 'إلزامية' : 'اختيارية لكل مستخدم'}</Badge>}>
          <div className="rounded-2xl border border-line bg-white p-5 text-sm leading-7 text-ink-muted shadow-card">
            اختيارية (D77): يفعّلها كل مستخدم لحسابه أو يعطّلها من{' '}
            <Link href="/security" className="font-bold text-navy underline">أمان الحساب</Link>، ولا يتوقف عليها الدخول ولا الصلاحيات. من فقد جهاز المصادقة يُعاد تعيينه من ملفه.
          </div>
        </Section>
      </div>
    </div>
  );
}
