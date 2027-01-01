# 02: نموذج البيانات

**الاصطلاح**: كل جدول تشغيلي يحمل الأعمدة القياسية التالية دون تكرار ذكرها: `id uuid PK`، و `created_at`، و `created_by`، و `updated_at`، و `updated_by`، و `version int NOT NULL DEFAULT 1`. وتُعبَّأ بـ trigger اسمه `trg_stamp`.

**رموز الأعمدة**: `FK→t` مفتاح أجنبي، و `U` فريد، و `NN` غير فارغ، و `CK` شرط CHECK، و `IX` فهرس.

---

## 1. الهوية والصلاحيات
```mermaid
erDiagram
  auth_users ||--|| profiles : "id"
  profiles ||--o{ user_global_roles : has
  profiles ||--o{ center_memberships : has
  centers ||--o{ center_memberships : has
  profiles ||--o{ user_permission_grants : has
  permissions ||--o{ role_permissions : in
  permissions ||--o{ user_permission_grants : of
  profiles ||--o{ devices : owns
  profiles ||--o{ consents : subject
```

| الجدول | الأعمدة | القيود والملاحظات |
|---|---|---|
| `profiles` | `id` (= auth.users.id)، و `full_name` NN، و `full_name_search` (مولَّد)، و `username citext` U، و `phone` (E.164)، و `email`، و `gender` CK(m,f)، و `birth_date`، و `national_id_enc bytea` (مشفر بـ pgcrypto)، و `national_id_last4`، و `photo_path`، و `active bool` NN، و `must_change_password bool`، و `archived_at`، و `pseudonymized_at` | `username` بالصيغة `^[a-z0-9._]{4,30}$`. ومن `phone` و `email` و `username` واحد على الأقل NN. الشخص المُخفى هويته يكون `full_name` له "مستخدم #<قصير>" |
| `user_global_roles` | `user_id` FK، و `role` CK(admin, general_supervisor, secretary, hifz_supervisor, courses_supervisor, accountant)، و `granted_by`، و `granted_at` | PK(user_id, role) |
| `center_memberships` | `user_id` FK، و `center_id` FK، و `role` CK(center_supervisor, teacher, staff)، و `active`، و `valid_from date`، و `valid_to date` | U(user_id, center_id, role) where active. IX(center_id, role). CK(valid_to ≥ valid_from) |
| `permissions` | `code text PK`، و `module`، و `description_ar`، و `sensitive bool` (تصنيف؛ لا يتطلب aal2 منذ D77) | كتالوج ثابت عبر migration |
| `role_permissions` | `role text`، و `permission` FK، و `scope` CK(global, center, circle, self, children) | PK(role, permission). يعدَّل بـ migration فقط |
| `user_permission_grants` | `user_id`، و `permission` FK، و `center_id` (NULL = الكل)، و `granted_by` NN، و `reason` NN، و `expires_at`، و `revoked_at` | IX(user_id) where revoked_at is null |
| `devices` | `user_id`، و `platform`، و `app_version`، و `public_key bytea` (Ed25519)، و `fcm_token`، و `last_seen_at`، و `pending_ops_reported int`، و `revoked_at`، و `revoke_reason`، و `oldest_pending_at` | U(public_key). الكتابة عبر `register_device` و`device_heartbeat` فقط (D135)، ورمز FCM لسجل واحد في كل لحظة. و`sync_anchor_at` (F2، ف-3): وقت آخر لقطة، تضبطه `teacher_offline_snapshot` |
| `private.sync_ops` (F2، D140) | `op_id` PK، و`user_id`، و`device_id`، و`op_type`، و`status` (applied/conflict/rejected/invalid)، و`result jsonb`، و`received_at` | نتيجة كل عملية مزامنة وصلت؛ الإعادة بالمعرّف ترجعها (07 §2) |
| `sync_rejections` (F2، D140) | `op_id` U، و`user_id` (المرسل)، و`device_id`، و`center_id`، و`circle_id`، و`op_type`، و`payload`، و`work_date`، و`error_code`، و`error_details`، و`status` (open/resubmitted/dismissed)، و`handled_by/at/note`، و`resubmit_result`، و`version` | RLS مفعّل ومفروض بلا سياسات: الوصول عبر `list_sync_rejections` و`resubmit_sync_rejection` و`dismiss_sync_rejection` فقط |
| `consents` | `subject_id` FK profiles، و `type` CK(data_processing, photos, messaging)، و `version`، و `given_by` FK profiles، و `given_at`، و `withdrawn_at` | — |

## 2. الهيكل الإداري
```mermaid
erDiagram
  centers ||--o{ circles : has
  circles ||--o{ circle_teachers : has
  circles ||--o| courses : "type=course"
  centers ||--o{ students : home
  students ||--o{ enrollments : has
  circles ||--o{ enrollments : has
  profiles ||--o{ guardian_students : guardian
  students ||--o{ guardian_students : child
```

| الجدول | الأعمدة | القيود |
|---|---|---|
| `centers` | `name` U، و `code` U، و `country_code char(2)`، و `currency char(3)`، و `timezone` NN (افتراضياً `Africa/Cairo`، **قيمة توضيحية تُضبط لكل مركز**)، و `address`، و `phone`، و `active`، و `is_online boolean` (D100: مركز أونلاين بلا مقر، افتراضه false)، و `settings jsonb` | المفاتيح المعروفة في `settings`: `allow_supervisor_manage` (D4)، و `recitation_edit_days` (7)، و `sync_backdate_days` (7)، و `quantity_mismatch_alert` (D5-b)، و `max_quarters` (80) |
| `circles` | `center_id` FK NN، و `name`، و `type` CK(hifz, course)، و `gender` CK(m, f, mixed)، و `level`، و `schedule jsonb`، و `capacity`، و `active`، و `archived_at` | U(center_id, name) |
| `circle_teachers` | `circle_id`، و `user_id`، و `kind` CK(main, assistant)، و `valid_from`، و `valid_to` | حلقة نشطة لها معلم رئيسي نشط واحد بالضبط (trigger مؤجَّل). والمعلم يجب أن تكون له عضوية `teacher` نشطة في مركز الحلقة |
| `courses` | `circle_id` U FK، و `title`، و `subject`، و `start_date`، و `end_date`، و `syllabus`، و `pass_mark numeric` | الحلقة يجب أن تكون من نوع course |
| `students` | `profile_id` U FK، و `home_center_id` FK NN، و `joined_at`، و `status` CK(active, suspended, left, graduated)، و `left_at`، و `initial_level text`، و`pending_identity bool` (D225 ن-1: أُنشئ من تقرير المعلم باسم مستخدم مؤقت `tmp.NNNN` بلا هوية، «بيانات ناقصة») | — |
| `guardian_students` | `guardian_id` FK profiles، و `student_id` FK، و `relation` CK(father, mother, other)، و `is_primary` | PK(guardian_id, student_id). لكل طالب ولي أساسي واحد على الأكثر |
| `enrollments` | `student_id`، و `circle_id`، و `center_id` (منسوخ من الحلقة بـ trigger)، و `start_date`، و `end_date`، و `status` CK(active, ended, transferred) | trigger يتحقق أن الحلقة من مركز الطالب الأساسي، **أو** أن المُنشئ يملك `enrollments.cross_center` (D3). وتسجيل نشط واحد لكل (student, circle). وحد أقصى للتسجيلات النشطة لكل نوع حسب الإعداد |

