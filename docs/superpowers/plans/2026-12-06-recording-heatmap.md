# متابعة التسجيل (خريطة حرارية) — خطة التنفيذ

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** صفحة `/reports/activity` تعرض لكل حلقة ودورة «المسجَّل/المنضمّون» لكل يوم أو أسبوع أو شهر بتدرّج لوني، مع مرشّح المركز والنوع.

**Architecture:** دالة قاعدة بيانات للقراءة فقط (`private.circle_recording_report` + غلاف `public`) على نمط `stats_metrics` تعيد صفاً لكل حلقة فيه أيامها؛ ووحدة TypeScript صرفة (`lib/reports/recording-grid.ts`) تجمّع الأيام إلى أعمدة (7 أيام / 4 أسابيع / 4 أشهر) وتحدد اللون؛ وصفحة خادمية ترسم الجدول بألوان الهوية.

**Tech Stack:** Postgres (pgTAP عبر `scripts/db-test.sh`)، Next.js App Router خادمي، Vitest، Tailwind برموز الهوية.

**Spec:** `docs/superpowers/specs/2026-12-06-activity-heatmap-design.md` (معتمد من المالك 2026-12-06).

## Global Constraints

- **لا ألوان hex ولا ألوان Tailwind العامة**: `navy` و`gold` و`ink` و`line` و`bg-navy-50` ورموز الحالات `ok`/`warn`/`bad` لمعنى الحالة فقط (CLAUDE.md).
- الجدول: رأس `bg-gold text-navy`، صفوف متناوبة `bg-navy-50`، حدود `border-navy`، الخط Tajawal، وتمييز التحفيظ والدورة بـ`KindTag` من `components/CircleKind.tsx` فقط.
- في السطر العربي: «من … إلى …» لا شرطة، والجوال `00…`.
- **«مسجَّل»** = طالب منضمّ في اليوم وله سجل حضور (حاضر، متأخر، **غائب، معذور**) أو سجل عمل واحد غير ملغى على الأقل. الدورة: الحضور فقط.
- «لا حصة» = يوم غير مجدول (`circle_schedule_slots`) أو ملغى (`circle_cancellations`) ولا سجلات فيه؛ لا يدخل في أي نسبة. يوم فيه سجلات يُعدّ حصة ولو لم يُجدول.
- الدالة للقراءة فقط، `security definer`، `set search_path = ''`، والنطاق بـ`private.has_permission('stats.read', c.id, ci.type)` كما في `stats_metrics`؛ **لا رمز صلاحية جديد**.
- الفترة المطلوبة لا تتجاوز **125 يوماً** وإلا `private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('period')))`.
- العمل في **worktree** من `origin/main` (مجلد `F:\Sufraa` فيه تعديلات غير متعلقة)؛ لا `git add -A`، لا نشر، لا دمج دون إذن المالك.
- أرقام القرار D والمواصفة: تُحجز عند الدمج من `origin/main`؛ في الخطة الرمز `Dxxx` و`NNN`.

## Review Focus

1. حلقة فيها صفر طلاب منضمّين في اليوم: لا قسمة على صفر؛ الخلية «—».
2. طالب انضمّ في منتصف الفترة أو انتهى انضمامه (`start_date`/`end_date`): لا يُحسب في أيام خارج انضمامه.
3. سجل عمل ملغى (`voided_at is not null`) لا يُحسب تسجيلاً.
4. حلقة أسبوعية (`recording_mode = 'weekly'`): لا صفر أحمر في أيام الأسبوع الفارغة؛ وتأخّرها عن الرصد يظهر بشارة صريحة.
5. طالب متوقف إجازةً أو منقطع (D244): لا يُحتسب في «المنضمّين» ما لم يكن له سجل في اليوم.
6. معلم بأكثر من دور (D167): الصفحة تقصّ الصفوف على نطاق دوره النشط بـ`roleScope` + `inScope`.

---

