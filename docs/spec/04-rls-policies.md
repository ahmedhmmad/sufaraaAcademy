# 04: سياسات RLS والامتيازات

## 1. مبادئ إلزامية (تُختبر في CI)
1. `ALTER TABLE ... ENABLE ROW LEVEL SECURITY` **و** `FORCE ROW LEVEL SECURITY` على كل جدول في `public` و `ref`. اختبار `rls_coverage` يفشل إذا وُجد جدول بدونهما.
2. لا policy من نوع `USING (true)` لدور `authenticated` إلا على `ref.*` (للقراءة فقط).
3. `anon` لا يملك أي امتياز على أي جدول. الاستثناء الوحيد RPC واحدة: `verify_certificate(code)`.
4. كل الـ views بخاصية `security_invoker = true`. والـ materialized views في `private` فقط.
5. دوال `SECURITY DEFINER` في `private` فقط، بـ `SET search_path = ''` وأسماء مؤهلة بالكامل، و `REVOKE EXECUTE ... FROM public, anon, authenticated` ثم منح صريح عند الحاجة.
6. لا قراءة لأي دور من `user_metadata`. الأدوار تأتي من الجداول (D2).
7. صيغة `(select auth.uid())` في كل policy، لتُحسب مرة واحدة لكل استعلام.
8. الحساب المعطل (`profiles.active = false`) **وصاحب كلمة المرور المؤقتة** (`must_change_password`) يُرفضان في كل policy، عبر `private.current_user_active()` المضمّنة في دوال الصلاحيات (منذ مراجعة 2026-10-31 تشمل الكلمة المؤقتة كشرط `has_permission_for`). الاستثناء الوحيد `private.current_user_enabled()` (مفعَّل فقط) لقراءة الذات: الملف والأدوار العامة والعضويات، التي تحتاجها `me()` وبوابة تغيير الكلمة.

## 2. دوال الصلاحيات (في `private`، و `STABLE SECURITY DEFINER`)
```sql
-- المستخدم الحالي نشط وبلا كلمة مؤقتة؟ (والنسخة current_user_enabled: نشط فقط، لقراءة الذات)
private.current_user_active() returns boolean
private.current_user_enabled() returns boolean

-- هل يملك المستخدم الحالي الصلاحية في هذا المركز؟ center_id NULL = يكفي أي نطاق عام
private.has_permission(perm text, center uuid) returns boolean
  -- = active
  --   AND ( EXISTS دور عام يملك perm بنطاق G
  --      OR EXISTS عضوية نشطة في center بدور يملك perm بنطاق C
  --         (و C* تشترط centers.settings->>'allow_supervisor_manage' = 'true')
  --      OR EXISTS منحة سارية (center = center_id OR center_id IS NULL) )
  --   (D77: لا شرط aal2؛ المصادقة الثنائية اختيارية لكل مستخدم. والحساب بكلمة مرور مؤقتة بلا صلاحيات)

-- النسخة المستخدمة في Admin API عند الحجز (بفاعل محدد)
private.has_permission_for(actor uuid, perm text, center uuid) returns boolean

-- المراكز التي يملك فيها الصلاحية (لقراءة القوائم)
private.my_center_ids(perm text) returns setof uuid   -- لنطاق G تُرجع كل المراكز

-- حلقات المستخدم كمعلم نشط
private.my_circle_ids() returns setof uuid

-- نطاقات خاصة
private.teaches_circle(circle uuid) returns boolean
private.teaches_student(student uuid) returns boolean   -- عبر تسجيل نشط في حلقة يدرّسها
private.is_guardian_of(student uuid) returns boolean
private.is_self_student(student uuid) returns boolean
private.circle_type_allowed(perm text, circle uuid) returns boolean  -- يطبق المؤهلين h و c

-- الدالة الجامعة لسجلات الطالب
private.can_access_student_record(perm text, student uuid, center uuid, circle uuid) returns boolean
  -- has_permission(perm, center) [بنطاق G أو C]
  -- OR (perm بنطاق O AND teaches_circle(circle))
  -- OR (perm بنطاق S AND is_self_student(student))
  -- OR (perm بنطاق K AND is_guardian_of(student))
```
**الأداء**: فهارس على `center_memberships(user_id, active)`، و `circle_teachers(user_id, valid_to)`، و `guardian_students(guardian_id)`، و `user_global_roles(user_id)`، و `user_permission_grants(user_id)`. اختبار أداء: استعلام قائمة 500 طالب لمشرف مركز في أقل من 200ms على بيانات seed الكبيرة.