## 3. المرجع القرآني (المخطط `ref`، للقراءة فقط)
| الجدول | الأعمدة | القيود |
|---|---|---|
| `ref.surahs` (كامل منذ D52: 114 سورة و6236 آية) | `number smallint PK` (1–114)، و `name_ar`، و `ayah_count`، و `first_index`، و `last_index`، و `revelation` | — |
| `ref.ayahs` | `idx smallint PK` (1–6236)، و `surah`، و `ayah`، و `page`، و `juz`، و `hizb`، و `rub` | U(surah, ayah) |
| `ref.juz` | `number PK`، و `first_index`، و `last_index` | — |
| `ref.words` | `word_id int PK`، و `ayah_idx` FK، و `position` | — |
| `ref.mushaf_lines` | `page`، و `line_no`، و `line_type` CK(ayah, surah_name, basmalah)، و `first_word_id`، و `last_word_id` | PK(page, line_no) |
| `ref.page_ayah_lines` | `page`، و `ayah_idx`، و `line_weight numeric(6,4)` | **مشتق** في migration: حصة كل آية من أسطر صفحتها، ويُستخدم لتسريع `suggest_quarters` |
| `ref.mushaf_meta` | `edition`، و `source`، و `license`، و `checksum` | لتوثيق D5-a |

## 4. الحضور والتسميع والتقدم
```mermaid
erDiagram
  students ||--o{ attendance : has
  students ||--o{ recitation_records : has
  recitation_records }o--|| circles : in
  students ||--o{ student_coverage : derived
  students ||--o{ student_surah_progress : derived
  students ||--o{ student_juz_progress : derived
  students ||--o{ student_plans : has
```

| الجدول | الأعمدة | القيود |
|---|---|---|
| `attendance` | `student_id`، و `circle_id`، و `center_id`، و `date`، و `status` CK(present, absent, late, excused)، و `note`، و `client_op_id`، و `client_recorded_at`، و `server_received_at` | U(student_id, circle_id, date) |
| `recitation_records` | `student_id`، و `circle_id`، و `center_id`، و `teacher_id`، و `date`، و `type` CK(new, consolidation, minor_review, major_review, prior)، و `start_idx`، و `end_idx`، و `quarters smallint`، و `suggested_quarters smallint`، و `quantity_source` CK(suggested, edited, manual)، و `mistakes`، و `hesitations`، و `grade` CK(excellent, very_good, good, acceptable, weak)، و `note`، و `voided_at`، و `void_reason`، و `voided_by`، و `import_job_id`، و `client_op_id`، و `client_recorded_at`، و `server_received_at`، و `observed_by`، و `source_rejection_id` U | CK(1 ≤ start_idx ≤ end_idx ≤ 6236). CK(quarters > 0). وحد `quarters ≤ max_quarters` بـ trigger من إعداد المركز. CK(void_reason NN إذا كان voided_at NN). IX(student_id, date). IX(center_id, date) |
| `student_coverage` | `student_id`، و `kind` CK(memorized, consolidated)، و `start_idx`، و `end_idx` | نطاقات مدمجة غير متداخلة. **مشتق، لا يُكتب إلا من `recompute_student_progress`** |
| `student_surah_progress` | `student_id`، و `surah`، و `status` CK(none, partial, memorized, consolidated)، و `covered_ayahs`، و `last_review_date` | PK(student_id, surah). مشتق |
| `student_juz_progress` | `student_id`، و `juz`، و `status`، و `covered_ayahs` | مشتق |
| `student_plans` | `student_id`، و `circle_id`، و `daily_new_quarters`، و `daily_review_quarters`، و `direction` CK(forward, backward)، و `target_juz`، و `valid_from`، و `valid_to` | خطة نشطة واحدة لكل طالب وحلقة |

## 5. الاختبارات والتقييم
| الجدول | الأعمدة | القيود |
|---|---|---|
| `evaluation_templates` | `name`، و `kind`، و `version int`، و `criteria jsonb`، و `grade_bands jsonb`، و `active` | U(name, version). `criteria` يُتحقق منه بـ JSON Schema في trigger |
| `exams` | `title`، و `kind` CK(juz_test, monthly, recital, khatm, course_final, course_test)، و `template_snapshot jsonb` NN، و `circle_id` أو `center_id` (واحد منهما NN)، و `center_id` (مشتق)، و `scope_start_idx`، و `scope_end_idx`، و `course_id`، و `scheduled_at`، و `examiner_id`، و `status` CK(draft, scheduled, scoring, scored, approved, reopened)، و `approved_by`، و `approved_at` | CK(approved_by ≠ examiner_id) — تعارض مهام (انظر 03) |
| `exam_results` | `exam_id`، و `student_id`، و `scores jsonb`، و `total numeric(5,2)`، و `grade`، و `passed bool`، و `notes`، و `client_op_id` | U(exam_id, student_id). `total` و `grade` و `passed` يكتبها الخادم فقط |
| `exam_reopen_log` | `exam_id`، و `reason` NN، و `by`، و `at` | — |
| `courses` (إضافات 4C) | `grade_bands jsonb` (شرائح الدورة، D90)، و `results_status` CK(open, in_review, approved)، و `results_approved_at`، و `results_note` | الرصد في `open` فقط |
| `course_assessments` | `course_id`، و `position`، و `title`، و `weight numeric(5,2)`، و `max_score` | مجموع الأوزان = 100 يُفحص عند الإرسال للاعتماد |
| `course_graders` | `course_id`، و `user_id` | من رصد درجة في الدورة؛ لا يعتمد نتائجها (D90-1) |
| `course_results_reopen_log` | `course_id`، و `actor_id`، و `reason`، و `at` | — |
| `course_grades` | `assessment_id`، و `student_id`، و `score` | U(assessment_id, student_id). CK(0 ≤ score ≤ max_score) |
| `course_results` | `course_id`، و `student_id`، و `final_score` (null حتى تكتمل درجاته)، و `grade`، و `passed` | مشتق في الخادم عند كل رصد؛ الاعتماد على مستوى الدورة (`courses.results_status`) عبر المحرك |
| `course_feedback` | `course_id`، و `student_id`، و `rating smallint` CK(1..5)، و `comment` | U(course_id, student_id) |

## 6. محرك الاعتماد
```mermaid
erDiagram
  workflow_definitions ||--o{ workflow_steps : has
  workflow_definitions ||--o{ workflow_instances : instantiates
  workflow_instances ||--o{ workflow_actions : has
```
| الجدول | الأعمدة | القيود |
|---|---|---|
| `workflow_definitions` | `entity_type` CK(request, expense, payroll_run, student_reward, certificate, data_request)، و `name`، و `conditions jsonb` (مثل `{"min_amount":0,"max_amount":5000,"currency":"EGP"}`)، و `priority`، و `active`، و `version` | يُختار تعريف واحد بالأولوية والشروط |
| `workflow_steps` | `definition_id`، و `step_no`، و `approver_permissions text[]` NN (1–5، أي واحدة منها تكفي، D83)، و `name`، و `scope` CK(entity_center, academy)، و `can_edit bool`، و `sla_hours`، و `allow_same_actor_as_previous bool`، و `skip_if_requester_eligible bool` (D87: تُتخطى عند البدء إن كان صاحب الطلب يملك صلاحيتها، ما بقيت خطوة) | U(definition_id, step_no) |
| `workflow_instances` | `entity_type`، و `entity_id`، و `center_id`، و `requester_id`، و `definition_snapshot jsonb` NN، و `current_step`، و `cycle`، و `status` CK(in_progress, approved, rejected, returned, cancelled)، و `version` | U(entity_type, entity_id) where status in (in_progress, returned) |
| `workflow_actions` | `instance_id`، و `step_no`، و `cycle`، و `actor_id`، و `action` CK(approve, reject, return)، و `comment`، و `at` | U(instance_id, step_no, cycle). **للإضافة فقط** |