### Task 1: الوثائق والفرع (قبل الكود)

**Files:**
- Create: `docs/spec/103-recording-heatmap-plan.md` (NNN = أول رقم حر بعد آخر ملف على `origin/main`، حالياً ≥ 103)
- Copy (commit): `docs/superpowers/specs/2026-12-06-activity-heatmap-design.md` و`docs/superpowers/plans/2026-12-06-recording-heatmap.md`

**Interfaces:** Produces: فرع `feat/recording-heatmap` في worktree `F:\Sufraa-heatmap`.

- [ ] **Step 1: أنشئ الـworktree**: `git fetch origin && git worktree add F:/Sufraa-heatmap -b feat/recording-heatmap origin/main`، وانسخ إليه ملفَي التصميم والخطة من `F:\Sufraa`. كل الأوامر بعد هذا من `F:\Sufraa-heatmap`.
- [ ] **Step 2: اكتب `docs/spec/103-recording-heatmap-plan.md`** بالعربية على نمط `docs/spec/74-daily-circle-report-image-plan.md`: الطلب، القواعد (من Global Constraints)، التصميم، البنود المؤجلة (تصدير Excel، تنبيه المعلمين، لقطات الأيام الماضية)، وحالتها «بانتظار اعتماد المالك».
- [ ] **Step 3: التزم**: `git add docs/spec/103-recording-heatmap-plan.md docs/superpowers/specs/2026-12-06-activity-heatmap-design.md docs/superpowers/plans/2026-12-06-recording-heatmap.md` ثم `git commit -m "Docs: خطة متابعة التسجيل (خريطة حرارية)"`.

---

### Task 2: دالة القاعدة `circle_recording_report`

**Files:**
- Create: `supabase/migrations/20261206000101_circle_recording_report.sql`
- Test: `supabase/tests/database/132_circle_recording_report.test.sql`

**Interfaces:**
- Consumes: `student_attendance(student_id, circle_id, work_date)`، `student_work(student_id, circle_id, work_date, voided_at)`، `weekly_attendance(student_id, circle_id, week_end)`، `enrollments(student_id, circle_id, start_date, end_date)`، `circle_schedule_slots`، `circle_cancellations`، `circles.recording_mode`، `private.enrollment_state_at(enrollment_id uuid, day date) returns text` (القيمة `'regular'` للمسجّل؛ **تحقّق من توقيعها وقيمها في الهجرة التي عرّفتها قبل الاستعمال**).
- Produces: `public.circle_recording_report(p_from date, p_to date, p_center uuid default null, p_kind text default null) returns jsonb` بالشكل:
  `{"from": date, "to": date, "circles": [{"circle_id", "circle", "kind": "hifz"|"course", "center_id", "center", "weekly": bool, "weekly_overdue_days": int|null, "days": [{"day": "YYYY-MM-DD", "enrolled": int, "recorded": int, "no_session": bool}]}]}`، الأيام مرتّبة تصاعدياً وكل يوم من الفترة حاضر، والحلقات مرتّبة بالمركز ثم الاسم.

- [ ] **Step 1: اكتب الاختبار** (pgTAP، على نمط `128_enrollment_state_reports.test.sql`: مركز واحد بمنطقة `UTC`، مدير `admin`، حلقة تحفيظ يومية، حلقة دورة، حلقة أسبوعية، 3 طلاب). التأكيدات بأسمائها:
  - `حاضر وغائب ومعذور يُحسبون مسجَّلين`: ثلاثة طلاب بحضور present/absent/excused في يوم → `recorded = 3, enrolled = 3`.
  - `سجل عمل بلا حضور يُحسب`، و`سجل عمل ملغى لا يُحسب`.
  - `يوم غير مجدول بلا سجلات → no_session = true`، و`يوم ملغى → no_session = true`، و`يوم غير مجدول فيه سجل → no_session = false`.
  - `انضمام بعد اليوم أو انتهاء قبله لا يدخل المنضمّين`.
  - `المتوقف إجازةً لا يدخل المنضمّين، ويدخل إن سُجّل له شيء` (بـ`private.apply_enrollment_state` كما في الاختبار 128).
  - `الدورة: الحضور وحده` (سجل عمل لطالب دورة لا يُحسب).
  - `الحلقة الأسبوعية: weekly = true، والأيام no_session = true عدا يوم week_end الذي فيه weekly_attendance، وweekly_overdue_days = null عند وجود رصد حديث وعدد صحيح موجب بعد 7 أيام بلا رصد`.
  - `فترة 126 يوماً ترفض بـvalidation_failed` (`throws_ok`).
  - `معلم حلقة أخرى لا يرى الحلقة` و`مشرف مركز آخر لا يراها` (بضبط `request.jwt.claims` كما في 128).