## 3. السياسات حسب الجدول
**الأنماط**:
- **[P-C] نمط المركز**: `USING (private.has_permission('<mod>.read', center_id))`.
- **[P-REC] نمط سجل الطالب**: `USING (private.can_access_student_record('<mod>.read', student_id, center_id, circle_id))`.
- **[RPC] لا كتابة مباشرة**: لا `INSERT` أو `UPDATE` أو `DELETE` مُمنوح لـ `authenticated`، والكتابة عبر RPC فقط.

| الجدول | SELECT | INSERT / UPDATE / DELETE |
|---|---|---|
| `profiles` | نفسه، أو من يملك `students.read` أو `centers.read` على مركز يرتبط به الشخص (عضوية أو طالب)، أو ولي أمره أو ابنه. **العمود `national_id_enc` محجوب بـ column privileges**، والقراءة عبر RPC `get_pii(student)` تتحقق من `students.read_pii` وتسجل التدقيق | تحديث نفسه لأعمدة محددة فقط: `phone` و `photo_path`. والباقي عبر RPC أو Admin API |
| `user_global_roles`، `user_permission_grants`، `center_memberships` | نفسه، والمدير. ومن يملك `staff.manage` (للعضويات في نطاقه) | [RPC] / Admin API |
| `permissions`، `role_permissions` | كل مستخدم مصادَق عليه | migration فقط |
| `devices` | نفسه، والمدير، ومن يملك `devices.revoke` في مركز المستخدم | تسجيل الجهاز عبر RPC `register_device`، والإلغاء عبر Admin API |
| `centers` | `private.my_center_ids('centers.read')` + مركز الطالب لنفسه ولولي أمره | [RPC] `centers.manage` |
| `circles`، `circle_teachers`، `courses` | [P-C] بـ `circles.read`، أو teaches، أو تسجيل الطالب، أو ابن ولي الأمر | [RPC] |
| `students`، `guardian_students` | [P-REC] بـ `students.read` (مركز الطالب الأساسي + مراكز تسجيلاته عند D3) | [RPC] |
| `enrollments` | [P-REC] | [RPC] |
| `attendance` | [P-REC] بـ `attendance.read` | [RPC] `record_attendance` |
| `recitation_records` | [P-REC] بـ `recitation.read` | [RPC] |
| `student_coverage`، `student_surah_progress`، `student_juz_progress` | [P-REC] بـ `recitation.read` | لا أحد. الدالة `private.recompute_student_progress` فقط |
| `student_plans` | [P-REC] بـ `plans.read` | [RPC] |
| `evaluation_templates` | من يملك `exams.read` بأي نطاق | [RPC] |
| `exams` | [P-C] بـ `exams.read`، أو teaches، والطالب وولي الأمر بعد `approved` لاختبار شارك فيه | [RPC] |
| `exam_results` | كما `exams`، **والطالب يرى نتيجته فقط** | [RPC] |
| `course_*` | [P-REC] أو [P-C] | [RPC] |
| `course_feedback` | `course_feedback.read` (الأفراد)، والمعلم يرى المجمَّع فقط عبر RPC | INSERT نفسه عبر RPC |
| `workflow_definitions`، `workflow_steps` | كل الطاقم | [RPC] `workflows.manage` |
| `workflow_instances`، `workflow_actions` | صاحب الطلب، ومن يملك صلاحية أي خطوة في نطاق الكيان، ومن يملك قراءة الكيان | [RPC] |
| `requests` وما يتبعها | صاحبه، أو [P-C] بـ `requests.read`، أو معتمِد في المسار | [RPC] |
| `certificate_templates` | الطاقم | [RPC] |
| `signatories` | الطاقم (بدون `signature_path`، المحجوب بـ column privileges) | [RPC] |
| `certificates` | [P-REC] بـ `certificates.read` | [RPC]. والتوليد عبر Admin API |
| `accounts`، `journal_*`، `payments`، `fx_rates`، `fiscal_periods` | `finance.read` مع نطاق المركز للحساب (حسابات المركزية `center_id IS NULL` للنطاق G فقط). **وكلها تتطلب aal2** | [RPC] فقط |
| `expenses` | `finance.read` أو منشئها أو معتمِد | [RPC] |
| `donors`، `donations` | `donations.read` | [RPC] |
| `reward_rules`، `student_rewards` | `rewards.read` [P-REC] | [RPC] |
| `employee_compensation`، `employee_advances`، `payroll_*` | `payroll.read`، وصاحب البند لبنده فقط (`payslip.read_own`) | [RPC] |
| `budgets` | `finance.read` | [RPC] |
| `conversations`، `conversation_participants` | المشارك فقط | [RPC] `start_conversation` و `send_circular` |
| `messages` | المشارك في المحادثة فقط | INSERT مباشر مسموح: `WITH CHECK (sender_id = auth.uid() AND is_participant AND can_reply)`. والتعديل للمرسل خلال 15 دقيقة |
| `message_attachments` | المشارك | INSERT من المرسل |
| `messaging_rules` | الطاقم | `settings.manage` |
| `notifications` | `user_id = auth.uid()` | UPDATE لعمود `read_at` فقط (column privilege) |
| `archive_documents` | `archive.read` بنطاق المركز، و `restricted` يتطلب `archive.read_restricted` | [RPC] `archive.manage` |
| `import_jobs` | منشئها، ومن له `imports.use` في المركز | [RPC] |
| `sync_rejections` | المرسل الأصلي، و `sync.review` في `center_id` | [RPC] `resubmit_rejection` |
| `consents` | صاحبها، وولي أمره، و `consents.record` في مركزه | [RPC] |
| `data_requests` | مقدمه، و `data_requests.approve` | [RPC] |
| `settings` | الطاقم (المفاتيح غير السرية) | `settings.manage` |
| `ref.*` | كل مصادَق عليه | لا أحد |
| `audit.*`، `private.*` | غير معرَّض. `audit.read` عبر RPC `audit_search` | لا أحد |