## 7. الطلبيات
| الجدول | الأعمدة | القيود |
|---|---|---|
| `request_types` | `name` U، و `has_financial_value bool`، و `active` | يديرها المدير والسكرتير (هجرة 20261031000019) |
| `requests` | `number` U (مثل `REQ-2026-000123`)، و `type_id`، و `center_id` NN، و `requester_id`، و `title`، و `justification`، و `needed_by`، و `currency`، و `estimated_total`، و `status` CK(draft, in_review, returned, approved, rejected, in_execution, done, closed, cancelled) (D83: `submitted` لا تُخزَّن، فالإرسال ينقل إلى `in_review` مباشرة) | التعديل مسموح فقط في الحالتين draft و returned (`trg_request_editable`، هجرة 20261031000018). `currency` = عملة المركز. الرقم بستة أرقام للجديدة، والقائمة قبل المرحلة 7 بأربعة كما هي (D84) |
| `request_items` | `request_id`، و `item`، و `qty numeric`، و `unit`، و `est_unit_price` | CK(qty > 0) |
| `request_attachments` | `request_id`، و `file_key` U، و `file_name`، و `file_size`، و `file_mime`، و `uploaded_by` | ≤ 10 للطلبية؛ رفع وحذف في draft و returned فقط؛ الملف على قرص الخادم كالأرشيف (D67) |

## 8. الشهادات
| الجدول | الأعمدة | القيود |
|---|---|---|
| `certificate_templates` | `name`، و `kind` CK(course_completion, khatm, juz_pass, honor, ijazah)، و `title`، و `body` (بمتغيرات)، و `signatory_ids uuid[]` (بالترتيب، ≤ 4)، و `background_key`، و `active`، و `version` | الأهلية من النوع (BR-6.1) في `certificate_eligibility` (D91) |
| `signatories` | `user_id` U، و `title`، و `signature_key` (ملف على قرص الخادم، D91)، و `active`، و `deactivated_at` | لا يُقرأ الجدول من أي حساب؛ الإدارة عبر الدوال بلا مفتاح الصورة (AC-8.6) |
| `certificates` | `serial` U (`SQA-2026-000123`)، و `template_id`، و `template_version`، و `student_id`، و `center_id`، و `related_entity_type`، و `related_entity_id`، و `data_snapshot jsonb`، و `status` CK(pending_signatures, issued, revoked)، و `verify_code` U (128 بت base32)، و `pdf_path`، و `pdf_sha256`، و `seal_signature bytea`، و `key_id`، و `issued_by`، و `issued_at`، و `revoked_at`، و `revoked_by`، و `revoke_reason`، و `replaces_id` FK، و `public_name_hidden bool` | U(student_id, template_id, related_entity_id) where status ≠ revoked. CK(revoke_reason NN إذا كان revoked) |
| `seal_keys` | `key_id PK`، و `public_key bytea`، و `active_from`، و `retired_at` | المفتاح الخاص **ليس** في القاعدة |

## 9. المالية (قيد مزدوج مبسط)
```mermaid
erDiagram
  accounts ||--o{ journal_lines : posts
  journal_entries ||--|{ journal_lines : has
  journal_entries ||--o| journal_entries : reverses
  payments }o--|| journal_entries : posted_as
  expenses ||--o| payments : paid_by
  payroll_items ||--o| payments : paid_by
  student_rewards ||--o| payments : paid_by
  donations ||--|| journal_entries : posted_as
```
| الجدول | الأعمدة | القيود |
|---|---|---|
| `accounts` | `code` U، و `name`، و `type` CK(asset, liability, income, expense, equity)، و `subtype` CK(treasury, bank, fx_clearing, payable_salaries, payable_rewards, advances, general)، و `currency char(3)` NN، و `center_id`، و `parent_id`، و `active` | الخزينة = `asset/treasury` بعملة واحدة |
| `fiscal_periods` | `country_code`، و `year`، و `month`، و `status` CK(open, closed)، و `closed_by`، و `closed_at` | U(country_code, year, month) |
| `journal_entries` | `number` U، و `date`، و `currency` NN، و `description`، و `source_type`، و `source_id`، و `status` CK(draft, posted)، و `posted_by`، و `posted_at`، و `reverses_id` U FK، و `fx_rate_id` | trigger: المرحَّل لا يُعدَّل ولا يُحذف. وفترة مقفلة ترفض القيد. U(reverses_id) يمنع العكس المزدوج |
| `journal_lines` | `entry_id`، و `account_id`، و `debit numeric(14,2)`، و `credit numeric(14,2)`، و `memo` | CK(debit ≥ 0 AND credit ≥ 0 AND (debit = 0) ≠ (credit = 0)). trigger: عملة الحساب = عملة القيد. trigger مؤجَّل: Σ مدين = Σ دائن لكل قيد |
| `payments` | `source_type`، و `source_id`، و `treasury_account_id`، و `amount`، و `currency`، و `entry_id`، و `reversed bool`، و `client_op_id` | **U(source_type, source_id) where not reversed** يمنع الصرف المزدوج |
| `fx_rates` | `from_ccy`، و `to_ccy`، و `rate numeric(18,8)`، و `date`، و `source` NN، و `entered_by` | CK(rate > 0) |
| `expenses` | `number` U، و `center_id`، و `account_id` (مصروف)، و `amount`، و `currency`، و `vendor`، و `invoice_path`، و `request_id` FK، و `status` CK(draft, submitted, approved, rejected, paid, cancelled)، و `created_by` | U(request_id) where status ≠ cancelled |
| `donors` | `name`، و `phone`، و `type` CK(person, org)، و `anonymous_in_reports bool` | — |
| `donations` | `receipt_no` U، و `donor_id`، و `kind` CK(cash, in_kind)، و `amount`، و `currency`، و `in_kind_description`، و `estimated_value`، و `purpose`، و `center_id`، و `treasury_account_id`، و `date`، و `entry_id` | cash ⇒ amount NN و treasury NN |
| `reward_rules` | `name`، و `event` CK(juz_completed, khatm, exam_excellent, attendance_month)، و `amount`، و `currency`، و `center_id`، و `active` | — |
| `student_rewards` | `student_id`، و `rule_id`، و `event_ref`، و `reason`، و `amount`، و `currency`، و `status` CK(proposed, approved, rejected, paid)، و `proposed_by` | U(rule_id, student_id, event_ref) where rule_id NN |
| `employee_compensation` | `user_id`، و `center_id`، و `currency`، و `base_salary`، و `allowances jsonb`، و `valid_from`، و `valid_to` | عدم تداخل الفترات لنفس الموظف |
| `employee_advances` | `user_id`، و `amount`، و `currency`، و `installments`، و `remaining`، و `status`، و `entry_id` | — |
| `payroll_runs` | `center_id`، و `year`، و `month`، و `currency`، و `status` CK(draft, submitted, approved, posted, paid)، و `prepared_by` | U(center_id, year, month) |
| `payroll_items` | `run_id`، و `user_id`، و `base`، و `allowances`، و `bonuses`، و `deductions`، و `advance_installment`، و `net` (مولَّد)، و `status` CK(pending, paid) | U(run_id, user_id) |
| `budgets` | `center_id`، و `account_id`، و `year`، و `month`، و `amount`، و `currency` | U(center_id, account_id, year, month) |

