// سياسة الخصوصية وحذف الحساب (D177): صفحة عامة بلا دخول، للموقع ولمتجر Google Play، بالعربية ثم الإنجليزية.
// كل ما فيها يطابق ما يفعله النظام فعلاً: الحقول وتشفير الهوية (D29/D82)، والجهات المعالجة (الخادم، والنسخ المشفرة في R2،
// وواتساب عبر SendWhats)، ومدد الاحتفاظ (D22، spec/08)، والحذف (D166). أي تغيير في النظام يمس هذا يُحدِّث الصفحة.
import type { Metadata } from 'next';
import Link from 'next/link';
import type { ReactNode } from 'react';

export const metadata: Metadata = {
  title: 'سياسة الخصوصية — أكاديمية سفراء القرآن',
  description: 'سياسة الخصوصية وطريقة طلب حذف الحساب لنظام أكاديمية سفراء القرآن وتطبيق المعلم.',
};

const EMAIL = 'Sufaraalqran@gmail.com';
const UPDATED_AR = '26 نوفمبر 2026';
const UPDATED_EN = '26 November 2026';

function H({ id, children }: { id?: string; children: ReactNode }) {
  return (
    <h2 id={id} className="mt-8 scroll-mt-6 border-b border-line pb-2 font-display text-xl font-extrabold text-navy">
      {children}
    </h2>
  );
}

function Ul({ items }: { items: ReactNode[] }) {
  return (
    <ul className="mt-2 list-disc space-y-1.5 ps-6 leading-8 text-ink">
      {items.map((t, i) => (
        <li key={i}>{t}</li>
      ))}
    </ul>
  );
}

const Mail = () => (
  <a href={`mailto:${EMAIL}`} dir="ltr" className="font-bold text-gold-700 underline">
    {EMAIL}
  </a>
);