## 4. Realtime
- `publication supabase_realtime` تشمل فقط: `messages`، و `notifications`، و `workflow_instances`.
- Realtime يطبق RLS على `postgres_changes`. اختبار في `restore-verify` وفي CI: غير المشارك لا يستلم.
- لا نستخدم قنوات Broadcast أو Presence عامة. وإن احتجناها، فبقنوات خاصة (`private: true`) مع سياسات على `realtime.messages`.

## 5. Storage
| bucket | عام؟ | المسار | القراءة | الكتابة |
|---|---|---|---|---|
| `avatars` | لا | `<center>/<profile>/<file>` | من يرى الـ profile | نفسه، أو `students.manage` |
| `attachments` (الرسائل) | لا | `<conversation>/<message>/<file>` | المشارك | المرسل |
| `requests` | لا | `<center>/<request>/<file>` | من يرى الطلب | صاحبه في draft و returned |
| `archive` | لا | `<center or academy>/<doc>/<file>` | `archive.read` (+restricted) | `archive.manage` |
| `finance` | لا | `<center or academy>/<entity>/<id>/<file>` | `finance.read` | المحاسب ومنشئ المصروف |
| `certificates` | لا | `<center>/<serial>.pdf` | `certificates.read` | Admin API فقط |
| `signatures` | لا | `<signatory>.png` | **لا أحد** (service_role فقط) | Admin API |
| `imports` | لا | `<center>/<job>/<file>` | المنشئ و `imports.use` | المنشئ |
| `exports` | لا | `<user>/<file>` (تنتهي بعد 24 ساعة) | صاحبه | Admin API |

السياسات على `storage.objects` تحلل المسار بـ `storage.foldername(name)`، وتستدعي `private.has_permission`. **حدود**: الحجم الأقصى 10MB (25MB للأرشيف)، وأنواع MIME محددة لكل bucket.

## 5.1 الامتيازات (grants) <a id="grants"></a>
```sql
REVOKE ALL ON ALL TABLES IN SCHEMA public FROM anon, authenticated;
ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON TABLES FROM anon, authenticated;
GRANT SELECT ON <كل جدول قابل للقراءة> TO authenticated;          -- RLS تحدد الصفوف
GRANT INSERT ON messages, message_attachments TO authenticated;     -- RLS WITH CHECK
GRANT UPDATE (read_at) ON notifications TO authenticated;
GRANT UPDATE (last_read_at) ON conversation_participants TO authenticated;
GRANT UPDATE (phone, photo_path) ON profiles TO authenticated;      -- مع policy لنفسه
REVOKE SELECT (national_id_enc) ON profiles FROM authenticated;
REVOKE SELECT (signature_path) ON signatories FROM authenticated;
GRANT EXECUTE ON FUNCTION <قائمة RPC من 05> TO authenticated;
GRANT EXECUTE ON FUNCTION verify_certificate(text) TO anon;
```
`restore-verify` يقارن هذه الامتيازات بين المصدر والهدف (انظر ops/vps-migration.md).

## سجل التغييرات
- v0.1: المسودة الأولى.