- [ ] **Step 2: شغّل الاختبار ليفشل**: `CONTAINER_RT=podman bash scripts/db-test.sh` (القاعدة المحلية بـPodman). المتوقع: فشل `circle_recording_report` غير موجودة.
- [ ] **Step 3: اكتب الهجرة**: `private.circle_recording_report(date, date, uuid, text)` ثم `public` غلاف `security invoker` و`revoke all … from public, anon` و`grant execute … to authenticated` كما في آخر `20261104000002_stats_metrics.sql`. الأسلوب: `generate_series(p_from, p_to, '1 day')` × حلقات مسموحة بـ`stats.read` (`ci.active and c.active`، ومرشّحا المركز والنوع)، و`recorded` = عدد الطلاب المنضمّين (أو ذوي السجل) الذين لهم سجل حضور أو عمل غير ملغى في اليوم، و`enrolled` = المنضمّون (`start_date <= day and (end_date is null or end_date >= day)`) بحالة `'regular'` اليوم، مضافاً إليهم من له سجل ذلك اليوم. `no_session` = لا حصة مجدولة غير ملغاة **ولا** سجل في اليوم. للأسبوعية: `no_session = true` إلا يوم له `weekly_attendance.week_end` أو سجل عمل؛ و`weekly_overdue_days = greatest(center_today - (max(week_end) + 7), 0)` إن كان موجباً وإلا `null` (`private.center_today(center)`).
- [ ] **Step 4: شغّل الاختبار لينجح**: الأمر نفسه؛ المتوقف أن يمرّ `132_circle_recording_report` كاملاً وألا يفشل غيره.
- [ ] **Step 5: التزم**: `git add supabase/migrations/20261206000101_circle_recording_report.sql supabase/tests/database/132_circle_recording_report.test.sql` ثم `git commit -m "D(xxx): دالة تقرير تسجيل الحلقات اليومي"`.

---

### Task 3: وحدة التجميع `recording-grid.ts`

**Files:**
- Create: `apps/web/lib/reports/recording-grid.ts`
- Test: `apps/web/lib/reports/recording-grid.test.ts`

**Interfaces:**
- Consumes: شكل نتيجة Task 2.
- Produces (كلها تصدير مسمّى):
  - `type GridMode = 'day' | 'week' | 'month'`
  - `interface DayRow { day: string; enrolled: number; recorded: number; no_session: boolean }`
  - `interface CircleRow { circle_id: string; circle: string; kind: 'hifz' | 'course'; center_id: string; center: string; weekly: boolean; weekly_overdue_days: number | null; days: DayRow[] }`
  - `type Tone = 'ok' | 'warn' | 'bad' | 'none'`
  - `interface Bucket { label: string; from: string; to: string }`
  - `interface Cell { recorded: number; enrolled: number; sessions: number; tone: Tone }`
  - `periodFor(mode: GridMode, end: string): { from: string; to: string; buckets: Bucket[] }`: `day` = 7 أيام تنتهي بـ`end`؛ `week` = 4 نوافذ من 7 أيام تنتهي بـ`end`؛ `month` = 4 أشهر ميلادية تنتهي بشهر `end` (الأخير من أوله إلى `end`). المجال الكلي ≤ 125 يوماً.
  - `toneFor(recorded: number, enrolled: number, sessions: number): Tone`: `none` إن `sessions = 0` أو `enrolled = 0`؛ `bad` إن `recorded = 0`؛ `ok` إن `recorded/enrolled >= 0.8`؛ وإلا `warn`.
  - `buildGrid(rows: CircleRow[], mode: GridMode, end: string): { buckets: Bucket[]; rows: { circle: CircleRow; cells: Cell[] }[] }`: كل خلية تجمع `recorded` و`enrolled` على أيام الحصص (`no_session = false`) داخل النافذة، و`sessions` عددها. التواريخ نصوص `YYYY-MM-DD` بحساب UTC فقط (بلا منطقة المتصفح).