### دفعات التوريد والسندات الجديدة

- يحمل `finance_academy_receipt_reversals` سجلًا واحدًا لكل سند إيراد أو رصيد افتتاحي للأكاديمية مع سبب العكس وتاريخه ومن نفّذه. يُصفّر المتبقي، ويربط `journal_entries.reverses_id` القيد العكسي بالقيد الأول. يُفحص الاستخدام السابق في تخصيصات الصرف والعكس ومصادر التحويل.

- يحمل `finance_academy_transfers` الصندوقين والتاريخ والمبلغين والسعر والمرجع ولقطة الأسعار والدفعات المخصومة. ترتبط حركة التحويل بدفعة الصندوق المستلم في `finance_receipts` بمصدر `transfer`، وبقيد أو قيدين في الدفاتر. يحمل `finance_academy_transfer_reversals` سجلًا واحدًا لكل تحويل مع السبب والفاعل وتاريخ العكس. يرتبط كل قيد عكسي بقيده الأصلي في `journal_entries.reverses_id`.

- يحمل مصروف الأكاديمية `finance_vouchers.center_id = null`، ويُثبت في حساب مصروفات الأكاديمية للعملة (`5400-<currency>`). يُحفظ `paid_from_academy` في السند والعكس لتحديد دفعات الصرف الأصلية. يبدأ `centers.finance_disbursement_enabled` بالقيمة `false`.

- يحدد `center_id = null` في `finance_receipts` ملكية الأكاديمية للإيراد أو الرصيد الافتتاحي. يُقيّد الإيراد في حساب إيرادات الأكاديمية (`4300-<currency>`)، ويُثبت الافتتاح غير المقيّد مقابل حقوق الملكية (`3000-<currency>`). يضمن فهرس جزئي افتتاحًا واحدًا غير معكوس لكل صندوق أكاديمية. تُستبعد الدفعة القديمة من الفهرس عند تعيين `opening_reversed`. يحمل صندوق التوريد أو الافتتاح الجديد للمركز معرّف المركز نفسه في `accounts.center_id`.

- تحمل `finance_fx_quotes` أسعار يوم واحد بوحدات كل عملة لكل دولار، وبيانات المصدر. تحمل `finance_receipts` قيمة الدفعة والمتبقي والمركز والمصدر وطريقة التحصيل ولقطة السعر، وتربط الدفعة بقيد في دليل الحسابات عند إثباتها. يسجل D206 الرصيد الافتتاحي بمصدر `opening` مع مرجع ووضع محاسبي `existing` أو `equity`، مرة لكل مركز وصندوق.
- يحتفظ `finance_vouchers` بالرقم والمرجع والمبالغ حسب العملة والحالة وتوزيع الخصم ورقم محاولة الصرف. يحفظ `finance_voucher_reversals` العكس مرة لكل محاولة مع السبب والتاريخ والمستخدم ولقطة مصادر الخصم والفاتورة السابقة. يشير `journal_entries.reverses_id` إلى القيد الأصلي لكل قيد مرتبط بالصرف. تطابق `requests.purchase_currency` عملة طلبية الشراء الجديدة. الفاتورة في `request_attachments`، ومستندات المصروف العادي في `finance_voucher_files`.
- يحفظ `finance_pay_settings` إعداد بند الراتب بتاريخ نفاذ شهري. يحفظ `finance_payroll` كشفاً واحداً لكل مركز وشهر، وتفاصيله المجمدة عند الاعتماد، ومعرّف سند صرف فريد.

## 10. المراسلات والإشعارات والأرشيف
| الجدول | الأعمدة | القيود |
|---|---|---|
| `conversations` | `type` CK(direct, circular)، و `subject`، و `center_id`، و `audience jsonb` (للتعميم) | — |
| `conversation_participants` | `conversation_id`، و `user_id`، و `can_reply bool`، و `last_read_at` | PK(conversation_id, user_id) |
| `messages` | `conversation_id`، و `sender_id`، و `body` CK(طول ≤ 10000)، و `created_at`، و `edited_at`، و `deleted_at` | — |
| `message_attachments` | `message_id`، و `path`، و `mime`، و `size` | — |
| `messaging_rules` | `from_role`، و `to_role`، و `scope` CK(same_circle, same_center, any)، و `active` | — |
| `notifications` | `user_id`، و `kind`، و `title`، و `body`، و `link` (مسار داخلي)، و `entity_type`، و `entity_id`، و `read_at`، و `created_at` | IX(user_id, created_at)، وIX جزئي لغير المقروء. الإضافة من دوال النظام وحدها (`private.notify`)؛ كل مستخدم يقرأ إشعاراته فقط (D85، هجرة 20261031000021) |
| `archive_documents` | `ref_number` U، و `category` CK(outgoing, incoming, decision, minutes, contract, other)، و `title`، و `date`، و `center_id`، و `tags text[]`، و `confidentiality` CK(public, restricted)، و `related_entity_type`، و `related_entity_id`، و `path`، و `search tsvector` (مولَّد)، و `retention_class` | IX GIN(search)، و IX GIN(title gin_trgm_ops) |

## 11. الاستيراد والمزامنة
| الجدول | الأعمدة | القيود |
|---|---|---|
| `import_jobs` | `template` CK(...)، و `template_version`، و `file_path`، و `file_sha256`، و `center_id`، و `status` CK(uploaded, validated, executed, failed, voided)، و `rows_total`، و `rows_ok`، و `errors jsonb`، و `uploaded_by`، و `voided_by`، و `void_reason` | — |
| `private.sync_ops` | `op_id uuid PK`، و `user_id`، و `device_id`، و `op_type`، و `result jsonb`، و `status`، و `applied_at` | المصدر الوحيد لعدم تكرار التنفيذ |
| `sync_rejections` | `op_id` U، و `user_id` (المرسل الأصلي)، و `device_id`، و `center_id`، و `op_type`، و `payload jsonb`، و `reason` CK(forbidden, invalid, handover)، و `details`، و `received_at`، و `resubmitted_at`، و `resubmitted_by`، و `resulting_record_id`، و `expires_at` | يُحذف بعد 90 يوماً |
| `private.sync_seq` | تسلسل `bigserial`. كل جدول قابل للمزامنة له عمود `sync_seq` يحدَّث بـ trigger | — |
| `sync_tombstones` | `table_name`، و `row_id`، و `center_id`، و `sync_seq`، و `at` | يُنظَّف بعد 30 يوماً |
| `handover_packages` | `id`، و `original_user_id`، و `device_id`، و `uploaded_by`، و `sha256` U، و `ops_count`، و `received_at` | — |