export default function PrivacyPage() {
  return (
    <main className="min-h-screen bg-paper px-4 py-10">
      <article className="mx-auto max-w-3xl rounded-[2rem] bg-white p-6 shadow-lift ring-1 ring-gold-300/40 sm:p-10">
        <header className="mb-6 flex flex-col items-center text-center">
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img src="/logo-224.webp" alt="شعار أكاديمية سفراء القرآن" width={96} height={96} className="mb-3 h-24 w-24 rounded-full object-contain ring-4 ring-gold-100" />
          <h1 className="font-display text-3xl font-extrabold text-navy">سياسة الخصوصية وحذف الحساب</h1>
          <p className="mt-1 text-sm font-semibold text-gold-600">أكاديمية سفراء القرآن — النظام الإداري وتطبيق المعلم</p>
          <p className="mt-1 text-xs text-ink-muted">آخر تحديث: {UPDATED_AR}</p>
          <nav className="mt-4 flex flex-wrap justify-center gap-3 text-sm font-bold">
            <a href="#delete-account" className="rounded-full bg-gold-soft px-4 py-1.5 text-navy">طلب حذف الحساب</a>
            <a href="#english" className="rounded-full bg-navy-50 px-4 py-1.5 text-navy">English</a>
          </nav>
        </header>

        <section className="leading-8 text-ink">
          <p>
            تدير أكاديمية سفراء القرآن (المسمّاة هنا «الأكاديمية») نظاماً لمتابعة حلقات تحفيظ القرآن الكريم ودوراته، يشمل الموقع
            <span dir="ltr"> app.sufaraaalquran.com </span>
            وتطبيق المعلم على أندرويد. توضح هذه الصفحة البيانات التي نجمعها، ولماذا، ومن يطّلع عليها، وكيف تطلب حذف حسابك.
          </p>

          <H>من يستخدم النظام</H>
          <p className="mt-2">
            النظام وتطبيق المعلم لطاقم الأكاديمية (المعلمين والمشرفين والإدارة). لا يمكن إنشاء حساب ذاتياً: تُنشئ الأكاديمية الحسابات،
            ويُلزَم كل مستخدم بتغيير كلمة المرور عند أول دخول. ويحتوي النظام على بيانات الطلاب، ومنهم قاصرون، يُدخلها طاقم الأكاديمية
            لأغراض تعليمية بعلم أولياء أمورهم، ولا يُوجَّه التطبيق إلى الأطفال.
          </p>

          <H>البيانات التي نجمعها</H>
          <Ul
            items={[
              <><b>بيانات الهوية والحساب</b>: الاسم، واسم الدخول، ورقم الهوية (يُحفظ <b>مشفَّراً</b>)، وتاريخ الميلاد، والجنس.</>,
              <><b>بيانات الاتصال</b>: رقم الجوال وواتساب الطالب وولي أمره، والبريد الإلكتروني للطاقم إن وُجد.</>,
              <><b>البيانات التعليمية</b>: التسجيل في الحلقات، والحضور والغياب، والحفظ والمراجعة (السورة والآية وعدد الصفحات)، والاختبارات والتقارير الشهرية والشهادات.</>,
              <><b>بيانات العمل للطاقم</b>: الحضور، والمهام، والطلبات، والمراسلات الداخلية، والتوقيع المعتمد للكتب الرسمية، وما يلزم من بيانات مالية للرواتب والمكافآت.</>,
              <><b>بيانات تقنية</b>: معرّف الجهاز لتسجيله ومزامنته، وسجل تدقيق بالعمليات (من فعل ماذا ومتى) لحماية البيانات.</>,
            ]}
          />
          <p className="mt-2">لا نجمع الموقع الجغرافي، ولا جهات الاتصال في الهاتف، ولا نستعمل الكاميرا إلا حين تختار أنت صورة (لتوقيعك أو لنشاط في الحلقة).</p>

          <H>لماذا نستعمل البيانات</H>
          <Ul
            items={[
              'إدارة الحلقات والدورات ومتابعة حفظ الطلاب وحضورهم وإصدار تقاريرهم وشهاداتهم.',
              'التواصل مع أولياء الأمور بملخصات تقدم أبنائهم، ومع الطاقم في شؤون العمل.',
              'إدارة شؤون الطاقم الإدارية والمالية.',
              'حماية الحسابات والبيانات، وكشف الاستعمال غير المصرّح به.',
            ]}
          />
          <p className="mt-2"><b>لا نبيع البيانات، ولا نعرض إعلانات، ولا نستعمل أدوات تحليل أو تتبع من جهات خارجية.</b></p>

          <H>من يطّلع على البيانات</H>
          <Ul
            items={[
              'داخل الأكاديمية: كل مستخدم يرى ما تسمح به صلاحياته فقط (المعلم طلاب حلقاته، ومشرف المركز مركزه، والإدارة ما يلزمها)، وكل اطّلاع حساس وكل تعديل مسجَّل.',
              'ولي الأمر يرى بيانات أبنائه المرتبطين به، والطالب يرى بياناته.',
              <>جهات تعالج البيانات نيابة عن الأكاديمية فقط: <b>خادم الاستضافة</b> الذي يعمل عليه النظام، و<b>خدمة تخزين النسخ الاحتياطية</b> (Cloudflare R2) والنسخ فيها مشفّرة قبل رفعها، و<b>خدمة إرسال واتساب</b> (SendWhats) لإيصال ملخصات أولياء الأمور والكتب الرسمية لمستلميها.</>,
              'عند رفع تقرير المعلم الشهري من ملف Excel، قد تُرسل بعض الخلايا التي لم يفهمها النظام (نص الخلية وحده، مثل «صقحة 4» أو اسم سورة بخطأ إملائي) إلى خدمة ذكاء اصطناعي (OpenRouter) لاقتراح قراءتها، بلا اسم الطالب ولا أي بيانات شخصية، ولا يُحفظ الاقتراح قبل أن يؤكده الرافع.',
              'يستطيع المعلم مشاركة نشاط لقاءات حلقته (تقرير الحلقة اليومي: أسماء الطلاب وحفظهم ومراجعتهم وواجبهم وملاحظاته التعليمية) صورةً من جهازه عبر واتساب أو غيره من تطبيقات المراسلة التي يختارها، وما يُشارَك يخضع لسياسة ذلك التطبيق.',
              'لا نشارك البيانات مع أي جهة أخرى إلا إن ألزمنا القانون.',
            ]}
          />

          <H>حماية البيانات</H>
          <Ul
            items={[
              'كل الاتصال بالنظام مشفَّر (HTTPS).',
              'رقم الهوية مشفَّر على الخادم بمفتاح لا يُحفظ في قاعدة البيانات ولا في النسخ الاحتياطية.',
              'البيانات المحفوظة في تطبيق المعلم للعمل دون اتصال مشفَّرة على الجهاز، وتُمحى إن أُلغي الجهاز.',
              'التحقق بخطوتين متاح لكل مستخدم، وسجل التدقيق لا يُعدَّل ولا يُحذف.',
              'النسخ الاحتياطية مشفَّرة ولا يُحتفظ بها أكثر من 12 شهراً.',
            ]}
          />

          <H>مدة الاحتفاظ</H>
          <Ul
            items={[
              'نحتفظ ببيانات الطالب ما دام مسجّلاً، وبعد انقطاعه لمدة أقصاها 5 سنوات من آخر نشاط، ثم تُزال بياناته الشخصية وتبقى السجلات التعليمية مجهولة الهوية للإحصاء.',
              'بيانات الموظف السابق 10 سنوات لارتباطها بالسجلات المالية، ثم تُزال هويته.',
              'السجلات المالية للمدة التي يفرضها النظام المحاسبي (10 سنوات افتراضياً)، والشهادات الصادرة دائمة لأنها وثائق يُتحقَّق منها.',
              'سجل التدقيق 7 سنوات، والرسائل الداخلية 3 سنوات، والإشعارات 6 أشهر.',
            ]}
          />

          <H id="delete-account">طلب حذف الحساب والبيانات</H>
          <p className="mt-2">
            يحق لك طلب حذف حسابك وبياناتك الشخصية، ولولي الأمر أن يطلب ذلك عن ابنه. أرسل الطلب إلى <Mail /> من رقم الجوال أو البريد
            المسجّل لدينا، أو عبر مشرف مركزك، متضمّناً: الاسم الكامل، والمركز، والصفة (معلم، طالب، ولي أمر)، واسم الدخول إن عرفته.
          </p>
          <Ul
            items={[
              'نتحقق من هوية صاحب الطلب قبل تنفيذه، وننفّذه خلال 30 يوماً ونُبلغك بذلك.',
              <><b>ما يُحذف</b>: حساب الدخول (فلا يمكن الدخول به بعدها)، وبياناتك الشخصية: الهوية والجوال والبريد والصور والتوقيع، وأجهزتك المسجّلة وإشعاراتك.</>,
              <><b>ما يبقى</b>: السجلات التعليمية والمالية مرتبطة بمعرّف مجهول لا يدل عليك، لصحة تقارير الحلقات والحسابات النظامية؛ والشهادات الصادرة (ويمكنك طلب إخفاء اسمك من صفحة التحقق العامة)؛ وسطور سجل التدقيق بلا محتوى شخصي.</>,
              <><b>الطالب</b>: إن طلب الطالب أو ولي أمره حذفه بسجله، يُمسح نهائياً مع سجلاته التعليمية كلها (الحضور والحفظ والمراجعة والاختبارات والتقدم والتقارير)، ولا يبقى إلا الشهادات الصادرة والمكافآت المصروفة بلا اسمه.</>,
              'تزول البيانات المحذوفة من النسخ الاحتياطية خلال 12 شهراً على الأكثر، ولا تُستعاد بعد الحذف.',
            ]}
          />
          <p className="mt-2">ولتصحيح بيانات خاطئة أو الاطلاع على بياناتك، تواصل مع مشرف مركزك أو على البريد نفسه.</p>

          <H>تغيير هذه السياسة</H>
          <p className="mt-2">قد نحدّث هذه السياسة حين يتغيّر النظام، ونغيّر تاريخ «آخر تحديث» أعلاه، ونُعلم المستخدمين داخل النظام بأي تغيير جوهري.</p>

          <H>التواصل</H>
          <p className="mt-2">أكاديمية سفراء القرآن — البريد: <Mail /> — الموقع: <a href="https://sufaraaalquran.com" dir="ltr" className="font-bold text-gold-700 underline">sufaraaalquran.com</a></p>
        </section>

        <section id="english" dir="ltr" lang="en" className="mt-12 border-t-2 border-gold pt-8 text-left leading-7 text-ink">
          <h2 className="font-display text-2xl font-extrabold text-navy">Privacy Policy and Account Deletion</h2>
          <p className="mt-1 text-xs text-ink-muted">Sufaraa Al-Quran Academy — management system and teacher app. Last updated: {UPDATED_EN}.</p>

          <h3 className="mt-6 text-lg font-bold text-navy">Who uses the system</h3>
          <p className="mt-1">The website (app.sufaraaalquran.com) and the Android teacher app are for academy staff (teachers, supervisors, administration). There is no self sign-up: the academy creates accounts and every user must change the password at first sign-in. The system holds records of students, some of them minors, entered by staff for educational purposes with their guardians&apos; knowledge. The app is not directed at children.</p>

          <h3 className="mt-6 text-lg font-bold text-navy">Data we collect</h3>
          <ul className="mt-1 list-disc space-y-1 ps-6">
            <li>Identity and account: name, username, national ID number (stored encrypted), date of birth, gender.</li>
            <li>Contact: phone/WhatsApp numbers of students and guardians, staff email where provided.</li>
            <li>Educational records: circle enrolment, attendance, Quran memorization and revision (surah, ayah, pages), exams, monthly reports, certificates.</li>
            <li>Staff work data: attendance, tasks, requests, internal messages, official signature, and payroll data where needed.</li>
            <li>Technical: device identifier for registration and offline sync, and an audit log of actions.</li>
          </ul>
          <p className="mt-1">We do not collect location or phone contacts. The camera/photos are used only when you choose a picture (your signature or a circle activity).</p>

          <h3 className="mt-6 text-lg font-bold text-navy">How we use it</h3>
          <p className="mt-1">To run circles and courses, track memorization and attendance, issue reports and certificates, send guardians progress summaries, manage staff administration and payroll, and protect accounts. <b>We do not sell data, show ads, or use third-party analytics or tracking.</b></p>

          <h3 className="mt-6 text-lg font-bold text-navy">Who can access it</h3>
          <p className="mt-1">Inside the academy, each user sees only what their role allows (a teacher sees their own circles), and sensitive access and every change are logged. Guardians see their linked children; students see their own records. Processors acting only for the academy: the hosting server, encrypted backup storage (Cloudflare R2; backups are encrypted before upload), and a WhatsApp delivery service (SendWhats) for guardian summaries and official letters. A teacher can share their circle's session activity (the daily circle report: student names, memorization, review, homework and educational notes) as an image from their own device via WhatsApp or another messaging app they choose; what is shared is then subject to that app's policy. When a teacher's monthly Excel report is uploaded, some cells the system cannot read (the cell text only, such as a misspelled surah name) may be sent to an AI service (OpenRouter) to suggest a reading, without the student's name or any personal data; a suggestion is saved only after the uploader confirms it. We share data with no one else unless required by law.</p>

          <h3 className="mt-6 text-lg font-bold text-navy">Security</h3>
          <p className="mt-1">All traffic uses HTTPS. National ID numbers are encrypted on the server with a key kept outside the database and backups. Offline data in the teacher app is encrypted on the device and wiped if the device is revoked. Two-step verification is available, and the audit log cannot be edited or deleted. Encrypted backups are kept for at most 12 months.</p>

          <h3 className="mt-6 text-lg font-bold text-navy">Retention</h3>
          <p className="mt-1">Student data is kept while enrolled and up to 5 years after last activity, then personal data is removed and educational records stay anonymised for statistics. Former staff: 10 years (linked to payroll), then de-identified. Financial records: the legally required period (10 years by default). Issued certificates are permanent (they are verifiable documents). Audit log 7 years, internal messages 3 years, notifications 6 months.</p>

          <h3 id="delete-account-en" className="mt-6 scroll-mt-6 text-lg font-bold text-navy">Requesting account and data deletion</h3>
          <p className="mt-1">You (or a guardian for their child) can ask us to delete your account and personal data. Email <a href={`mailto:${EMAIL}`} className="font-bold text-gold-700 underline">{EMAIL}</a> from the phone number or email we have on file, or ask your center supervisor, including your full name, center, role (teacher, student, guardian) and username if known.</p>
          <ul className="mt-1 list-disc space-y-1 ps-6">
            <li>We verify the requester&apos;s identity and complete the request within 30 days, and confirm to you.</li>
            <li><b>Deleted</b>: your sign-in account, and your personal data (ID number, phones, email, photos, signature), registered devices and notifications.</li>
            <li><b>Kept</b>: educational and financial records linked to an anonymous identifier, so circle reports and statutory accounts stay correct; issued certificates (you may ask to hide your name on the public verification page); audit-log lines without personal content.</li>
            <li><b>Students</b>: when a student or their guardian asks to delete the student with their record, the student is erased permanently together with all educational records (attendance, memorization and review, tests, progress, reports); only issued certificates and paid rewards remain, without the name.</li>
            <li>Deleted data disappears from backups within 12 months at most and is not restored.</li>
          </ul>

          <h3 className="mt-6 text-lg font-bold text-navy">Contact</h3>
          <p className="mt-1">Sufaraa Al-Quran Academy — <a href={`mailto:${EMAIL}`} className="font-bold text-gold-700 underline">{EMAIL}</a> — sufaraaalquran.com</p>
        </section>

        <footer className="mt-10 text-center text-sm">
          <Link href="/login" className="font-bold text-navy hover:underline">الدخول إلى النظام</Link>
        </footer>
      </article>
    </main>
  );
}