- [ ] **Step 1: اكتب الاختبار الفاشل** بهذه التأكيدات:
  - `toneFor(12, 15, 1) === 'ok'`، `toneFor(11, 15, 1) === 'warn'` (0.73)، `toneFor(0, 14, 1) === 'bad'`، `toneFor(0, 0, 1) === 'none'`، `toneFor(5, 5, 0) === 'none'`.
  - `periodFor('day', '2026-12-06')`: `from = '2026-11-30'`، `to = '2026-12-06'`، و7 أعمدة.
  - `periodFor('week', '2026-12-06')`: 4 أعمدة، الأخير `from = '2026-11-30'`، `to = '2026-12-06'`، والأول يبدأ `2026-11-09`.
  - `periodFor('month', '2026-12-06')`: الأعمدة بدايات `2026-09-01` و`2026-10-01` و`2026-11-01` و`2026-12-01`، والأخير ينتهي `2026-12-06`.
  - `buildGrid` بحلقة فيها يومان حصة (12/15 و9/15) وثلاثة `no_session` في أسبوع واحد: خلية الأسبوع `recorded = 21, enrolled = 30, sessions = 2, tone = 'warn'`.
  - حلقة كل أيامها `no_session` → `tone = 'none'` و`sessions = 0`.
  - الحلقة الأسبوعية لا تُحوَّل إلى صفر: أيامها `no_session` عدا يوم واحد، فتبقى الخلية ذات `sessions = 1`.
- [ ] **Step 2: شغّله ليفشل**: `cd apps/web && pnpm exec vitest run lib/reports/recording-grid.test.ts`. المتوقع: فشل الاستيراد.
- [ ] **Step 3: نفّذ** `recording-grid.ts` بالتواقيع أعلاه (دوال تاريخ صغيرة داخلية على `Date.UTC`، دون مكتبة جديدة).
- [ ] **Step 4: شغّله لينجح** ثم `pnpm typecheck`.
- [ ] **Step 5: التزم**: `git add apps/web/lib/reports/recording-grid.ts apps/web/lib/reports/recording-grid.test.ts` ثم `git commit -m "D(xxx): تجميع خريطة التسجيل إلى أعمدة وألوان"`.

---

### Task 4: الصفحة والتنقل

**Files:**
- Create: `apps/web/app/(app)/reports/activity/page.tsx`
- Modify: `apps/web/app/(app)/layout.tsx` (سطر القائمة بعد `/reports/metrics`، تحت الشرط `canMetrics` نفسه): `{ href: '/reports/activity', label: 'متابعة التسجيل' }`

**Interfaces:**
- Consumes: `buildGrid`/`periodFor`/`CircleRow` (Task 3)، و`supabase.rpc('circle_recording_report', { p_from, p_to, p_center, p_kind })` (Task 2)، و`requireSession` و`roleScope` و`inScope` (كما في `reports/metrics/page.tsx`)، و`KindTag` من `components/CircleKind.tsx`.
- Produces: الصفحة، معاملات الرابط `mode` (`day|week|month`، الافتراضي `day`)، `to` (تاريخ، الافتراضي اليوم)، `center` (uuid)، `kind` (`hifz|course`).