## 12. النظام والتدقيق والخصوصية
| الجدول | الأعمدة | القيود |
|---|---|---|
| `private.admin_intents` | انظر الخطة 3.4 | U(actor_id, idempotency_key, attempt) |
| `private.counters` | `scope`، و `year`، و `value` | PK(scope, year) |
| `audit.audit_log` (مقسَّم شهرياً) | `id bigserial`، و `at`، و `actor_id`، و `action`، و `entity_type`، و `entity_id`، و `center_id`، و `changed_fields text[]`، و `meta jsonb` (بلا قيم حساسة)، و `prev_hash`، و `row_hash` | للإضافة فقط |
| `audit.audit_values` (D197) | `audit_id PK` (= `audit_log.id`)، و `at`، و `old jsonb`، و `new jsonb` (منقّاة: الأسرار محجوبة والطويل مقتطع)، و `redacted_at` | خارج سلسلة الهاش؛ للإضافة فقط إلا الحجب والاحتفاظ |
| `audit.audit_partition_seals` | `partition`، و `period`، و `last_hash`، و `row_count`، و `sealed_at` | دائم |
| `audit.audit_retention_log` | `partition`، و `period`، و `seal_hash`، و `action` CK(archived, dropped)، و `archive_uri`، و `at` | دائم |
| `legal_holds` | `scope_type`، و `scope_id`، و `period_from`، و `period_to`، و `reason`، و `by`، و `released_at` | — |
| `erasure_ledger` | `subject_id`، و `action` CK(pseudonymize, delete)، و `scope`، و `request_id`، و `at` | يُنسخ خارجياً بعد كل إضافة (انظر 08) |
| `data_requests` | `subject_id`، و `requested_by`، و `type` CK(export, pseudonymize, delete)، و `status`، و `result_path` | يمر بمحرك الاعتماد |
| `settings` | `key PK`، و `value jsonb`، و `updated_by` | إعدادات عامة |
| `retention_policies` | `country_code`، و `data_class`، و `retain_days`، و `action` CK(archive, pseudonymize, delete, cold_archive) | PK(country_code, data_class). القيم في 08 §3 |

## 13. الـ triggers الأساسية
| trigger | الجداول | الوظيفة |
|---|---|---|
| `trg_stamp` | كل الجداول التشغيلية | تعبئة الأعمدة القياسية وزيادة `version` |
| `trg_center_id` | enrollments، و attendance، و recitation_records، و exams، و ... | نسخ `center_id` من الحلقة، ومنع تغييره |
| `trg_recompute_progress` | recitation_records (AFTER INSERT/UPDATE) | استدعاء `recompute_student_progress(student_id)` |
| `trg_suggest_quarters` | recitation_records (BEFORE) | حساب `suggested_quarters` في الخادم |
| `trg_journal_immutable` | journal_entries و journal_lines | منع تعديل المرحَّل وحذفه |
| `trg_journal_balanced` | journal_lines (CONSTRAINT DEFERRABLE) | التوازن لكل قيد |
| `trg_audit` | الجداول الحساسة | إضافة سطر تدقيق بسلسلة الهاش |
| `trg_sync_seq` | الجداول القابلة للمزامنة | تحديث `sync_seq`، وإنشاء tombstone عند الإلغاء |
| `trg_request_editable` | requests و request_items | التعديل في حالتي draft و returned فقط |

## سجل التغييرات
- v0.1: المسودة الأولى للمراجعة. **إضافات لم تُذكر صراحة في الخطة**: `centers.timezone` (أ1)، و `ref.page_ayah_lines` (تسريع)، و `exam_reopen_log`، و `course_results`، و `fiscal_periods` لكل بلد، و `handover_packages`، و `legal_holds`، و `data_requests`. كلها تخدم متطلبات في الخطة ولا تغير سلوكها.
- 2026-10-31 (D82): رقم الهوية في `profiles.national_id_enc` (نص `v1:` مشفر AES-256-GCM في خادم التطبيق، bytea) و`profiles.national_id_last4`؛ و`staff_details.national_id` و`student_details.national_id` نصيان قديمان يُحذفان بعد التحويل.

- 2026-11-16 (D108): `monthly_reports.lessons_done text` (≤1000) و`monthly_reports.meetings_count int` (0..31)، كلاهما اختياري (هجرة `20261117000001`).
- 2026-11-18 (D124، D125): `letters` (النوع `circular|letter|minutes`، والحالة `draft|issuing|issued|cancelled`، والرقم والتاريخ ورمز التحقق والختم، و`meta jsonb` لحقول المحضر: `meeting_date, start_time, end_time, place, attendees[{name,user_id?}], absentees[{name}], agenda[], decisions[{x,owner?,due?}]`)، و`letter_signers` و`letter_recipients`؛ فهارس `letters_kind_status_idx` و`letter_recipients_user_idx` و`letter_signers_user_idx` (هجرتا `20261118000005` و`20261118000007`).
- 2026-11-19 (D126): `user_signatures` (`user_id` مفتاح، `signature_key`، `legacy`، `uploaded_at`، `disabled_at/by/reason`)، RLS بلا أي منح؛ و`signatories.signature_key` مرآة يضعها trigger من التوقيع الصالح لصاحبه.
- 2026-11-19 (D127): `profiles.honorific text` (1..30، بلا أرقام) و`letter_signers.honorific text`؛ ونسخة موقّعي الشهادة (`template_snapshot.signatories[].honorific`) يملؤها trigger عند الطلب أو الموافقة.
- 2026-11-19 (D128): `hifz_programs` (code، name، measure quran|book|pages، book_title، book_pages، active، position)؛ `enrollments.program` و`student_program_progress.program` و`student_work.program` مراجع إليه، و`circles.programs` يُتحقق منه بـtrigger؛ `enrollments.course_program_id` (دورة الكتالوج)؛ `enrollment_program_log` (from/to/source/changed_at/by). `student_details.curriculum` موقوف.
- 2026-11-30 (D229): `circles.programs` لحلقة التحفيظ تضبطه القاعدة = `private.hifz_circle_programs()` (برامج التحفيظ النشطة بلا `course_program_id`)، بـtrigger على الحلقات وآخر على `hifz_programs`؛ ولا يُحدَّد لكل حلقة.
- 2026-11-30 (D231): `private.rakeeza_settings` (صف واحد: `base_url`، `anon_key`، `key_enc/key_last4/key_set_at/key_set_by`، `center_id`، `enabled`، `last_seq`، `cursors jsonb`، قفل `running_run/running_since`)، و`private.rakeeza_links (kind teacher|section|student|enrollment|attendance، rakeeza_id، sufraa_id، status linked|review|skipped|create، data)`، و`private.rakeeza_runs` (التشغيلات بأعدادها وأخطائها). كلها خارج PostgREST وبلا `audit_row`. (النسخة ب 2026-12-01) في الإعدادات `schedule_freq daily|weekly|monthly` و`schedule_hour` و`schedule_dow` و`schedule_dom` و`last_scheduled_at`؛ و`rakeeza_links.kind` يضيف `attendance_hifz`، و`data->'applied'` آخر ما طُبِّق لكل حقل؛ و`rakeeza_runs.full_sync`؛ وجدول `private.rakeeza_conflicts (kind، rakeeza_id، sufraa_id، field، local، remote، reason، status open|local|remote، resolved_by/at)` بفهرس فريد للمفتوح على `(kind, rakeeza_id, field)`.
- 2026-11-19 (D129): `profiles.name_norm text generated always as (private.norm_ar_name(full_name)) stored` بفهرس `gin_trgm_ops`.
- 2026-11-19 (D130): `transfer_requests` (student، from_enrollment، from/to circle، center، program، reason، status pending|approved|rejected|cancelled|void، requested/decided by/at، decision_note)، وفهرس فريد جزئي لطلب واحد قائم للطالب.
- 2026-11-19 (D131): `letter_recipients` + `view_seconds`، `reached_end`، `pages`، `read_complete_at`، `acknowledged_at`، `ack_name`، `ack_title`، `ack_signature_key` (`read_at` = أول فتح).
- 2026-11-19 (D133): `letter_recipients` + `wa_batch`، `wa_status` (pending|queued|sending|sent|delivered|read|failed|cancelled|rejected)، `wa_sent_at`، `wa_sent_by`، `wa_delivered_at`، `wa_error` (≤300)، `wa_count`.
- 2026-11-20 (D136): `programs.short_name` (اختياري، 2–40 حرفاً): الاسم المختصر في كشف الحلقات والدورات.