- [ ] **Step 1: اكتب الصفحة** على هيكل `reports/metrics/page.tsx` (`PageHeader` ثم `Card`): نموذج GET بمفتاح اليومي/الأسبوعي/الشهري ومرشّح المركز (من مراكز الصفوف نفسها) والنوع وحقل `to`. الجدول: عمود للحلقة (الاسم + `KindTag` + اسم المركز + شارة «أسبوعي» إن `weekly`، وشارة «متأخرة عن الرصد منذ N يوماً» إن `weekly_overdue_days`)، ثم عمود لكل `Bucket`. الخلية: في `day` «مسجَّل/منضم» (مثل `12/15`)، وفي غيره النسبة المئوية مع الكسر بحجم أصغر؛ `tone` → `bg-ok`/`bg-warn`/`bg-bad` ونص أبيض أو كحلي حسب التباين، و`none` بنص `text-ink-muted` بلا خلفية («لا حصة» حين `sessions = 0`، و«—» حين `enrolled = 0`). كل صف رابط إلى `/circles/{id}/day?date={to}` (يوم اليوم الأخير للنافذة). الخطأ (فترة طويلة أو رفض) → `<Empty>` كما في المقاييس. سطر شرح تحت الجدول: «المسجَّل: من له حضور (حاضر أو غائب أو معذور) أو عمل في ذلك اليوم».
- [ ] **Step 2: عدّل `layout.tsx`** بالسطر أعلاه.
- [ ] **Step 3: تحقّق**: `cd apps/web && pnpm typecheck && pnpm test` ينجحان؛ ثم شغّل الواجهة محلياً (`pnpm dev`)، وافتح `/reports/activity` بحساب مدير على القاعدة المحلية، وتحقّق بالعين من: الأعمدة الثلاثة للوضع، المرشّحات، حلقة دورة، حلقة أسبوعية، تباين الألوان، وأن معلماً لا يرى إلا حلقاته.
- [ ] **Step 4: التزم**: `git add "apps/web/app/(app)/reports/activity/page.tsx" "apps/web/app/(app)/layout.tsx"` ثم `git commit -m "D(xxx): صفحة متابعة التسجيل وروابطها"`.

---

### Task 5: الوثائق والإغلاق

**Files:**
- Modify: `docs/spec/16-web-completion-plan.md` (حالة المرحلة)، `docs/spec/09-acceptance-criteria.md` (معيار: «صفحة متابعة التسجيل ✅ بالاختبار 132 و`recording-grid.test.ts`»)، `docs/spec/05-api-contracts.md` (توقيع `circle_recording_report` وشكل نتيجته)، `docs/decisions.md` (القرار والبنود المؤجلة §4)، `docs/spec/103-recording-heatmap-plan.md` (الحالة).

- [ ] **Step 1: حدّث الملفات أعلاه** في الالتزام نفسه، بحجز رقم القرار من آخر رقم على `origin/main` (`git fetch origin` ثم قراءة `docs/decisions.md` منها)، وإضافة الأسطر في مواضعها دون حذف إضافات الآخرين. البنود المؤجلة: تصدير Excel للشبكة، تنبيه المعلمين غير المسجّلين، وحدّ 125 يوماً.
- [ ] **Step 2: تحقّق كاملاً**: `cd apps/web && pnpm typecheck && pnpm test` و`CONTAINER_RT=podman bash scripts/db-test.sh`؛ المتوقع نجاحهما، وإن فشل اختبار قديم أُبلغ به صراحةً مع المخرجات.
- [ ] **Step 3: التزم** بأسماء الملفات، ثم `git fetch origin && git rebase origin/main` وأعد الاختبارات، ثم `gh pr create` بوصف عربي. **لا دمج ولا نشر** دون إذن المالك الصريح في الجلسة.