## إضافة 2026-11-21 (D141): أنشطة الحلقة
- `circle_activities` (circle_id، center_id، kind، title، details، date، time_from، time_to، place، needs، status: draft|submitted|approved|returned|rejected|done_teacher|done|not_done|cancelled، submitted_at، decided_by/at، decision_note، teacher_done_by/at، teacher_report، attendees، supervisor_done_by/at، close_reason، والإصدار والطوابع والتدقيق).
- `activity_honorees` (activity_id، student_id، reason؛ المفتاح الزوج)، و`activity_photos` (activity_id، file_key، file_name، file_size، file_mime: صور فقط).
- `monthly_reports.activities jsonb`: لقطة فعاليات الشهر عند الاعتماد (مشغّل `trg_snapshot_activities`).
- `monthly_reports.sheet_unsaved jsonb` (D303): من لم يُحفظ من ملف المعلم `[{id, row, name|null, student_id|null, reason, file_name, at}]`؛ المربوط بطالب بلا اسم.
- `monthly_reports.reopened_at` و`reopened_by` و`reopen_reason` (D295): آخر إلغاء اعتماد وسببه.
- `monthly_reports.submitted_at/by` (آخر إرسال قائم)، و`returned_at/by` و`return_reason` (آخر إعادة)، و`ready_notified_at` (D314). و`monthly_report_reminders` (`circle_id`, `period`, `user_id`, `whatsapp`, `sent_by`, `sent_at`): تذكيرات من لم يُرسل، بلا قراءة مباشرة.

## إضافة 2026-11-21 (D142): كتاب الدورة
- `hifz_programs.course_program_id uuid unique` → `programs(id)`: برنامج «كتاب» يمثّل كتاب دورة الكتالوج (غير نشط في قوائم برامج التحفيظ). وتسجيلات طلاب الدورة (`enrollments.program`) تحمل رمزه، فتسجيلات القراءة (`student_work.kind = reading`) وتقدمها (`student_program_progress`) كما في برامج التحفيظ ذات الكتاب.

## إضافة 2026-11-21 (D143): صور نص الكتاب
- `letter_images` (letter_id، n رقم الصورة في النص، file_key، file_name، file_size، file_mime صور فقط، width full|half، caption ≤200؛ فريد على (letter_id, n)). وكتل `letters.body` الجديدة: `ul`، و`tbl` (rows)، و`img` (n)، و`align: center`.

## إضافة 2026-11-22 (D147): الخطة الشهرية ورقم ولي الأمر
- `student_details.guardian_phone` (E.164، اختياري).
- `student_month_plans` (student_id، month أول الشهر، quarters 0..2400، set_by، set_at؛ المفتاح (student_id، month)): صف مستقل لكل شهر، والخطة السارية لشهر = آخر صف شهره لا يتجاوزه (`private.student_plan_for`). القراءة لمن يقرأ الطالب، والكتابة عبر `save_student` (وغلافها `teacher_save_student`) وحدها؛ `set_student_details` حُذفت (D175). نُقلت إليه خطط `student_details` كما هي، ويبقى الحقلان القديمان متزامنين.

## إضافة 2026-11-22 (D146): ملخص ولي الأمر بواتساب
- `guardian_wa_queue` (student_id، circle_id، center_id، work_date، due_at، status pending|sending|sent|failed|cancelled، requested_by، phone، batch، attempts، claimed_at، sent_at، error): فهرس فريد لطالب واحد في pending أو sending (الدمج). بلا قراءة أو كتابة مباشرة؛ عبر الدوال وحدها.
- `app_settings` بمفتاح `guardian_wa`: `{enabled, delay_minutes, batch_max}`.

## إضافة 2026-11-22 (D148): بصمة رقم الهوية
- `profiles.national_id_hash` (64 خانة hex، HMAC-SHA256 بمفتاح فرعي من مفتاح الهوية، يُحسب في خادم التطبيق): فهرس فريد `(account_kind, national_id_hash)`. غير ممنوح لـ `authenticated`.

## إضافة 2026-11-23 (D160): طبقة الصلاحيات فوق المصفوفة
- `role_permission_overrides` (role، permission، mode grant|revoke، scope global|center للمنح فقط، note، updated_by، updated_at؛ مفتاح role+permission). دور `admin` خارج القيد. لا يعدّل `role_permissions` المولَّد.
- `user_permission_denials` (user_id، permission، reason، created_by، created_at): سحب فردي يغلب الدور والمنحة.
- `role_hidden_screens` (role، screen) و`user_screen_overrides` (user_id، screen، hidden): ظهور الشاشات؛ `screen` من `private.screen_codes()` (يطابق `apps/web/lib/screens.ts`). البذرة: (`secretary`، `students`) من D159.
- العرض `private.role_permissions_eff` = المصفوفة ناقص المسحوب زائد الممنوح، وهو ما تقرؤه فحوص الصلاحية كلها.

### D185 (2026-11-26)
- `student_attendance.status` حالتان: `present | absent` (حُوِّل `late/excused` إلى `present`)، ومشغّل يحوّل قيم النسخة المثبتة.
- `student_attendance.missed text[]` (افتراضي `{}`، ضمن `new_memorization, review`): «لم يحفظ / لم يراجع»؛ يُمسح بالغياب، ويُسقط منه النوع حين يُسجَّل له عمل.
- (D246، spec/102) `student_attendance.activity text` (حتى 500، للحاضر فقط): «نشاط» بدل الحفظ والمراجعة، ويُسقط `missed`. وجدول `circle_day_activities` (الحلقة، التاريخ، النص؛ واحد لكل حلقة في اليوم) لنشاط الحلقة، منفصل عن فعاليات D141.
- (D244) أُزيل `trg_enrollment_state_on_attendance`، ومشغّل `trg_attendance_skip_inactive_state` يتخطى حضور المتوقف إجازةً والمنقطع من تاريخ بدء حالتهما.
- `guardian_wa_queue.requested_by` يقبل null (الملخص الشهري التلقائي).
- `app_settings`: `guardian_monthly_auto {enabled}` و`leaderboard_programs {off: {مقارنة: [برامج]}}`.

### كتالوج عروض التعلّم

يربط `private.learning_course_offers` العرض الإلكتروني بمعرّف البرنامج. يحتفظ بمسوّدة وأحدث نسخة منشورة وعداد إصدار لمنع الكتابة فوق تعديلات مسؤول آخر. تتضمن النسخة العامة الوصف والمحاور ولغة التدريس وطريقته والسعر الشهري أو المجانية. يُعرض الكود والاسم من البرنامج الحالي ما دام نشطًا.

يربط `private.learning_applications` طلب الالتحاق بملف الطالب والبرنامج. يحفظ الولي أو الطالب الذي قدّم الطلب وبريد التأكيد والسعر وقت التقديم، والمجموعة وقرار المراجعة، ومرجع الاشتراك بعد التفعيل. يسمح بطلب مفتوح واحد لكل طالب وبرنامج.

### طابور بريد اشتراكات التعلّم (D188)

`private.learning_subscription_periods` يربط الفترة الشهرية بتسجيل الطالب في الدورة أو الحلقة. يحفظ بداية الفترة ونهايتها بتوقيت القاهرة، واسم الدورة وقت التفعيل، وطريقة التفعيل ومرجع السداد عند التحقق منه، وهوية المسؤول. لكل تسجيل فترة وحيدة بالبداية نفسها، ويمنع مسار التفعيل تداخل الفترات. سجل اختبار النشر معزول عن تسجيلات الطلاب وصفحة «دوراتي».

تربط `private.learning_slots` الموعد بالدورة والمعلم مع البداية والنهاية بالتوقيت العالمي والسعة ورابط Teams. يربط `private.learning_bookings` كل مقعد بالطالب وتسجيله الإداري. تربط `private.learning_teams_hosts` حساب المعلم بمعرّف Entra. تحفظ جداول `private.learning_whatsapp_*` موافقة صاحب الرقم وتوقيته المحلي وأحداث الطابور ومحاولاتها. يبقى سجل التذكير اليدوي مطلوبًا حتى عند إلغاء الطالب حجزه وإعادته للمقعد نفسه.

- `private.subscription_confirmation_emails` يحفظ مستلم التأكيد والدورة ووقت التفعيل ومسار البوابة واللغة وحالة الإرسال. `(subscription_id, period_start)` فريد لكل فترة مؤكدة.
- `private.subscription_confirmation_attempts` يحفظ وقت حجز كل محاولة وانتهائها. يسمح القيد بمحاولة جارية واحدة لكل رسالة، وتُستخدم أوقات الحجز لحدود الخطة المجانية. تُقرأ البيانات من دوال العامل المخصصة فقط.
- 2026-11-28 (D194): لا جداول جديدة؛ دالتان لكشف طلاب الحلقة (`circle_students_roster`، `admin_fetch_circle_national_ids`) وحدث تدقيق `national_id_bulk_read`.

## إضافة 2026-11-28 (D199): حدود نص الكتاب
- لا جدول جديد للاستيراد من ملف (الملف لا يُحفظ). `private.letter_body_ok`: كتلة `tbl` حتى 300 صف و15 عموداً (كانت 50×10). `private.add_letter_image`: حتى 20 صورة للكتاب (كانت 5؛ `letter_images.n` يقبل 1–20 أصلاً). الهجرة `20261128000201_letter_import_limits.sql`.

## إضافة 2026-11-29 (D202): حقول التنسيق في `letters.body`
- لا جدول جديد. كتل `letters.body` تقبل حقولاً اختيارية: في `h`/`p`/`li`/`ul`: `r` (قطع `{x, b, u, i, s, z, c, hl}`، 400 على الأكثر ونصها ≤ 4000)، و`align` (center|right|left|justify)، و`ind` (0–4)، و`lh` (1|1.15|1.5|2)، و`lv` (1–3، للعنوان)؛ وكتلتا `hr` و`pb` (`x` فارغ)؛ وفي `tbl`: `m` (`[r, c, rs, cs]`)، و`hd: 0`، و`cs` (`{r, c, a, bg, runs}`، ونص runs ≤ 500).
- `private.letter_body_ok` يتحقق من كل كتلة بـ`private.letter_block_ok` (مفاتيح معروفة فقط) و`private.letter_runs_ok`. الهجرة `20261129000101_letter_rich_format.sql`.

## إضافة 2026-11-29 (D218): الخط واللون الحر في قطع `letters.body`
- لا جدول جديد. القطعة `{x, b, u, i, s, z, c, hl, f}`: `c` و`hl` مفتاح لون من الهوية أو `#rrggbb`؛ و`f` من `tajawal` و`naskh` و`kufi` و`cairo`. `private.letter_runs_ok` يتحقق منها بـ`private.json_hex_color`. الهجرة `20261129001501_letter_fonts_colors.sql`.

## إضافة 2026-11-29 (D221): نقل الحلقة إلى مركز آخر
- `circles.transferred_from uuid` FK إلى `circles`، وفهرس فريد جزئي (للحلقة القديمة نظير واحد على الأكثر). يُملأ في الحلقة الجديدة عند النقل، ولا يتغير `center_id` لأي حلقة أو سجل.

## إضافة 2026-12-01 (D233، spec/94): حذف الحلقة الناعم ومسح الطالب
- `circles.deleted_at timestamptz`، و`deleted_by uuid`، و`delete_reason text` (≤ 500)، بقيد `circles_deleted_is_archived`: المحذوفة `active=false` و`archived_at` غير فارغ دائماً.
- (D271) `profiles.released_identity jsonb`: القيم الأصلية (`username` و`phone` و`email` و`national_id_hash`) وأدوار الحساب وعضوياته وقت الحذف الناعم؛ تُحرَّر القيم الفريدة في الصف المؤرشف (اسم الدخول `del.<معرّف>`، والباقي NULL) فيمكن إنشاء حساب بها من جديد، وتعيدها `users.restore`.
- `private.circle_deleted_enrollments (circle_id, enrollment_id)` PK مركّب، بحذف متتالٍ مع الحلقة والتسجيل: التسجيلات التي أنهاها الحذف الناعم لتُعاد عند الاستعادة.
- `admin_intents.operation` يقبل `students.erase`.
- الطالب الممسوح مع استثناء (شهادة صادرة أو مكافأة معتمدة) يبقى صفه في `students` (`status=left`) وملفه في `profiles` باسم «طالب محذوف» بلا أي بيانات و`pseudonymized_at` (القيد القائم يسمح بلا معرّف دخول)؛ وبلا استثناء يُحذف الصفان.

## إضافة 2026-12-01 (D235، spec/96): الحلقة المحذوفة والركيزة
- `circles_hifz_name_key` فريد على `(center_id, name)` لحلقات التحفيظ **غير المحذوفة** (`deleted_at is null`).
- رابط شعبة الركيزة لحلقة محذوفة: `status = review` و`sufraa_id = null` و`data.unlinked_circle` = الحلقة المحذوفة (للاستعادة).

## إضافة 2026-12-01 (D236، spec/97): نوع شعبة الركيزة
- `private.rakeeza_settings.program_types jsonb` (افتراضي `{}`): نوع كل برنامج اختاره المدير (`program_id` ← `hifz` أو `course`).
- `rakeeza_links.data` للشعبة: `target_type` (`hifz`/`course`) إن اختاره المدير، و`previous_circle` و`reason` بعد تغيير نوع المربوطة حتى تُنشأ، و`admin_skip` لتخطٍّ بقرار المدير.
## إضافة 2026-12-01 (D237، spec/98): فترات برنامج الطالب
- `enrollment_program_periods` (المفتاح `(enrollment_id, valid_from)`، و`program` و`course_program_id` و`student_id` و`set_by` و`set_at`)؛ تُحذف بحذف التسجيل أو الطالب، ومدقَّقة، ويقرؤها من يرى الطالب.
- `enrollments.program` يبقى البرنامج النافذ اليوم، وتطابقه مهمة `apply-scheduled-programs` كل ساعة. و`enrollment_program_log` باقٍ كما هو.
- (D243، spec/100) `enrollments.attendance_state` CK(regular, paused, lapsed) افتراضي `regular`، و`pause_reason` CK(temporary, intermittent) (إلزامي للمتوقف فقط)، و`expected_return` (إلزامي للإجازة المؤقتة فقط)، و`state_since`، و`state_manual_at`. و`enrollment_state_log` (التسجيل، والطالب، والحلقة، والمركز، ومن/إلى، و`source` CK(manual, auto, attendance, monthly_end)، والسبب، و`indicator jsonb`، ومن غيّر، ومتى)، يُحذف تتابعياً مع التسجيل، وإشعارات `enrollment_state` تُحذف مع تسجيلها (D233).
- (D243، spec/100 المرحلة ب) `enrollment_state_log.notified_at` (التغيير التلقائي ينتظر الإشعار اليومي). ومشغّل `trg_enrollment_state_on_attendance` على `student_attendance` يعيد المنقطع والمجاز «مسجّلين» بأول حضور بعد بدء حالتهما. ومهمة `enrollment-state-tick` (cron يومي 21:00 UTC). وحدود المركز في `centers.settings`: `enrollment_intermittent_min_rate` (50) و`enrollment_lapse_months` (1).
- (D243، المرحلة د) `private.enrollment_state_at(enrollment, date)` و`private.attendance_counted(student, circle, date, status)` و`private.circle_member_state(circle, student, date)`؛ `circle_month_movement` يضيف `paused` و`lapsed`، وصف `get_circle_month_export` يضيف `state`.
- (D243، ق-7) `private.enrollment_state_settings` (صف واحد: `notify_from date`، 2027-01-01) و`private.enrollment_state_notify_on(center)`.
- (D245، spec/101) `circles.recording_mode` CK(daily, weekly) افتراضي `daily`، و`recording_mode_since`. و`weekly_attendance` (الطالب، والحلقة، والمركز، و`week_start`، و`week_end` = البداية + 6، و`days_present`، و`days_absent`، والملاحظة، و`client_op_id`، والإصدار)، فريد (الطالب، الحلقة، `week_end`)، ويُمسح مع الطالب (D233).
- (D276، spec/115) `circles.has_current_surah` (فارغ = تلقائي: كل الدورات عدا التفسير). وجدول `course_week_records` (الحلقة، والمركز، والأسبوع، و`lessons`، و`current_surah` 1–114، و`sessions_count` 1–7، والإصدار)، فريد (الحلقة، `week_end`)؛ وحضور الطلاب يبقى في `weekly_attendance`. ومشغّل يجعل الدورة الجديدة `weekly` عدا مركز الركيزة.
- 2026-12-07 (D250، spec/105): `course_results.exam_date` و`passed_enrollment_id` (التسجيل الذي أنهاه النجاح) وقيد `theory_mark <= 100`؛ `hifz_programs.has_exam` و`exam_pass_mark`؛ جدول `program_exam_results` (enrollment_id، student_id، program، mark 0–100، pass_mark، passed، exam_date، next_program، notes، recorded_by)؛ ومصدر `exam` في `enrollment_state_log.source`.
- 2026-12-08 (D252، spec/106): لا أعمدة جديدة؛ هجرة دوال فقط (انظر 05-api-contracts). `private.program_separation_impact()` تقرير للقراءة، و`private.apply_program_separation(p_keep_completions)` يشغّله المشغّل بعد قرار المالك (الدالتان بلا منح لأحد).
- 2026-12-09 (D258، spec/109): `course_results.source_exam_id` (اختبار «نهائي دورة» المعتمد الذي كتب الدرجة) و`exam_passed` (حكم اللجنة).
- (D277) `staff_details`: `self_confirmed_at` (آخر تأكيد من صاحب الحساب)، و`cv_key` و`cv_name` و`cv_size` و`cv_uploaded_at` (الملف في `ARCHIVE_DIR`، والمفتاح لا يخرج للمتصفح).
- (D279) `private.view_as_sessions` (المدير، والموظف المعروض، والبداية، والانتهاء بعد ساعة، والإنهاء): جلسات «عرض ك».
- (D280) `exams.external_examiners` (أسماء أعضاء اللجنة بلا حساب). و`exam_committee` تُستعمل لاختبارات الدورات أيضاً، وعضوها فيها قد يكون من مركز آخر.
- (D282) `exams.template_id` اختياري لاختبار الدورة ذي `template_snapshot.scheme` (`full` أو `items`)؛ وزن البند فيه = درجته العظمى.
- (D283) `staff_wa_queue`: نسخة الواتساب من إشعارات مسار الاختبار (الحالة، والرقم، والدفعة، والمحاولات، والخطأ)؛ لا يقرؤها إلا الخادم.

## إضافة (spec/125)
- `profiles.teaching_kinds text[]` (`hifz`، `course`؛ الفارغ = تحفيظ).
- `course_requests`: طلب المعلم دورة (المركز، والبرنامج، والاسم، والعدد، والتاريخان، والأيام، والوقت، والحالة، و`circle_id` بعد الاعتماد). مسار `workflow_instances.entity_type = 'course_request'`.

## التقارير الإدارية (D289، D290)
- `weekly_admin_reports`: تقرير واحد لكل (`period_type` week/month/year، و`week_start`، و`scope` hifz/course/both). و`week_start` و`week_end` بداية الفترة ونهايتها أياً كانت الدورية، بقيد يوافقها. و و`summary` و`notes`، و`works` و`next_steps` (jsonb يُكتبان معاً في حفظ واحد)، و`hidden text[]` (`hifz` لقسم، و`hifz:<مركز>` لصف، و`hifz-extra` و`course-attendance` لجدول)، و`facts_at`، و`status` (draft/approved) والاعتماد و`reopen_reason` و`version`.
- `weekly_admin_report_facts`: U(report_id, kind, center_id, metric)، و`site_value` (`null` لما لا مصدر له: `sard_events` و`sard_students`)، وفي الشهري والسنوي `c_<نوع>` عدد الدورات و`g_<نوع>` خريجوها (وعدد الدورات مجموعها فلا يُخزَّن)، و`edited_value`، و`site_at_edit`، و`edit_note` والمنفذ والوقت. القيمة النهائية = `coalesce(edited_value, site_value)`. و`center_id` بلا مفتاح أجنبي عمداً (لقطة باسم المركز لا تمنع حذفه). والتدقيق لتغيّر `edited_value` وحده.
- الجدولان بلا سياسات قراءة: الوصول بالدوال فقط (05).
- `weekly_admin_report_prints` (D291): آخر طباعة من مدير القسم لكل تقرير (`printed_at`، `printed_by`، و`content` بصمة ما طُبع). جدول مستقل حتى لا تتغير `version` التقرير، ولا يُقرأ إلا بالدوال.
- `transfer_requests.kind` (D296): `transfer` نقل، أو `join` ضم طالب مركز آخر إلى دورة (بلا تسجيل ولا حلقة مصدر، و`center_id` مركز الطالب)؛ طلب ضم قائم واحد لكل طالب ودورة.
- `transfer_requests` (D300): طلب `transfer` بلا تسجيل ولا حلقة مصدر جائز بين المراكز وحدها (طالب ليست له حلقة تحفيظ الآن).

## رسائل الواتساب (D298، spec/131)
- `wa_templates`: `code` (للثابت `recording_reminder`، ولا يُحذف)، و`title`، و`body`، و`updated_by`.
- `wa_campaigns`: عملية إرسال واحدة. المعرّف يولّده المتصفح فيمنع الإرسال مرتين، ومعه العنوان والنص قبل الملء ونوع المستلمين والمرسل، و`letter_id` لطلب التوقيع.
- `wa_messages`: رسالة لكل مستلم بنصها ورقمها كما أُرسلا، و`user_id` للعامل أو `student_ids` لولي الأمر، والدفعة والحالة والخطأ. تمحو `erase_student` ما يخص الطالب منها، وهي **خارج سجل التدقيق** حتى لا يبقى الرقم فيه.
- الجداول الثلاثة بلا سياسات قراءة: الوصول بالدوال وحدها (05). وبقية الأرشيف تُقرأ من `letter_recipients` و`staff_wa_queue` و`guardian_wa_queue` و`private.learning_whatsapp_jobs` بلا نسخ.
