# 05: عقود الـ API (v0، تُجمَّد إلى v1 عند بوابة كل مرحلة)

**كتالوج التعلّم** — يعيد `learning_catalog()` عروض البرامج النشطة المنشورة للزائر عبر نقطة الدخول العامة بصلاحية المستدعي. التنفيذ المرتفع الصلاحية في `private` ولا يملك الزائر صلاحية استعمال المخطط. تُستخدم `learning_catalog_admin()` و`learning_catalog_save(p_program,p_version,p_action,p_offer)` بصلاحية إدارة الإعدادات لحفظ المسوّدة ونشرها أو إيقاف نشرها. يرفض الحفظ الإصدار القديم.

**طلبات الالتحاق** — يستخدم الحساب `learning_application_options()` لاختيار الطالب المرتبط و`learning_submit_application` لحفظ الطلب والسعر المعروض. تعرض `my_learning_applications()` الطلبات للطالب ووليه، ويستطيع مُقدّم الطلب إلغاءه قبل التفعيل. تعرض `learning_admin_applications(p_student,p_status)` قائمة المراجعة، وتتحقق `learning_review_application` من الصلاحية والانتقال المناسب قبل اعتماد المجموعة أو الرفض أو التفعيل.

**طابور بريد التعلّم (D188)** — مسار `POST /api/v1/internal/subscription-confirmations` مخصص لمؤقّت الخادم ويحمل `x-cron-secret`. يعيد `{accepted}`، أو 403 عند رفض التفويض، أو 503 عند تعطل التهيئة أو طلب SendPulse تأجيل الإرسال. تستخدم الخدمة وحدها `admin_claim_subscription_confirmation()` و`admin_finish_subscription_confirmation(p_attempt, p_status, p_provider_id, p_http_status)`. تضيف معاملة تفعيل الاشتراك التأكيد باستدعاء `private.queue_subscription_confirmation` داخل قاعدة البيانات.

**تفعيل اشتراك التعلّم (D188)** — تستدعي صفحة اشتراكات التعلّم في ملف الطالب `activate_learning_subscription(p_student, p_enrollment, p_start, p_kind, p_reference, p_email, p_language)` بصلاحيات الجلسة. تعيد الدالة معرّف الفترة، بما في ذلك عند تكرار الطلب بنفس التفاصيل. يعرض `student_learning_subscription_admin(p_student)` سجل الفترات وحالة قبول البريد لمَن يملك إدارة التسجيل في مركز الحلقة. يستخدم الطالب وولي الأمر المرتبط `my_learning_subscriptions()` عبر صفحة `/learn/my-courses`.

**الحجز وتذكيرات اللقاءات (D187–D188)** — تستخدم صفحة `/elrean/schedule` دوال `learning_schedule` و`learning_publish_slots` و`learning_book` و`learning_manage_slot` و`learning_manual_reminder` و`learning_whatsapp_preference`. تستخدم `/elrean/settings` الدالتين `learning_teams_settings` و`learning_teams_link_host` بصلاحية إدارة الإعدادات. تعيد خدمة الخادم المحمية `POST /api/v1/internal/learning-sessions` حالة تجهيز Teams وحالات المحاولات على SendWhats. تستعمل خدمة الخادم وحدها دوال حجز محاولات المزوّدين وتسجيل نتائجها.
تستخدم إعدادات المزوّدين `learning_meeting_settings` و`learning_set_meeting_provider` و`learning_link_meeting_host` بصلاحية إدارة الإعدادات. يثبت المزوّد على الموعد عند نشره. يضيف العامل حالتي `google` و`zoom` إلى نتيجة مساره المحمي، ويستخدم `admin_learning_meeting_claim` و`admin_learning_meeting_finish` على الخادم.

تستخدم `/elrean/schedule/manage` دالتي `learning_admin_schedule` و`learning_admin_publish_slots` لعرض المجموعات وإدخال الأوقات التي أكّدها المعلم. تستخدم واجهة المعلم والإدارة `learning_reschedule_slot` وتُرسل بداية ونهاية الموعد المعروض لمنع تعديل نسخة قديمة.

## 1. اصطلاحات مشتركة
- **الاستدعاء**: `POST /rest/v1/rpc/<fn>` بجسم JSON بأسماء المعاملات، وترويسة `Authorization: Bearer <jwt>`.
- **التكرار**: كل RPC تكتب بيانات تقبل `p_client_op_id uuid`. إذا تكرر المعرف لنفس المستخدم، تُرجع نفس النتيجة دون تنفيذ ثانٍ.
- **التزامن**: كل RPC تعدّل كياناً قائماً تتطلب `p_expected_version int`، وعند الاختلاف ترجع `stale_version`.
- **الأخطاء**: الرموز في [01 §5](01-architecture.md#5-صيغة-الأخطاء).
- **الحالات المرجعة**: كل RPC كتابة ترجع `{id, version, ...}` للكيان الناتج.
- **الترقيم والفرز** في دوال القوائم: `p_limit` (افتراضياً 50، وأقصى 500) و `p_cursor`.
- **الرموز في الجداول**: P = الصلاحية المطلوبة، I = يقبل `client_op_id`، V = يتطلب `expected_version`.

## 2. الهوية والهيكل الإداري
> **حالة التجميد**: الدوال الموسومة **v1** مجمّدة عند إغلاق المرحلة 2؛ أي تغيير غير متوافق يتطلب v2. بقية الدوال (`register_device` و `heartbeat` و `record_consent` و `get_pii`) ما زالت v0 إلى مراحلها.
| RPC | المعاملات | P | I | V | المخرجات وأخطاء خاصة |
|---|---|---|---|---|---|
| `me()` | — | مصادَق | | | `{profile, global_roles[], memberships[], grants[], circles[], children[], effective_permissions[], mfa_required, must_change_password}` |
| `register_device` (D135) | `p_platform (android/ios), p_app_version, p_public_key (Ed25519 32 بايت base64، لكل مستخدم على الجهاز), p_fcm_token?` | مصادَق | ✓ (بالمفتاح) | | `{device_id, revoked:false}`. `conflict{device_key_taken}` لمفتاح مستخدم آخر، `device_revoked` لجهاز ملغى. رمز FCM ينتقل من أي سجل قديم يحمله |
| `device_heartbeat` (D135، كان `heartbeat`) | `p_device, p_app_version?, p_pending_ops=0, p_oldest_pending_at?, p_fcm_token?` | مالك الجهاز | | | `{device_id, revoked, reason?}`. `revoked=true` يعني: ادفع ما يمكن ثم امحُ (07 §6). الحد الأدنى للإصدار من `/config` |
| `unregister_push` (D135) | `p_device` | مالك الجهاز | | | يمسح رمز FCM عند الخروج |
| `upsert_center` **v1** | `p_id?, p_name, p_code, p_country, p_currency, p_timezone, p_address, p_phone, p_active, p_settings, p_expected_version, p_is_online?` (D100: معامل اختياري أخير، متوافق مع v1) | `centers.manage` | | ✓ (تعديل) | `conflict{field}` للاسم أو الرمز المكرر. البلد والعملة لا يتغيران بعد أول طالب |
| `appoint_center_supervisor` **v1** (D101) | `p_center, p_user` | `centers.assign_supervisor` | | | `{center_id, supervisor_id, replaced[], changed}`. يحلّ محل المشرف الحالي. `not_found` (حساب غير طاقم)، `invalid_state{supervisor_must_be_active, center_is_not_active}`. و`set_center_membership` لمشرف ثانٍ: `conflict{center_already_has_supervisor}` |
| `next_center_code` **v1** (D100) | `p_base` | `centers.manage` | | | أول رمز شاغر: الأساس (حروف لاتينية كبيرة وأرقام و`-` و`_`، يُقصّ إلى 13، وفارغه أو أقل من حرفين = `CENTER`)، وإن وُجد أُضيف رقم أكبر (2، 3، ...) |
| `set_center_membership` **v1** | `p_user, p_center, p_role, p_active, p_valid_from, p_valid_to` | `staff.manage` أو `centers.assign_supervisor` (لـ center_supervisor) | | | `forbidden{reason}` |
| `upsert_circle` **v1** | `p_id?, p_center, p_name, p_type, p_gender, p_level, p_schedule, p_capacity, p_active, p_expected_version` | `circles.manage` (حسب النوع) | | ✓ (تعديل) | المركز والنوع ثابتان بعد الإنشاء (N24). السعة لا تقل عن عدد المسجلين |
| `assign_circle_teacher` **v1** | `p_circle, p_user, p_kind, p_valid_from, p_valid_to` | `circles.manage` | | | `invalid_state` إذا لم يكن المعلم عضواً (teacher) في مركز الحلقة. رئيسي واحد على الأكثر (N23) |
| `end_circle_teacher` **v1** | `p_circle, p_user, p_end_date` | `circles.manage` | | | — |
| `upsert_course` **v1** | `p_circle, p_title, p_subject, p_start_date, p_end_date, p_syllabus, p_pass_mark, p_expected_version` | `courses.manage` | | ✓ | `invalid_state` إن لم تكن الحلقة من نوع دورة |
| `update_student` **v1** (بدل `upsert_student`: الطالب يُنشأ عبر Admin API `users.create`) | `p_student, p_home_center, p_joined_at, p_status, p_initial_level, p_expected_version` | `students.manage` | | ✓ | تغيير الحالة إلى left أو graduated أو suspended يُنهي تسجيلاته النشطة |
| `enroll_student` **v1** | `p_student, p_circle, p_start_date, p_client_op_id` | `enrollments.manage` (+`enrollments.cross_center` لمركز آخر) | ✓ | | `conflict{already_enrolled}`، `invalid_state{circle_is_full, gender_mismatch, ...}`، `forbidden{cross_center_enrollment}` |
| `transfer_student` **v1** (D103) | `p_student, p_from_enrollment, p_to_circle, p_to_center, p_expected_version` | `enrollments.manage` داخل المركز؛ لمركز آخر `enrollments.cross_center` + `students.manage` | ✓ | | `conflict{already_enrolled}`، `invalid_state{circle_not_in_center, student_is_not_active, center_is_not_active}`، `stale_version`، `forbidden` |
| `transfer_staff` **v1** (D103) | `p_user, p_from_center, p_to_center` | `staff.transfer` على المركزين | ✓ | | `invalid_state{supervisor_must_be_replaced_first, center_is_not_active}`، `not_found`، `forbidden` |
| `set_enrollment_program` **v2** (D104، D237) | `p_enrollment, p_program, p_expected_version, p_valid_from?` | `enrollments.manage` (والتاريخ الماضي `settings.manage`) | ✓ | | `invalid_state{program_not_offered_by_circle, enrollment_already_ended}`، `validation_failed{program \| valid_from: before_enrollment}`، `forbidden{backdated_program}`، `stale_version` |
| `set_circle_programs` **v1** (D104) | `p_circle, p_programs[]` | `circles.manage` | ✓ | | `invalid_state{program_in_use}`، `validation_failed` |
| `enroll_student` (تعديل D104) | + `p_program` اختياري | كما سبق | ✓ | | + `invalid_state{program_not_offered_by_circle}` |
| `create_work` (تعديل D104) | `p_quarters` numeric حر؛ `p_kind` يقبل `reading` (صفحات 1..42 في `p_start_idx/p_end_idx`) و`tathbeet` | كما سبق | ✓ | | + `invalid_state{work_kind_not_in_student_program}` |
| `get_leaderboard` **v1** (D104) | `p_from, p_to, p_center, p_program, p_limit` | `stats.read` لمركز الطالب | | | `validation_failed{period, program}` |
| `set_ranking_weights` **v1** (D104) | `p_weights` jsonb | `settings.manage` | ✓ | | `validation_failed{weights}` |
| `end_enrollment` **v1** | `p_enrollment, p_end_date, p_status (ended أو transferred), p_expected_version` | `enrollments.manage` | | ✓ (إلزامي) | `invalid_state{enrollment_already_ended}` |
| `link_guardian` **v1** | `p_guardian, p_student, p_relation, p_is_primary` | `guardians.link` | | | ولي أمر أساسي واحد لكل طالب |
| `unlink_guardian` **v1** | `p_guardian, p_student` | `guardians.link` | | | `not_found` إن لم يكن مربوطاً |
| `record_consent` | `p_subject, p_type, p_version` | `consents.record` | ✓ | | — |
| `get_pii` | `p_profile` | `students.read_pii` | | | `{national_id}`، مع تسجيل تدقيق |

## 3. الحضور والتسميع والتقدم (v1 وفق خطة المرحلة 3 v2)
> **حالة**: الدوال التالية **v1** (مجمَّدة عند إغلاق المرحلة 3). ما أُجِّل تحتها (القسم 3-ب) كان في v0 ولم يُنفَّذ، وهو مؤجل بقرارات D35 وD36.
> كل المخرجات `jsonb`. أخطاء الصلاحية `forbidden{permission}`، والحالة `invalid_state{reason}`.

| RPC | المعاملات | P | I | V | المخرجات وأخطاء خاصة |
|---|---|---|---|---|---|
| `set_circle_schedule` **v1** | `p_circle, p_weekdays int[] (1=الإثنين..7=الأحد), p_valid_from?` | `circles.manage` | | | `{circle_id, weekdays[]}` |
| `cancel_circle_day` **v1** | `p_circle, p_work_date, p_reason` | `circles.manage` | | | `invalid_state{work_exists_on_day}`، `conflict{already_cancelled}` |
| `restore_circle_day` **v1** | `p_circle, p_work_date` | `circles.manage` | | | — |
| `record_teacher_attendance` **v1** | `p_client_op_id?` | معلم (إقرار ذاتي) | ✓ (سجل واحد/يوم) | | `{...attendance, already_recorded}`. `invalid_state{not_a_work_day, day_closed}` |
| `correct_teacher_attendance` **v1** | `p_user, p_center, p_work_date, p_status (present/absent/excused), p_reason, p_expected_version?` | `teacher_attendance.correct` | | ✓ (إن وُجد سجل) | يكتب سجل تصحيح صريحاً |
| `list_teacher_attendance` **v1** | `p_user, p_from, p_to (≤ 92 يوماً)` | ذاتي أو `teacher_attendance.read` | | | `[{date, due, status, source, derived_absence}]`، الغياب مشتق |
| `list_teacher_day` **v1** | — | معلم | | | `{date, attendance, work_enabled, circles[], cancelled_circles[]}` |
| `record_student_attendance` **v1** (موسَّع متوافقاً، D135) | `p_circle, p_items[{student_id, status (present/absent/late/excused), note?, base_version?}] (≤500), p_work_date?, p_client_op_id?` | `attendance.write`؛ اليوم السابق **كقاعدة `create_work`** (معلم الحلقة الذي أقرّ ذلك اليوم ضمن نافذة المركز، وإلا `work.record_past_day`) | ✓ (`p_client_op_id`: الإعادة ترجع المخزَّن بـ `duplicate:true`) | ✓ (`base_version` لكل طالب، اختياري) | `{circle_id, work_date, count, items[{student_id, status, version}], duplicate}`. `stale_version{student_id, version, status}` إن غيّر غيرُك الحالة. بلا `base_version` يبقى «آخر إدخال يفوز» (الويب). كقواعد `create_work` للجدولة والإغلاق وإقرار المعلم؛ لا يمنع الأعمال |
| `record_circle_activity` (D246) | `p_circle, p_text (≤500), p_students uuid[] (≥1), p_work_date?, p_client_op_id?` | `attendance.write` وقواعد `record_student_attendance` نفسها | ✓ | — | المختارون حاضرون بنشاط (`activity`)، والباقون من المسجّلين غائبون، والمتوقف إجازةً والمنقطع يُتخطّيان؛ ويُحفظ النص في `circle_day_activities`. وفي المزامنة نوع العملية `circle_activity.record`. و`delete_circle_activity(p_circle, p_work_date)` يحذفه ويبقي الحاضرين بلا نشاط. وعنصر `record_student_attendance` يقبل `activity` اختيارياً (بلا المفتاح يبقى المحفوظ، و`null` يزيله) |
| `get_student_attendance_summary` **v1** | `p_student` | `attendance.read` | | | `{days:30, present, late, absent, excused}` |
| `create_work` **v1** | `p_student, p_circle, p_kind (new_memorization/review/new_assignment), p_quarters, p_work_date?, p_start_idx?, p_end_idx?, p_note?, p_fulfills?, p_teacher?, p_client_op_id?` | `recitation.write` (+`work.record_past_day` ليوم سابق، و+`recitation.edit_any` إن كان `p_teacher` غير الفاعل، D152) | ✓ | | `{...work, progress}`. `invalid_state{teacher_attendance_required, circle_not_scheduled, circle_cancelled, student_not_enrolled_on_date, teacher_not_assigned_to_circle, invalid_assignment_reference}`، `forbidden{work.correct_closed_day}` لليوم المغلق |
| `update_work` **v1** | `p_work, p_expected_version, p_quarters?, p_start_idx?, p_end_idx?, p_clear_position?, p_note?` | `recitation.edit_own` (سجلاته) أو `recitation.edit_any` | | ✓ | يدقَّق بالقيمتين في `student_work_revisions` |
| `void_work` **v1** | `p_work, p_reason, p_expected_version` | `recitation.void` (سجلاته) أو `recitation.edit_any` | | ✓ | `invalid_state{work_is_voided}` |
| `confirm_juz_completion` **v1** | `p_student, p_carry_quarters` | `juz.confirm_completion` | | | `invalid_state{juz_not_complete}`، `validation_failed{carry_quarters, max}` |
| `set_student_start_juz` **v1** | `p_student, p_juz` | `plans.manage` | | | `invalid_state{juz_completions_exist}` |
| `close_day` **v1** | `p_center, p_work_date, p_reason, p_circle?` | `work.close_day` (حساسة) | | | `conflict{day_already_closed}` |
| `reopen_day` **v1** | `p_closure, p_reason` | `work.close_day` | | | `invalid_state{day_already_open}` |
| `list_circle_day` **v1** | `p_circle, p_work_date?` | `recitation.write` (طاقم الحلقة فقط) | | | `{circle, date, attendance_required, scheduled, cancelled, closed, students[{program, program_info, program_progress, progress, attendance{status, note, version}, work[], open_assignments[]}]}` (`version` أُضيف بـ D135) |
| `get_student_progress` **v1** | `p_student` | `recitation.read` | | | `{progress, completions[], last_7_days, last_review_date, open_assignments[]}` |
| `list_student_work` (D135) | `p_student, p_limit=30 (≤100), p_cursor?` | `recitation.read` | | | `{items[{id, work_date, kind, quarters, start_idx, end_idx, note, program, circle_id, cursor}], next_cursor}`: الأحدث أولاً، بلا الملغى، مؤشر (التاريخ، وقت الإدخال، المعرّف) (M5) |
| `list_student_work` (D-TBD، spec/106) | يضيف `p_program?` | `recitation.read` | | | يقصر السجل على برنامج واحد (`hifz` يشمل ما بلا برنامج) |
| `next_work_start` (D-TBD، spec/106) | `p_student, p_program default 'hifz'` | `recitation.read` | | | نقطة البداية من آخر عمل في البرنامج المطلوب (حلّت محل التوقيع بمعامل واحد، والاستدعاء القديم يعمل بالافتراضي) |
| `private.program_separation_impact()` (D-TBD، spec/106) | — | للمشغِّل وحده (لا يُمنح لأحد) | | | أثر الفصل قراءةً فقط: الأرباع وعدد الأجزاء قبل وبعد، والإتمامات التي ستُحذف أو تفقد تأكيدها |
| `private.apply_program_separation(p_keep_completions)` (D-TBD، spec/106) | `boolean` | للمشغِّل وحده (لا يُمنح لأحد) | | | يعيد حساب المتأثرين بعد قرار المالك؛ `true` يُبقي الإتمامات القائمة بتأكيدها |
| `circle_work_history` (D-TBD، spec/106) | `p_circle, p_students, p_limit=12, p_before?` | `recitation.read` | | | سجل أعمال عدة طلاب في طلب واحد؛ برنامج كل طالب من تسجيله النشط في تلك الحلقة |
| `my_exams_to_score` (D135) | `p_limit=20 (≤100), p_cursor?` | المُختبِر المعيَّن أو `exams.score` في المركز | | | `{items[{id, title, kind, status, scheduled_at, circle, candidates, scored, cursor}], next_cursor}`: حالة «الرصد» فقط، مؤشر (الموعد، المعرّف) |
| `import_student_work` **v1** | `p_center, p_file_sha256, p_rows[{row, username, circle, work_date, kind, quarters, note}], p_dry_run=true, p_allow_duplicate_file=false` | `work.record_past_day` | | | `{applied, errors[{row, code, reason}], job_id?, count}`. تطبيق ذري |
| `import_teacher_attendance` **v1** | `p_center, p_file_sha256, p_rows[{row, username, work_date, status}], p_dry_run=true, p_allow_duplicate_file=false` | `teacher_attendance.correct` | | | كما سبق |
| `void_import` **v1** | `p_job, p_reason` | صلاحية نوع الاستيراد | | | `{...job, affected_rows}` |

### 3-ب. مؤجل (v0 لم يُنفَّذ، لا يُحذف)
| RPC | سبب التأجيل |
|---|---|
| `record_attendance` (حضور الطلاب، شكل v0 بـ client_op_id لكل عنصر وbase_version) | استُبدل بـ `record_student_attendance` (D43)؛ و`p_client_op_id` و`base_version` أُضيفا إليه بـ D135 (معرّف واحد للدفعة لا لكل عنصر) |
| `suggest_quarters` و`record_recitation` و`update_recitation` و`void_recitation` | استُبدلت بـ `create_work` و`update_work` و`void_work`؛ الاقتراح التلقائي مؤجل بـ D36 |
| `upsert_plan` | الخطط خارج 3C (v2)، تعود لاحقاً |
| `sync_push` / `sync_pull` وما يتبعهما | مرحلة الهاتف (D35) |

### 3-ج. العقود القديمة (v0) كما كُتبت للمرجع
| RPC | المعاملات | P | I | V | المخرجات وأخطاء خاصة |
|---|---|---|---|---|---|
| `record_attendance` | `p_circle, p_date, p_items: [{student_id, status, note, client_op_id, client_recorded_at, base_version?}]` | `attendance.write` | ✓ لكل عنصر | ✓ لكل عنصر | `[{student_id, result: applied/duplicate/conflict/rejected, row}]`. يرفض التاريخ خارج النافذة (`recitation.backdate`) |
| `quran_index` **v1** | `p_surah, p_ayah` | مصادَق | | | الفهرس العام (1–6236) أو null إن كانت الآية خارج السورة (D52) |
| `teacher_attendance_report` **v1** | `p_center?, p_type?, p_from, p_to` | `teacher_attendance.read` لكل مركز | | | تجميع حضور المعلمين (أيام العمل، حاضر، معذور، غائب مشتق، لم يُحسم) في فترة ≤ 92 يوماً (D56) |
| `student_attendance_report` **v1** | `p_center?, p_circle?, p_type?, p_from, p_to` | RLS (`attendance.read`) | | | تجميع حضور الطلاب لكل طالب ولكل يوم في فترة ≤ 92 يوماً (D56) |
| `get_ui_template` **v1** | — | مصادَق | | | قالب التصميم المعتمد: `classic` أو `figma` (D60) |
| `set_ui_template` **v1** | `p_template` | `settings.manage` | | | تغيير قالب التصميم، مدقَّق (D60) |
| `set_circle_type` **v1** | `p_circle, p_type` | `circles.manage` على النوعين | | `invalid_state` (`circle_has_work_records`, `circle_has_exams_of_other_kind`) | تغيير تصنيف الحلقة بين hifz وcourse (D64) |
| `upsert_program` **v1** | `p_id?, p_name, p_type, ...` | `circles.manage` عامة على النوع | | `conflict` (name) | إنشاء/تعديل برنامج في الكتالوج (D65) |
| `set_center_program` **v1** | `p_center, p_program, p_allowed` | `circles.manage` عامة | | | السماح لمركز بتنفيذ برنامج أو سحبه (D65) |
| `create_circle_from_program` **v1** | `p_center, p_program, p_name?, p_capacity?` | عامة، أو `circles.manage` للمركز مع برنامج مسموح | | `forbidden` (`program_not_allowed_for_center`) | فتح حلقة/دورة فعلية من برنامج (D65) |
| `create_document` **v1** | `p_category, p_title, p_doc_date, p_summary, p_tags, p_audience, p_center, p_file_*` | المحاضر: المدير/السكرتير؛ التعاميم والخطط: + المشرف العام | | | تسجيل وثيقة بعد رفع ملفها عبر `POST /api/v1/archive/upload` (D67) |
| `set_document_status` **v1** | `p_id, p_status` | كما سبق | | | أرشفة وثيقة أو إلغاء أرشفتها (D67) |
| `create_request` **v2** | `p_center, p_title, p_justification, p_needed_by, p_priority, p_items, p_submit = true, p_type?` | عضو في المركز | | `invalid_state` (`no_workflow_definition`) | مسودة (`p_submit = false`) أو إرسال يبدأ مسار الاعتماد (D83) |
| `save_request` / `resubmit_request` / `cancel_request` | `p_id, p_title, p_justification, p_needed_by, p_items, p_submit` | صاحب الطلب أو مشرف مركزه | | `invalid_state` (`request_not_editable`) | تعديل المسودة أو المُعادة وإرسالها، أو إلغاؤها |
| `decide_request` **v2** | `p_id, p_decision (approved/returned/returned_prev/rejected), p_note` (`returned_prev` للخطوة السابقة، D89) | من يتصرف في الخطوة الحالية (`act_on_approval`) | | `forbidden` (`sod_*`)، `invalid_state` | قرار الخطوة الحالية؛ الاعتماد الأخير يجعلها `approved` |
| `review_update_items` **v2** | `p_id, p_items` | من يتصرف في الخطوة الحالية إن سمحت بالتعديل (`can_edit`: خطوة الإدارة) | | `forbidden` | تعديل الكمية والسعر المعتمدين |
| `start_request_execution` / `mark_request_fulfilled` | `p_id, p_note?` | `requests.execute` أو الإدارة (كما في D67) | | `invalid_state` | `approved` ← `in_execution` ← `done` |
| `my_notifications` / `unread_notification_count` / `mark_notifications_read` | `p_limit?` / — / `p_ids? (null = الكل)` | المستخدم نفسه | | | الإشعارات داخل التطبيق (D85)؛ و`messages_signal` يحمل `notifications` و`notif_latest` للتحديث الحي |
| `request_progress` | `p_ids uuid[]` (≤ 200) | من يرى الطلبية | | | الخطوة الحالية وعدد الخطوات واسمها والتصعيد لكل طلبية قيد الاعتماد (D86) |
| صفحة `/request-print/{id}` | — | من يرى الطلبية (RLS) | | | نسخة PDF على ورق الأكاديمية (D86)، بسطر «معتمد من: الصفة (الاسم)» (D88)؛ و`get_workflow` يحمل `actor_title` لكل إجراء |
| `save_request_type` / `set_request_type` | `p_id?, p_name, p_has_financial_value, p_active` / `p_id, p_type` | المدير والسكرتير / صاحب المسودة | | `conflict` (`name`) | أنواع الطلبيات (7د) |
| `POST /api/v1/requests/{id}/attachments`، و `GET`/`DELETE /api/v1/request-attachments/{id}` | ملف (PDF أو Word أو Excel أو صورة، ≤ 15 م.ب) | الرفع والحذف: صاحب المسودة أو المُعادة؛ العرض: من يرى الطلبية | | `forbidden`، `validation_failed` (`too_many_attachments`) | مرفقات الطلبية (7هـ) |
| `resubmit_request` **v1** | `p_id, p_title, ..., p_items` | المقدِّم أو مشرف المركز | | `invalid_state` (`request_not_returned`) | إعادة تقديم طلبية أُعيدت للتعديل (D67) |
| `list_message_recipients` / `start_conversation` / `send_message` / `list_conversations` / `get_conversation` / `unread_message_count` **v1** | | مستخدم نشط | | `forbidden` (`recipient_not_allowed`) | المراسلات الداخلية بقواعد المستلمين المسموحين (D67) |
| `GET /api/v1/archive/{id}/file` | | قراءة السجل (RLS) | | | عرض أو تنزيل ملف وثيقة (D67) |
| `set_circle_slot_times` **v1** | `p_circle, p_times` | `circles.manage` | | `validation_failed` | أوقات من–إلى لكل يوم انعقاد (D67) |
| `circle_achievement` **v1** | `p_circle` | `circles.read` | | | مؤشر الإنجاز المحسوب ونسبة الحضور والجلسات (D67) |
| `get_student_details` **v1** | `p_student` | `students.read` (الحقول الشخصية بـ `students.read_pii`) | | | بيانات الطالب الإضافية (D70) |
| ~~`set_student_details` **v1**~~ **محذوفة (D175)؛ البديل `save_student`** | `p_student, p_full_name, p_birth_date, p_gender, p_national_id, p_curriculum, p_delivery_mode, p_memorized_juz, p_whatsapp, p_plan_quarters, p_plan_month, p_ahkam` | `students.manage` | | `validation_failed` | تعديل بيانات الطالب (D70) |
| `suggest_quarters` | `p_start_idx, p_end_idx` | مصادَق | | | `{suggested_quarters, pages_touched[], detail[]}` |
| `record_recitation` | `p_student, p_circle, p_date, p_type, p_start_idx, p_end_idx, p_quarters, p_quantity_source, p_mistakes, p_hesitations, p_grade, p_note, p_client_op_id, p_client_recorded_at, p_client_suggested?` | `recitation.write` | ✓ | | `{id, version, suggested_quarters}`. أخطاء: `validation_failed` (نطاق أو أرباع)، `forbidden`، تاريخ خارج النافذة |
| `update_recitation` | `p_id, p_expected_version, p_changes{...}` | `recitation.edit_own` (صاحبه وخلال المدة) أو `edit_any` | ✓ | ✓ | — |
| `void_recitation` | `p_id, p_expected_version, p_reason` | `recitation.void` | ✓ | ✓ | — |
| `get_student_progress` | `p_student` | `recitation.read` | | | `{surahs[], juz[], coverage[], totals:{new_q, consolidation_q, review_q}, plan_vs_actual}` |
| `upsert_plan` | `p_student, p_circle, p_daily_new_quarters, p_daily_review_quarters, p_direction, p_target_juz, p_from, p_to` | `plans.manage` | ✓ | ✓ | — |
| `list_circle_day` | `p_circle, p_date` | `attendance.read` | | | شاشة المعلم اليومية: الطلاب، والحضور، وآخر تسميع، والخطة |

## 4. الاختبارات والتقييم
| RPC | المعاملات | P | I | V | ملاحظات |
|---|---|---|---|---|---|
| `upsert_evaluation_template` | `p_name, p_kind, p_criteria, p_grade_bands` | `evaluation_templates.manage` | ✓ | | كل تعديل يُنشئ إصداراً جديداً |
| `create_exam` | `p_title, p_kind, p_template_id, p_circle?, p_center?, p_scope_start_idx?, p_scope_end_idx?, p_course?, p_scheduled_at, p_examiner` | `exams.create` | ✓ | | ينسخ القالب إلى `template_snapshot` |
| `set_exam_status` | `p_exam, p_status, p_expected_version` | `exams.create` | ✓ | ✓ | الانتقالات المسموحة في 06 |
| `submit_exam_scores` | `p_exam, p_items:[{student_id, scores, notes, client_op_id, base_version?}]` | `exams.score` | ✓ | ✓ | الخادم يحسب `total` و `grade` و `passed`، ويرفض بعد `approved` |
| `approve_exam` | `p_exam, p_expected_version` | `exams.approve` (SoD-5) | ✓ | ✓ | يطلق قواعد المكافآت والأهلية للشهادات |
| `reopen_exam` | `p_exam, p_reason, p_expected_version` | `exams.reopen` | ✓ | ✓ | — |
| `set_course_assessments` | `p_course, p_items[{id?, title, weight, max_score}]` | `courses.manage` | | | تستبدل القائمة؛ المجموع ≠ 100 يُحفظ ويمنع الإرسال فقط |
| `set_course_grade_bands` | `p_course, p_bands[{min, label}]` | `courses.manage` | | | شرائح الدورة (D90) |
| `get_course_evaluation` | `p_course` | طاقم الدورة | | | المكوّنات والطلاب والدرجات والنتائج وما يحق للقارئ |
| `submit_course_results` | `p_course` | `course_grades.write` أو معلم الحلقة | | | `invalid_state`: `weights_not_100`، `grades_incomplete`؛ يبدأ مسار `course_result` |
| `reopen_course_results` | `p_course, p_reason` | `course_results.approve` | | | بعد الاعتماد |
| `my_course_results` / `get_course_feedback` | — / `p_course` | الطالب وولي الأمر / طاقم الدورة (المعلم مجمَّعاً) | | | |
| `submit_course_grades` | `p_course, p_items[{assessment_id, student_id, score}]` | `course_grades.write` أو معلم الحلقة | | | score = null يمسح؛ `score_above_max`، `student_not_in_course` |
| ~~`approve_course_results`~~ | — | — | | | استُبدل بمحرك الاعتماد (`act_on_approval`، D90-4) |
| `submit_course_feedback` | `p_course, p_rating, p_comment` | `course_feedback.submit` | ✓ | | — |

## 5. محرك الاعتماد
| RPC | المعاملات | P | I | V | ملاحظات |
|---|---|---|---|---|---|
| `submit_for_approval` | `p_entity_type, p_entity_id, p_expected_version` | صاحب الكيان | ✓ | ✓ | يختار التعريف بالشروط، وينسخه إلى `definition_snapshot`، ويُخطر معتمِدي الخطوة 1 |
| `act_on_approval` | `p_instance, p_step_no, p_expected_version, p_action, p_comment` | صلاحية الخطوة في النطاق، أو `approvals.escalated` إن صُعِّدت، مع SoD-1 و SoD-2 (SoD-3 مع الكشوف، المرحلة 9) | ✓ | ✓ | أخطاء: `invalid_state` (`wrong_step`، `workflow_not_in_progress`)، و `forbidden` (`sod_requester`، `sod_same_actor`)، و `stale_version`؛ والرفض والإعادة بسبب ≥ 3 أحرف |
| `get_workflow` | `p_entity_type, p_entity_id` | صاحب الطلب أو من يرى الكيان | — | — | الخطوات ومن اعتمد ومتى، وعلامة التصعيد، و `my_mode` (normal / escalated / null) |
| `my_pending_approvals` | `p_entity_type?` | — | — | — | ما يحق للقارئ التصرف فيه الآن، والمصعَّد معلَّم (D83) |
| `list_workflow_definitions` / `save_workflow_definition` | `p_id?, p_entity_type, p_name, p_conditions, p_priority, p_active, p_steps` | `workflows.manage` | — | — | التعديل يزيد `version`، والجاري يكمل بلقطته (AC-5.4) |
| `cancel_approval` | `p_instance, p_reason` | صاحب الطلب (قبل أي اعتماد) | ✓ | ✓ | — |
| `my_pending_approvals` | `p_limit, p_cursor` | مصادَق | | | — |
| `upsert_workflow_definition` | `p_entity_type, p_name, p_conditions, p_steps[]` | `workflows.manage` | ✓ | | ينشئ إصداراً جديداً، ولا يغير الطلبات الجارية |

## 6. الطلبيات
| RPC | P | ملاحظات |
|---|---|---|
| `save_request(p_id?, p_type, p_center, p_title, p_justification, p_needed_by, p_items[], p_expected_version?)` | `requests.create` | draft و returned فقط |
| `submit_request(p_id, p_expected_version)` | صاحبه | يستدعي `submit_for_approval` |
| `start_request_execution(p_id)` و `complete_request(p_id, p_note)` | `requests.execute` | الطلب ذو القيمة المالية يُنشئ `expense` مرتبطاً |
| `close_request(p_id, p_reason)` | `requests.execute` | — |

## 7. الشهادات
| RPC أو endpoint | P | ملاحظات |
|---|---|---|
| `request_certificate(p_template, p_student, p_related_type, p_related_id, p_client_op_id)` | `certificates.grant:<kind>` في مركز الطالب، مع SoD-6 | يفحص الأهلية والتكرار. إذا تعدد الموقّعون → `pending_signatures` عبر المسار |
| `POST /api/v1/certificates/{id}/render` | Admin API (رمز تفويض `certificates.render`) | يولّد PDF ويختمه، ثم يُكمل `issued` |
| `revoke_certificate(p_id, p_reason, p_expected_version)` | `certificates.revoke` | — |
| `replace_certificate(p_id, p_reason, p_changes)` | `certificates.revoke` + grant | إلغاء الأصلية وإصدار بديلة (`replaces_id`) |
| `verify_certificate(p_code)` | **anon** | `{status, serial, kind, display_name?, issued_at, center, revoked_reason?, sha256, key_id, seal_valid}` |
| `POST /api/v1/certificates/verify-file` | anon (مع rate limit) | رفع PDF ومطابقة الهاش |

## 8. المالية
| RPC | P | I | V | ملاحظات |
|---|---|---|---|---|
| `post_journal_entry(p_date, p_currency, p_description, p_lines[{account, debit, credit, memo}])` | `finance.post_entry` | ✓ | | توازن، وعملة واحدة، وفترة مفتوحة |
| `reverse_entry(p_entry, p_reason)` | `finance.reverse` | ✓ | | U(reverses_id). يُخطر المشرف العام |
| `save_expense(...)` و `submit_expense(p_id)` | `expenses.create` | ✓ | ✓ | — |
| `pay(p_source_type, p_source_id, p_treasury_account, p_expected_version)` | `finance.pay`، مع SoD-4 | ✓ | ✓ | قفل المصدر، وحالة `approved`، و U(payments)، وكفاية الرصيد |
| `record_donation(p_donor, p_kind, p_amount?, p_currency, p_in_kind_description?, p_estimated_value?, p_purpose, p_center?, p_treasury?, p_date)` | `donations.record` | ✓ | | قيد إيراد، ورقم إيصال |
| `propose_reward(...)` و `approve_reward` عبر المسار | `rewards.propose` | ✓ | | — |
| `prepare_payroll(p_center, p_year, p_month)` | `payroll.prepare` | ✓ | | U(center, year, month) |
| `update_payroll_item(p_item, p_changes, p_expected_version)` | `payroll.prepare` | ✓ | ✓ | draft فقط |
| `post_payroll(p_run)` | `finance.post_entry` (بعد `approved`) | ✓ | ✓ | قيد استحقاق |
| `pay_payroll_item(p_item, p_treasury)` | `finance.pay` | ✓ | ✓ | عبر `pay()` |
| `record_fx_rate(p_from, p_to, p_rate, p_date, p_source)` | `fx.manage` | ✓ | | — |
| `fx_transfer(p_from_account, p_to_account, p_amount_from, p_rate_id)` | `finance.post_entry` | ✓ | | قيدان مرتبطان |
| `close_period(p_country, p_year, p_month)` | `finance.close_period` | ✓ | | — |
| `finance_report(p_kind, p_scope, p_period, p_currency?, p_convert_to?, p_rate_date?)` | `finance.read` | | | المجاميع لكل عملة. التحويل للعرض فقط |

### مسارات التوريد والسندات ورواتب المراكز

- يقرأ `finance_workflows` نطاقات المراكز ونتائج التصفية. يسجل `record_finance_receipt` الدفعة بمفتاح تكرار ويثبّت السعر من عرض مؤرّخ، أو من مصدر يدوي بصلاحية `fx.manage`. يجلب `GET /api/v1/finance/fx` الأسعار ويحتفظ بلقطة المصدر على الخادم.
- يحدد `p_center: null` في `record_finance_receipt` إيراد الأكاديمية ويُشترط له إذن القيد العام. يرشح `p_tab: academy-revenue` إيرادات الأكاديمية. يهيئ `create_finance_cashbox` خزينة المركز بالعملة المطلوبة بصلاحية القيد فيه.
- إنشاء مصروف للأكاديمية عبر `save_finance_expense` بقيمة `p_center: null`، وتصفيته عبر `finance_workflows` بقيمة `p_tab: academy-expenses`. تتضمن معاينة `pay_finance_voucher` حقل `funding_scope` لتثبيت جهة الخصم. يغيّر `set_finance_center_disbursement` جهة تمويل السندات القادمة للمركز، ويتطلب صلاحيتَي `centers.manage` و`finance.pay` العامتين.
- يقرأ `finance_academy_transfer_data` صناديق الأكاديمية وسجل تحويلاتها. تعيد `finance_academy_transfer` المعاينة عند غياب `p_operation`، وتُنفذ الحركة عند إرسال المعرف والمبلغ المستلم المتوقع `p_expected`. يتطلب فرق العملة عرضًا بتاريخ التحويل أو سعرًا يدويًا بصلاحية `fx.manage` العامة. يعكس `reverse_finance_academy_transfer` كامل التحويل بمعرّفه والسبب وصلاحية `finance.reverse` العامة. تُعاد نتيجة العكس الأصلية لإعادة الإرسال. يرفض الإجراء المبلغ الذي خُصم من الدفعة الناتجة حتى يُعاد إليها.
- يعكس `reverse_finance_academy_receipt` سند إيراد الأكاديمية بمعرّفه وسبب العكس وصلاحية `finance.reverse` العامة، ويُرفض إذا سبق استخدام الدفعة. يعيد الطلب المكرر نتيجة العكس الأولى. تُعرض حالة العكس في `receipt_reversal_metadata` من `finance_workflows`. يعكس `reverse_finance_academy_opening` دفعة افتتاح الأكاديمية بمعرّفها والسبب وفق الضوابط نفسها. تُرجع بيانات الدفعة المعكوسة قائمة قيود فارغة إذا كانت مقيّدة سابقًا من الدفاتر.
- يربط `record_finance_opening` الرصيد بالمركز والصندوق والعملة وتاريخ الافتتاح والمرجع، بمفتاح تكرار. يخصص وضع `existing` جزءًا من المتاح المقيّد سابقًا. ينشئ وضع `equity` قيدًا افتتاحيًا مقابل حساب حقوق الملكية. تُستكمل أسعار الرصيد من `record_finance_receipt` بإرسال معرّف الدفعة. لتسجيل افتتاح الأكاديمية أو استكمال سعره يُرسل `p_center: null` بصلاحية القيد العامة. تهيئ القيمة نفسها في `create_finance_cashbox` صندوق الأكاديمية للعملة المحددة عند الحاجة.
- ينشئ `save_finance_expense` المصروف، ويبت فيه `decide_finance_expense`. يعيد `pay_finance_voucher` معاينة عند غياب خطة الصرف، وينفّذ الخصم عند إعادة الخطة المطابقة وطرق الصرف. تحمل الطلبيات المخصصة للشراء `p_currency` عند الإنشاء. يسمح مسار مرفقات الطلبية لمنفّذها برفع الفاتورة بعد الصرف عبر حقل النموذج `invoice=1`. تُرفع مستندات المصروف العادي على `/api/v1/finance/vouchers/{id}/attachments`.
- يعكس `reverse_finance_voucher` محاولة صرف محددة باستخدام معرّف السند ورقم المحاولة وسبب العكس. يضيف `finance_workflows` تاريخ العكس والإجراء المتاح للسندات، وتربط معاينة الصرف وإرفاق فاتورة الشراء إجراء التأكيد بمحاولتهما.
- يدير `finance_payroll_action` كشف المركز بحسب الفترة والإصدار. يقرأ `finance_payroll_document` بيانات الكتاب المعتمد أو بيان الموظف بصلاحيات منفصلة. يدعم `/payroll-print?book=…` عرض الكتاب وتنزيله، ومع `employee=…` يعرض بياناً فردياً. يعيد `finance_my_payslips` بيانات الموظف صاحب الجلسة.

## 9. المراسلات والإشعارات والأرشيف
| RPC | P | ملاحظات |
|---|---|---|
| `allowed_recipients(p_query, p_limit)` | مصادَق | حسب `messaging_rules` |
| `start_conversation(p_subject, p_participant_ids[], p_first_message, p_client_op_id)` | `messages.send` | كل مشارك يُفحص |
| (INSERT مباشر في `messages`) | مشارك و `can_reply` | Realtime |
| `send_circular(p_subject, p_body, p_audience{roles[], center?, circle?}, p_allow_replies)` | `circulars.send` في نطاق الجمهور | التوسيع وقت الإرسال |
| `mark_read(p_conversation)` | مشارك | — |
| `archive_document(p_category, p_title, p_date, p_center?, p_tags, p_confidentiality, p_path, p_related?)` | `archive.manage` | `ref_number` تلقائي |
| `archive_entity(p_entity_type, p_entity_id, p_category)` | `archive.manage` | ينسخ ملف الكيان |
| `search_archive(p_q, p_filters, p_limit, p_cursor)` | `archive.read` | — |

## 10. الاستيراد والإحصاءات
| RPC | P | ملاحظات |
|---|---|---|
| `import_<template>(p_job, p_rows jsonb, p_dry_run bool)` | `imports.use` + صلاحية الوحدة | القوالب: students، و teachers، و enrollments، و attendance، و recitation، و exam_results، و course_grades، و donations، و expenses. المخرج `[{row, status: ok/error/duplicate_suspect, errors[]}]` |
| `void_import(p_job, p_reason)` | `imports.use` + صلاحية الإلغاء للوحدة | — |
| `get_stats(p_scope_type, p_scope_id, p_period, p_metrics[])` | `stats.read` | المقاييس: `new_quarters`، و `consolidation_quarters`، و `review_quarters`، و `surahs_memorized`، و `juz_memorized`، و `khatm_count`، و `plan_completion`، و `attendance_rate`، و `exam_pass_rate`، و `pages_fully_covered` (D5-c) |

## 11. المزامنة
| RPC أو endpoint | ملاحظات |
|---|---|
**مبني (F2، D140، [07](07-offline-sync.md) v0.2)**:

| RPC أو endpoint | ملاحظات |
|---|---|
| `POST /api/v1/sync/push` `{device_id, ops[{op_id, op_type, payload (نص JSON), signature}]}` (حتى 100) | Admin API بتوكن المعلم بلا `service_role`: يتحقق من الجهاز (غيره `not_found`، الملغى `device_revoked`) ومن توقيع Ed25519 على `op_id\nuser_id\nsha256(payload)` (الخاطئ `invalid` بسبب `bad_signature` ولا يصل للقاعدة)، ثم `apply_sync_ops`. الرد `{server_time, results[{op_id, status, row?, error?, rejection_id?}]}` |
| `apply_sync_ops(p_device, p_ops jsonb)` | لكل عملية بالترتيب: `duplicate` بالمعرّف (`sync_ops`)، وإلا الدالة الحالية في savepoint. الحالات `applied` / `duplicate` / `conflict` (`stale_version`) / `invalid` (`validation_failed` غير التاريخ، حمولة تالفة، `op_id_taken`) / `rejected` (صلاحية، `invalid_state`، `not_found`، تاريخ خارج النافذة: يُحفظ في `sync_rejections`) / `retry_later` (يوقف الدفعة، والباقي `skipped`). الأنواع: `teacher_attendance.record`، `student_attendance.record`، `work.create`، `work.update`، `work.void`، `exam_scores.submit`، والحمولة بأسماء معاملات دوالها. النافذة تمتد بالأيام منذ مرساة الجهاز بحد 14 (ف-3) |
| `teacher_offline_snapshot(p_device?)` | لقطة نطاق المعلم (07 §3)، وتضبط `devices.sync_anchor_at`. لمن له `teacher_attendance.record` لنفسه |
| `list_sync_rejections(p_status = 'open')` | المرسل يرى مرفوضاته، ومن له `sync.review` يرى مرفوضات مركزه، و`can_review` لكل بند |
| `resubmit_sync_rejection(p_id, p_expected_version, p_payload?)` | `sync.review` في مركز السجل: عمل جديد باسم المُعيد بصلاحياته (بلا نافذة إضافية)، بمعرّف جديد وبلا إصدارات الجهاز، مرة واحدة (`rejection_already_handled`)؛ وإقرار المعلم `not_resubmittable` |
| `dismiss_sync_rejection(p_id, p_note, p_expected_version)` | `sync.review`، والسبب إلزامي |

**مؤجَّل**: `POST /api/v1/sync/handover` (التسليم الآمن، ف-5). **أُلغي** (ف-2): `sync_pull` و`sync_seq` والـ tombstones.

## 12. Admin API
التعريف الكامل في [openapi.yaml](openapi.yaml). كل endpoint يتطلب `Authorization` و `Idempotency-Key`، ويمر بمسار رموز التفويض (الخطة 3.4).

| Endpoint | العملية (`operation`) | P |
|---|---|---|
| `GET /api/v1/config` | — (عام) | — |
| `POST /api/v1/users` | `users.create` | حسب نوع الحساب (staff أو student أو guardian) |
| `POST /api/v1/users/{id}/disable` | `users.disable` | `users.disable` |
| `POST /api/v1/users/{id}/enable` | `users.disable` | `users.enable` (D61) |
| `POST /api/v1/users/{id}/reset-password` | `users.reset_password` | حسب نوع المستهدف |
| `POST /api/v1/users/{id}/reset-mfa` | `users.reset_mfa` | `users.reset_mfa` (مع dual control لمدير) |
| `POST /api/v1/users/{id}/username` | `users.change_username` | `students.manage` (طالب) أو `staff.manage` (طاقم، في مراكز عضوياته الفعلية فقط). يُفحص توفر الاسم قبل Auth، ويُعاد بريد الدخول إن فشل الإكمال؛ الاسم المحجوز `409 conflict` |
| `GET /reports/export/{circle}/excel?m=YYYY-MM` | — (RPC `get_circle_month_export` بجلسة المستخدم) | `reports.export` على الحلقة (D80)؛ ملف xlsx على نموذج الأكاديمية |
| `GET /report-print/{circle}?m=YYYY-MM[&auto=1]` | — (الصفحة نفسها) | `reports.export`؛ نسخة A4 على ورق الأكاديمية للحفظ PDF |
| `PUT`/`GET /api/v1/people/{id}/national-id` | — (تفويض `authorize_national_id` بصفة المستخدم) | الكتابة: قواعد `staff.manage` بالرتبة أو `students.manage`؛ القراءة الكاملة: المدير والمشرف العام والسكرتير للطاقم، و`students.read_pii` للطالب. `{id}` حساب أو طالب. الجسم `{national_id: string|null}`؛ 422 `invalid_national_id` (D82) |
| `POST /api/v1/me/password` | — (حساب المستخدم نفسه، الهوية من التوكن) | `{current_password, new_password}`؛ `422` للكلمة الحالية الخاطئة (`wrong_current_password`) أو الكلمة نفسها، و`403 mfa_required` فقط لمن فعّل التحقق بخطوتين وجلسته aal1 (D77)؛ يُنهي الجلسات الأخرى |
| `POST /api/v1/devices/{id}/revoke` | `devices.revoke` | `devices.revoke` |
| `POST /api/v1/students/{id}/erase` (D233، spec/94) | `students.erase` | مدير النظام (`admin`) وحده. الجسم `{user_id (ملف الطالب), reason (≥3), requested_by: student\|guardian, confirm_name}`؛ يحذف حساب Auth ثم يمسح السجلات (`erase_student`). `403` لغير المدير أو للممسوح من قبل، و`422` لاسم لا يطابق |
| `POST /api/v1/certificates/{id}/render` | `certificates.render` | grant أو موقّع |
| `POST /api/v1/certificates/verify-file` | — (عام، rate limited) | — |
| `POST /api/v1/imports/{job}/execute` | `imports.execute` | كما RPC الاستيراد (للملفات الكبيرة) |
| `POST /api/v1/sync/handover` | `sync.handover` | مصادَق على الجهاز |
| `POST /api/v1/exports` | `exports.create` | صلاحية القراءة المعنية + `pii.export` إذا شمل بيانات شخصية |
| `POST /api/v1/dual-control/{intent}/approve` | الموافقة الثانية | حسب العملية |

## سجل التغييرات
- v0.1: المسودة الأولى للمراجعة.
- v1 (المرحلة 2): تجميد دوال الهيكل الإداري كما نُفِّذت. الفروق عن v0 مفصلة في [13-phase2-notes.md](13-phase2-notes.md).
- 2026-10-31 (D80): `get_circle_month_export(p_circle, p_period)` و `list_exportable_circles()`؛ حُذف `/reports/monthly/{id}/excel` و `/print`.
- 2026-10-31 (معالجة المراجعة): `/me/password` يتطلب `current_password`؛ `set_student_start_juz(p_student, p_juz, p_direction)` (D78)؛ حُذفت `set_mfa_enforcement` (D77)؛ `create_document` تتحقق من بيانات الملف؛ `get_staff_details` تعيد `pii`.

## الشهادات (المرحلة 8، D91)
| الدالة / المسار | المدخلات | الصلاحية | الأخطاء | ملاحظات |
|---|---|---|---|---|
| `certificate_candidates` | `p_template` | منحة النوع بالنطاق | | المؤهَّلون آلياً بلا شهادة قائمة |
| `request_certificate` | `p_template, p_student, p_related?, p_justification?, p_replaces?` | `certificates.grant:<نوع>` بنطاق مركز الطالب | `forbidden` (`sod_family`، `requester_is_signatory`)، `invalid_state` (`not_eligible`)، `duplicate` (`certificate_exists`)، `validation_failed` (`justification_required`) | مسار بخطوة لكل موقّع؛ بلا موقّعين ← `rendering` |
| `act_on_approval` (certificate) | — | الموقّع بعينه | | آخر توقيع ← `rendering` |
| `POST /api/v1/certificates/{id}/issue` | — | من يقرأ الشهادة | 409 إن لم تكن `rendering` | رسم PDF وختمه وإصداره مرة |
| `GET /api/v1/certificates/{id}/pdf` | — | من يقرأ الشهادة | | الملف المختوم نفسه |
| `revoke_certificate` / `set_certificate_name_hidden` | `p_cert, p_reason` / `p_cert, p_hidden` | `certificates.revoke` | `invalid_state` (`certificate_not_issued`) | BR-6.5، 6.6 |
| `save_certificate_template` / `save_signatory` / `certificate_admin_data` | … | `certificates.templates.manage` / `signatories.manage` | | بلا مفاتيح الصور |
| `POST /api/v1/signatories/{id}/signature` | ملف PNG/WebP/JPEG ≤ 2 م.ب | `signatories.manage` | | يُحفظ في مجلد التوقيعات |
| صفحة `/verify/{code}` | — | عامة | | الحالة والختم ومطابقة الملف في المتصفح |
| `list_certificates` / `certificate_detail` / `active_certificate_templates` | … | `certificates.read` بنطاقه، والأسرة للصادرة | | |

- 2026-11-16 (D108): `set_monthly_report_summary(p_report, p_lessons, p_meetings, p_expected)` (صلاحية `recitation.write` على الحلقة، المسودة فقط، `stale_version`، `validation_failed` لـ`meetings_count` خارج 0..31 أو نص فوق 1000)؛ و`import_monthly_summary(p_center, p_rows[{row, circle, period, lessons_done, meetings_count}], p_dry_run)` (صلاحية `circles.manage`، يرجع `{applied, errors[{row, code, reason}], count}`، أسباب: `circle_not_found` و`future_period` و`bad_value` و`duplicate_row_in_file` و`report_approved`)؛ و`get_monthly_report` يضيف `suggested_meetings` وحقلي `report.lessons_done`/`report.meetings_count`؛ و`get_circle_month_export` يضيف `report.lessons_done` و`report.meetings_count` و`suggested_meetings` (مفاتيح إضافية بلا كسر).
- 2026-11-18 (D124، D125): الكتب والمحاضر: `save_letter(p_id, p_kind circular|letter|minutes, p_title, p_subject, p_addressee, p_greeting, p_body, p_closing, p_issuer_line, p_signers, p_meta)` (`documents.manage` أو أمير المراكز؛ المسودة فقط؛ `validation_failed` بالحقول)، و`sign_letter`، و`letter_begin_issue` ثم `POST /api/v1/letters/{id}/issue` (الرقم «ع» للتعاميم و«م» للمحاضر)، و`send_letter(p_id, p_centers, p_management, p_users)` (أمير المراكز لمراكز مجموعته فقط: `forbidden` `center_not_in_group`)، و`cancel_letter`، و`delete_letter`؛ والقوائم `letters_page(p_group letters|minutes, p_tab inbox|outbox|issued|drafts|cancelled, p_q, p_limit≤50, p_offset)` → `{items, has_more}` بحقول مختصرة، و`letters_counts(p_group)` → `{inbox_unread, to_sign, can_write, is_manager, amir_centers}`، و`get_letter(p_id)` (الكتاب كاملاً لمن يصل إليه)، و`archive_doc_years(p_categories)`. و`GET /api/v1/letters/{id}/preview` (مسودة بلا رقم ولا ختم) و`/pdf` (يسجّل الاطلاع).
- 2026-11-19 (D126): `my_signature()` → `{has, legacy, uploaded_at, disabled, disabled_reason, can_upload}` بلا المفتاح؛ `signatures_overview()` و`disable_signature(p_user, p_reason)` (`signatories.manage`)؛ `GET|POST|DELETE /api/v1/me/signature` (صاحب الجلسة فقط؛ POST: `file` PNG/WebP/JPEG ≤ 2 م.ب و`password`؛ DELETE: `{password}`؛ 400 كلمة خاطئة، 403 `mfa_required`، 429 `rate_limited`)؛ ولخادم التطبيق `admin_set_user_signature` و`admin_signature_key_for_owner` و`admin_signature_used`. حُذف `admin_set_signature_key` و`POST /api/v1/signatories/{id}/signature`.
- 2026-11-19 (D127): `set_honorific(p_user, p_value)` (صاحبه أو `staff.manage`؛ `validation_failed` `honorific` إن تجاوز 30 حرفاً أو فيه أرقام؛ فارغ = إزالة)؛ و`save_letter` يقبل `honorific` لكل موقّع في `p_signers` (غيابه = لقب ملفه، والفارغ = بلا لقب)؛ والموقّعون في `letters_page` و`get_letter` و`letter_signer_options` والتحقق يحملون `honorific`.
- 2026-11-19 (D128): `save_hifz_program(p_code, p_name, p_measure quran|book|pages, p_book_title, p_book_pages, p_active)` (`settings.manage`؛ `invalid_state` `program_measure_fixed` و`book_pages_below_recorded`)، و`student_programs_history(p_student)` → `{enrollments[{program, program_name, measure, course_code, course_name…}], changes[], progress[]}`، و`enroll_student`/`set_enrollment_program` بأي برنامج نشط في الحلقة، و`list_circle_day` و`get_circle_month_export` يحملان `program_info {name, measure, book_title, book_pages}`، و`create_work(reading)` حدّه صفحات كتاب برنامج الطالب.
- 2026-11-19 (D130): `request_student_transfer(p_enrollment, p_to_circle, p_program?, p_reason)` (معلم الحلقة أو `enrollments.manage`؛ `forbidden` `not_your_circle`، `invalid_state` `circle_not_in_center`، `conflict` `transfer_request_pending`)، و`cancel_transfer_request(p_id)` (طالبه)، و`decide_transfer_request(p_id, p_approve, p_note?)` (`enrollments.manage` في المركز؛ الرفض بسبب؛ `transfer_request_closed`)، و`student_transfer_requests(p_student)`، و`transfer_targets(p_circle)`.
- 2026-11-19 (D131): `letter_view_ping(p_id, p_seconds≤30, p_reached_end, p_pages)` (المستلم فقط؛ يعيد حالته)، و`acknowledge_letter(p_id)` (المستلم فقط؛ `forbidden` `not_a_recipient`، `invalid_state` `letter_not_issued`؛ مرة واحدة)، و`letter_receipts(p_id)` (من يدير الكتاب)، و`my_letter_receipt(p_id)`، و`letter_recipient_options()` (لمن يكتب الكتب)، و`GET /api/v1/letters/{id}/view` (HTML للمطّلعين) و`GET /api/v1/letters/{id}/acks` (PDF للإدارة).
- 2026-11-19 (D133): `letter_wa_claim(p_id, p_mode new|pending, p_batch)` (من يدير الكتاب؛ `invalid_state` `letter_not_issued`؛ يحجز ذرياً ويعيد الكتاب والمستلمين بأرقامهم)، و`admin_letter_wa_result(p_id, p_batch, p_rejected, p_error)` و`admin_letter_wa_sync(p_id, p_batch, p_messages)` و`admin_letter_wa_open_batches(p_id)` (دور الخدمة فقط)، و`letter_receipts` + `wa_status`، `wa_sent_at`، `wa_delivered_at`، `wa_error`، `wa_count`، `wa_sent_by`. Admin API: `POST /api/v1/letters/{id}/whatsapp {mode}` → `{batch, recipients, queued, rejected}` (`503` `whatsapp_not_configured`، `409` `whatsapp_no_recipients`، `502` `whatsapp_unavailable`)، و`GET` يحدّث الحالات → `{configured, updated}`. الخدمة الخارجية: SendWhats `POST /api/v1/external/messages` و`GET /api/v1/external/batches/{batchId}` بترويسة `X-Api-Key`، و`externalId` = معرّف المستلم.
- 2026-11-20 (D136): `set_program_short_name(p_id, p_short_name)` (`circles.manage` لنوع البرنامج؛ الفارغ يمسح؛ `validation_failed` `short_name`) → `{id, short_name}`.
- 2026-11-20 (D137): `GET /reports/table/<key>/excel` و`GET /table-print/<key>` (`key`: `teacher-attendance` بـ`m,center,type`، و`student-attendance` بـ`circle,m`، و`leaderboard` بـ`from,to,center,program`، و`metrics` بـ`from,to`): بالجلسة؛ 401 بلا دخول، و403/404 لمن لا تحق له الشاشة؛ يعيد ملف xlsx أو صفحة الطباعة. لا دوال جديدة.
- 2026-11-20 (D139): `GET /api/v1/pdf?path=<مسار صفحة طباعة مع فلاترها>` → `application/pdf` (`attachment`، اسم الملف من عنوان الصفحة). المسارات المسموحة: `report-print`، `circles-list-print`، `course-results-print`، `finance-print`، `payroll-print`، `request-print`، `donation-print`، `table-print`. الأخطاء: 400 `validation_failed` (`pdf_bad_path`)، و401 `unauthenticated`، و403/404 كما في الصفحة، و429 `rate_limited` (`pdf_busy`)، و500 `internal` (`pdf_render_failed`).
- 2026-11-21 (D141): `save_activity(p_id?, p_circle, p_kind honor|competition|trip|lecture|open_day|other, p_title, p_details, p_date, p_time_from?, p_time_to?, p_place?, p_needs?, p_expected?)` (`activities.propose`؛ مسودة أو مُعادة؛ `validation_failed` `activity_date_past`)، و`set_activity_honorees(p_id, [{student_id, reason}], p_expected)` (`honoree_not_in_circle`)، و`submit_activity(p_id, p_expected)` (يُخطِر أصحاب `activities.approve`؛ وما أعدّه المشرف يُعتمد فوراً)، و`decide_activity(p_id, approve|return|reject, p_note, p_expected)` (`activities.approve`؛ `forbidden` `self_approval`؛ الملاحظة مطلوبة للإعادة والرفض)، و`cancel_activity(p_id, p_reason, p_expected)`، و`report_activity_done(p_id, p_report, p_attendees, p_expected)` (`invalid_state` `activity_not_yet`)، و`confirm_activity_done(p_id, p_expected)`، و`mark_activity_not_done(p_id, p_reason, p_expected)`، و`get_activity(p_id)` (مع `can` لكل إجراء)، و`list_activities(p_circle?)` (بلا حلقة: ما ينتظر إجرائي)، و`circle_month_activities(p_circle, p_period)` (لقطة التقرير المعتمد أو الحالية). الأخطاء العامة: `invalid_state` `activity_state`، و`stale_version`. صور الفعالية: `POST /api/v1/activities/<id>/photos` (صورة حتى 8MB، 5 على الأكثر)، و`GET|DELETE /api/v1/activity-photos/<id>`.
- 2026-11-21 (D142): `set_course_book(p_program, p_book_title, p_book_pages)` (`circles.manage` للدورات؛ برنامج من نوع دورة وإلا `invalid_state` `program_not_course`؛ الفارغ يزيل الكتاب ما لم يُسجَّل منه (`course_book_in_use`)؛ `book_pages_below_recorded`) → `{program_id, book_title, book_pages, code}`. و`create_work` في حلقة دورة: النوع `reading` فقط ومن كتابها (`invalid_state` `course_has_no_book` أو `course_has_no_work_log`). و`list_circle_day` و`get_circle_month_export` بلا تغيير في الشكل: طالب الدورة ذات الكتاب يحمل `program_info.measure = book` و`reading_from/to` و`program_percent`.
- 2026-11-22 (D152): `create_work`: `p_teacher` غير الفاعل يشترط `recitation.edit_any`، وإلا `forbidden{permission: recitation.edit_any}`. التوقيع والمخرج كما هما.
- 2026-11-30 (D222): `get_circle_month_export`: كل صف يحمل `tathbeet_from_idx` (موضع أول بداية تثبيت في الشهر) و`tathbeet_to_idx` (آخر نهاية)، أو `null` إن لم يُسجَّل للتثبيت موضع. بقية الشكل كما هو.
- 2026-11-21 (D143): `save_letter` يقبل في `p_body` كتلاً جديدة: `{t:"ul",x}`، و`{t:"p"|"h",x,align:"center"}`، و`{t:"tbl",rows:[[...]]}` (حتى 50×10، الخلية ≤500)، و`{t:"img",n}`؛ والنص في `x` يحمل `**عريض**` و`__تسطير__`. `add_letter_image(p_letter, p_file_key, p_file_name, p_file_size, p_file_mime)` → `{id, n, file_name, width, caption}` (للمسودة ممن يحرّرها؛ `too_many_letter_images`)، و`set_letter_image(p_image, p_width full|half, p_caption)`، و`delete_letter_image(p_image)` → مفتاح الملف، و`letter_images(p_letter)`. `letter_begin_issue`: `validation_failed` `letter_image_missing`. HTTP: `POST /api/v1/letters/<id>/images` (صورة حتى 8MB)، و`GET|DELETE /api/v1/letter-images/<id>`.
- 2026-11-28 (D199، spec/85): حدود `p_body` في `save_letter`: الجدول حتى **300×15** (كان 50×10)، و`add_letter_image` حتى **20** صورة (`too_many_letter_images`). HTTP جديد: `POST /api/v1/letters/import` (multipart: `file` حتى 10MB، و`letter` اختياري = مسودة يحرّرها المستخدم) → `{kind: docx|xlsx|csv|pdf, blocks: [{t:h|p|li|ul,x,align?} | {t:tbl,rows,title?,heading?} | {t:img,k}], images: [{k,ext,mime,data(base64)}], warnings: [string]}`؛ بلا `letter` لا صور ويلزم `can_write` من `letters_counts`؛ الأخطاء `401` و`403 forbidden` و`413` و`422 validation_failed` برسالة عربية. لا يُحفظ الملف، والصور يرفعها المتصفح بـ`POST /api/v1/letters/<id>/images`.
- 2026-11-21 (D144): `teacher_home(p_date?)` → `{date, circles:[{id,name,type,center,today}], enrolled, active_today, new_quarters, review_quarters}` لحلقات المعلم الحالية وحدها. `teacher_plan_progress(p_month?)` → `{month, students:[{student_id,name,circle,circle_id,plan_quarters,plan_this_month,done_quarters}]}` لطلاب حلقات التحفيظ للمعلم. `stats_metrics` يشمل الحلقات التي يملك فيها الفاعل `stats.read` بنطاق الحلقة.
- 2026-11-21 (D145): `teacher_students_overview(p_month?)` → `{month, total, enrolled, present_today, stopped, active_month, top:{new, tathbeet, review, attendance}}` (كل «top» `{student_id, name, value}` أو null؛ الحفظ والتثبيت والمراجعة بالأرباع، والحضور بالأيام) لطلاب حلقات المعلم الحالية وحدهم.
- 2026-11-22 (D147): `teacher_save_student(p_student, p_full_name, p_gender, p_program?, p_course_program?, p_whatsapp?, p_guardian_phone?, p_plan_quarters?)` → `get_student_details` (صلاحية `students.teacher_edit` على الطالب؛ الرقم الفارغ يُبقي القائم؛ الخطة لشهر اليوم). `teacher_plan_alerts(p_circle?)` → `[{student_id, name, circle_id, plan, done, alert: increase|decrease|null}]` لطلاب حلقات المعلم الحالية (التحفيظ). `student_circle_rank(p_student)` → `[{circle_id, circle, rank, total, score}]`. `get_student_details` يضيف `guardian_phone` (لمن يقرأ البيانات الشخصية) و`whatsapp_last4` و`guardian_phone_last4` و`month_plan`. `POST /api/v1/users` يقبل `circle_id` للطالب (إنشاء المعلم في حلقته). `enroll_student`: معلم الحلقة يسجّل فيها طالباً جديداً من مركزها لا تسجيل له.

- 2026-11-22 (D146): `queue_guardian_summary(p_student, p_circle, p_work_date?)` → `{id, status, due_at, work_date}` (صلاحية `recitation.write` على الحلقة؛ `invalid_state` بأسباب `guardian_wa_disabled` و`guardian_wa_no_phone` و`guardian_wa_opted_out`). `guardian_wa_status(p_circle)` → `{enabled, students:[{student_id, has_phone, status, due_at, sent_at, work_date}]}`. `guardian_wa_settings()` و`set_guardian_wa_settings(p_enabled, p_delay_minutes 10..360, p_batch_max 1..200)` (`settings.manage`). لدور الخدمة: `admin_guardian_wa_claim(p_batch)` و`admin_guardian_wa_result(p_batch, p_rejected, p_error)`. `POST /api/v1/internal/guardian-wa` بترويسة `x-cron-secret` (403 دونها، و503 بلا مفتاح SendWhats) → `{batch, sent, rejected}`.

- 2026-11-22 (D148): `teacher_save_student` تزيد `p_birth_date?, p_delivery_mode?, p_memorized_juz?, p_ahkam?, p_start_date?` (null يُبقي القائم). `get_student_details` تزيد `birth_set` و`plan_kind` (`new_memorization|reading|tathbeet|null`) و`plan_done` (أرباع الشهر الجاري). `teacher_plan_alerts` و`teacher_plan_progress` تقيسان بنوع عمل البرنامج وتشملان الدورة ذات الكتاب. `PUT /api/v1/people/{id}/national-id`: يكتبه معلم الطالب أيضاً (ولا يمسحه)، ويردّ 409 `conflict` بسبب `national_id_taken`؛ و`admin_store_national_id` تزيد `p_hash` (إلزامي مع الرقم).

- 2026-11-22 (D150): `active_month` في `teacher_students_overview` = من له في الشهر `new_memorization` أو `review` أو `reading` أو `tathbeet` (كان الحفظ الجديد وحده). الشكل كما هو.

- 2026-11-23 (D160): لمن له دور عام `admin` أو `academy_director` فقط (وإلا `forbidden`)، والسبب في `validation_failed` بأسماء `perm_*`:
  `set_role_permission(p_role, p_perm, p_state default|grant|revoke, p_note?)`، `set_role_screen(p_role, p_screen, p_hidden)`، `set_user_permission(p_user, p_perm, p_state default|grant|deny, p_reason?)`، `set_user_screen(p_user, p_screen, p_state default|show|hide)`، `permissions_profile(p_user)` → `{id, full_name, global_roles, memberships, grants, denials, effective, role_hidden_screens, user_screens}`. و`me()` تزيد `role_hidden_screens` (دور → شاشات) و`user_screens` (شاشة → مخفية؟).
- 2026-11-25 (D171): `circles_open_settings()` → `{open}`، و`set_circles_open(p_open boolean)` (`settings.manage`). ما دام `open`: `list_circle_day.scheduled` و`teacher_home.circles[].today` = الحلقة مفتوحة للرصد (لا «في الجدول»)، و`teacher_offline_snapshot.circles[].slots` أيام الأسبوع السبعة بلا تواريخ. و`student_attendance_register.days[].scheduled` و`working_days` في `get_circle_month_export` = يوم في الجدول، أو يوم أقرّ فيه معلم الحلقة وسُجّل فيه حضور أو رصد.
- 2026-11-25 (D170): `POST /api/v1/me/password` يرفض الكلمة الافتراضية (`validation_failed` بسبب `default_password`). و`POST /users` و`reset-password` يعيدان في `temporary_password` الكلمة الافتراضية إن ضُبطت ولم يكن للحساب دور عام. ولدور الخدمة: `admin_teacher_login_candidates(p_usernames, p_hashes)` → `{teachers[], usernames_taken{}, hashes_taken{}}`، و`admin_apply_teacher_login(p_actor, p_user, p_username, p_token, p_last4, p_hash)` (أسباب `actor_not_admin` و`not_an_active_teacher` و`has_global_role` و`username_taken` و`national_id_taken`). و`POST /api/v1/internal/teacher-ids` بترويسة `x-ops-secret` → `{apply, counts, rows[]}` بلا أرقام هوية.
- 2026-11-25 (D172): `GET /api/v1/app/download` (عام) → ملف `application/vnd.android.package-archive` باسم `sufaraa-app-<version>.apk`، أو 404 `not_found` إن لم يُنشر.
- 2026-11-25 (D173): `save_student(...)` بمعاملات `teacher_save_student` نفسها وصلاحية `students.edit` (و`teacher_save_student` غلاف لها)؛ `save_student_progress(p_student, p_direction?, p_start_juz?, p_last_idx?, p_memorized_juz?)` بصلاحية `students.edit_progress` → صف التقدم مع `last_idx`؛ `student_edit_rights(p_student)` → `{edit, edit_progress, pii, last_idx}`؛ و`set_student_start_juz` بلا قفل `juz_completions_exist`؛ و`teacher_app_student.plan` يحمل `last_idx`، و`locked` = بلا صلاحية تعديل الحفظ.
- 2026-11-25 (D173 م-2): `GET /circles/{id}/students-sheet` (جلسة الويب) → ملف Excel «بيانات طلاب <الحلقة>»، و`?format=json` → `{meta, rows}` للمقارنة؛ الصفوف لمن يعدّلهم المستخدم فقط (403 إن لم يكن أحد). الحفظ من المتصفح بـ`save_student` و`save_student_progress` وحفظ الهوية.
- 2026-11-25 (D173 م-3): `data_quality_summary(p_period?)` (`settings.manage`) → قوائم الإعداد و`completeness_by_circle` والمسودات (`apply_baselines` أُلغيت قبل النشر).
- 2026-11-25 (D175): حُذفت `set_student_details` (البديل `save_student`، D173). و`admin_check_teacher_login(p_actor, p_user, p_username, p_token, p_last4, p_hash)` → void لدور الخدمة وحده: شروط `admin_apply_teacher_login` كلها بلا كتابة (`forbidden{actor_not_admin}`، و`invalid_state{not_an_active_teacher|has_global_role}`، و`validation_failed`، و`conflict{username_taken|national_id_taken}`). ومسار `POST /api/v1/internal/teacher-ids` يستدعيها قبل Auth؛ وصفوفه تزيد `stage: db_check`، وحالة `needs_reconcile` (`stage: db_apply`، و`password_changed: true`، و`email_restored`) بدل `failed` بعد تغيير Auth.
- 2026-11-25 (D174): `recompute_all_progress(p_circle?)` (مدير النظام ومدير الأكاديمية) → `{by_position, by_quarters}`. و`save_student` و`save_student_progress` يرفضان لطالب له تقرير معتمد بلا `students.edit_approved` (`forbidden` بسبب `student_has_approved_report` و`months`). و`my_pending_actions` يزيد `kind: student_data`.
- 2026-11-26 (D185): `record_student_attendance` — الحالة `present | absent` (و`late/excused` تُحفظ حاضراً للنسخة المثبتة)؛ والعنصر يقبل `missed: ['new_memorization'|'review']` اختيارياً (بدونه يبقى المحفوظ)، والمخرج لكل عنصر `{student_id, status, version, missed}`؛ و`list_circle_day` ولقطة التطبيق تحملان `attendance.missed`، وحمولة ولي الأمر اليومية `missed`. `guardian_monthly_auto_settings()` و`set_guardian_monthly_auto(p_enabled)` (`settings.manage`). `get_leaderboard` يحمل `programs_off: {score|sessions|new_pages|review_pages|reading_pages|tathbeet_pages: [رموز البرامج]}`، و`set_leaderboard_programs(p_off)` (`settings.manage`؛ `validation_failed{off}`). الترويسة `x-sufraa-role: teacher` (تطبيق المعلم، وتمررها `POST /api/v1/sync/push` ومسارات الملفات) تحصر صلاحيات الجلسة بدور المعلم.
- 2026-11-26 (D186): `teacher_open_circle_options()` → `[{id, name, programs:[{id, name, gender, capacity, delivery_mode}]}]` (مراكز المعلم التي له فيها `circles.teacher_open`). و`teacher_open_circle(p_center, p_name, p_program?, p_gender?, p_level?, p_capacity?, p_programs? = ['hifz'], p_weekdays? (1..7), p_delivery_mode?, p_location?, p_meeting_link?, p_client_op_id?)` → `{id, name, center_id}` (نوعها `hifz`، والفاعل معلمها الرئيسي؛ إعادة الإرسال بالمعرّف نفسه تعيد الحلقة؛ أخطاء: `forbidden` بـ`circles.teacher_open` أو `not_a_teacher_in_center` أو `program_not_allowed_for_center`، و`conflict` للاسم، و`validation_failed`). و`teacher_find_student(p_circle, p_username?, p_hash?)` → `{found:true, student:{id, full_name, gender, last_circle, ended_on}}` أو `{found:false, reason?: in_other_circle | already_in_circle | student_inactive}` (`students.teacher_edit` على الحلقة). ومسار `POST /api/v1/circles/{id}/find-student {national_id}` يطبّع الرقم ويحسب بصمته ثم يستدعيها بصفة المستخدم. و`enroll_student`: المعلم يسجّل من لا تسجيل **نشطاً** له (كان: لا تسجيل قط).
- 2026-11-26 (D189): `get_circle_month_export` يضيف لكل صف `membership` = `{in: continuing|joined|new|from_circle|from_center|returning, from: اسم الحلقة أو المركز|null, out: transferred|left|null, to: اسم|null}`، وفي الجذر `movement` = `{start, new, from_circle, from_center, returning, transferred, left, end, prev, retained, studied_elsewhere}`. لا معاملات جديدة ولا تغيير في الصلاحية.

- (D194) `public.circle_students_roster(p_circle)` ← jsonb لطلاب الحلقة النشطين (يشترط `reports.export` على الحلقة)؛ و`admin_fetch_circle_national_ids(p_actor, p_circle)` (service_role) تعيد هويات الحلقة المشفرة وتسجّل قراءة جماعية. التقرير الجدولي `students-roster?circle=<id>` عبر `/api/v1/report-table/<key>` و`/reports/table/<key>/excel` و`/table-print/<key>`.

- (D196) `public.admin_purge_preview(p_kinds text[], p_from date, p_to date, p_center uuid?, p_circle uuid?)` ← `{items:[{kind, count, excluded, excluded_months, active}], token}`؛ و`admin_purge_rows(…نفسها)` ← `{token, student_attendance:[…], teacher_attendance:[…], student_work:[…], enrollments:[…]}` بأسماء الطلاب والحلقات؛ و`admin_purge_execute(…, p_token, p_confirm, p_snapshot)` ← `{deleted:{kind: n}, students_recomputed, items}`. الأخطاء: `forbidden` (`system_admin_only`)، و`validation_failed` (`kinds`/`range`/`max_one_year`/`confirm`/`snapshot`)، و`invalid_state` (`stale_preview`). مسارا الويب: `POST /api/v1/admin-purge/snapshot` (جسم المعاملات ← ملف xlsx، وترويستا `x-purge-snapshot` و`x-purge-token`)، و`POST /api/v1/admin-purge/execute` (`{params, token, snapshot, confirm, password}`؛ 409 `stale_preview`).
- (D197) `public.audit_log_page(p_from timestamptz?, p_to timestamptz?, p_actor uuid?, p_center uuid?, p_entity_type text?, p_action text? (insert|update|delete|auth|event), p_subject text?, p_before_at timestamptz?, p_before_id bigint?, p_limit int = 50 (≤1000))` ← مصفوفة `[{id, at, actor_id, actor_name, actor_username, action, entity_type, entity_id, center_id, center_name, changed_fields, meta, old, new, redacted_at, entity_name}]` الأحدث أولاً بمؤشر `(at, id)`؛ و`p_subject` يطابق `entity_id` أو `student_id`/`user_id`/`teacher_id`/`profile_id`/`circle_id` في القيم. و`audit_log_actors()` ← `[{id, name}]`، و`audit_log_exported(p_filters jsonb)`؛ الثلاث بصلاحية `audit.read` وإلا `forbidden`. و`log_login_failed(p_identifier, p_ip, p_agent, p_reason)` لـ`service_role` وحده. مسارا الويب: `GET /api/v1/audit-log/export?<مرشحات الصفحة>` ← xlsx (حتى 1000 حركة)، و`POST /api/v1/auth/login-failed` (`{identifier, reason}` ← 204 دائماً، بحد معدل 10 لكل عنوان و300 للكل في الدقيقة).

- (D221) `public.circle_center_transfer_info(p_circle uuid, p_to_center uuid?)` ← `{from, to, can, centers[], preview?}` (null لمن لا يقرأ الحلقة). `preview` = `{teacher{id,name,in_target,in_source,is_supervisor,releases[]}, teachers[], students[{id,name,active,others[]}], name_taken, exams, activities, transfer_requests}`. و`public.transfer_circle_to_center(p_circle, p_to_center, p_teacher uuid?, p_exclude uuid[]?, p_name text?)` ← `{circle_id, moved, remained, archived, teacher_moved}`؛ الأخطاء: `forbidden`، و`invalid_state{course_transfer_not_supported, circle_is_not_active, center_is_not_active, teacher_not_in_target_center, supervisor_must_be_replaced_first}`، و`validation_failed{to_center|teacher|name}`، و`conflict{circle_name_taken}`.
- (D223) `public.list_teacher_day(p_date date?)`: كل عنصر في `circles` و`cancelled_circles` يحمل أيضاً `note` (الاسم الفرعي `circles.group_note`، أو null).
- (D224) `public.list_circle_day(p_circle uuid, p_work_date date?)`: `circle` يحمل أيضاً `note` (الاسم الفرعي `circles.group_note`، أو null).
- (D225) `public.get_ai_settings()` (`settings.ai`): `{enabled, model, fallback_model, monthly_limit, has_key, key_last4, key_set_at, key_set_by, used_this_month}` بلا المفتاح. `public.set_ai_settings(p_enabled, p_model, p_monthly_limit, p_fallback_model?)`: `model` مجاني (`…:free`)، و`fallback_model` اختياري؛ `invalid_state{ai_no_key}` للتفعيل بلا مفتاح. `public.set_ai_key(p_token, p_last4)` (صيغة `v1:` من الخادم؛ null يحذف ويوقف). `public.admin_ai_runtime()` لـ service_role وحده (مع `key_enc`). مسار `/api/v1/settings/ai`: PUT `{api_key}` يشفّر ويحفظ، DELETE يحذف، POST يعيد `{free, fallback}` لكلٍّ `{ok, model, ms}` أو `{ok:false, message}`.
- (D225 م-2..م-4) `public.teacher_sheet_context(p_circle, p_period)` (`reports.import_teacher_sheet`): `{report_status, can_change_program, ai_enabled, circle_programs[{code,name,measure}], students[{id,name,program,direction,memorized_juz,can_edit_progress,daily{new_quarters,review_quarters,reading_pages,reading_last,tathbeet_quarters,attendance,works},has_daily,imported}]}`. `public.import_teacher_month_sheet(p_circle, p_period, p_file_sha256, p_file_name, p_memorization_time, p_rows jsonb)`: كل صف `{row, student_id, mode?:'file_total', program?, new?{start_idx,end_idx,quarters}, review_quarters?, reading?{from,to}, tathbeet?{start_idx?,end_idx?,quarters}, direction?, memorized_juz?, attendance?, plan_quarters?, notes?}`؛ يعيد `{job_id, applied, skipped[{row,reason}], report_id}`؛ الأخطاء بـ`row` في التفاصيل: `invalid_state{report_approved|teacher_sheet_daily_needs_choice|work_kind_not_in_student_program|program_not_offered_by_circle|student_not_enrolled_on_date|teacher_sheet_hifz_only}`، و`forbidden{enrollments.manage}`، و`validation_failed`. `public.teacher_sheet_ai_consume(p_circle, p_n)`: `{used, limit}` أو `invalid_state{ai_disabled|ai_limit_reached}`. `public.teacher_sheet_circles()`: `[{id,name,center_id,center,teachers[]}]`. مسار `POST /api/v1/ai/sheet-cell` `{circle_id, cells[{id,column:'range'|'program',text}]}` → `{suggestions[{id,value,model}], errors[]}`.
- (D225 ن-1، spec/92) `POST /api/v1/users` بعلامة `pending_identity: true` (`students.create_from_sheet` و`reports.import_teacher_sheet` على الحلقة): `{kind: student, full_name, username: tmp.NNNN, pending_identity, circle_id, start_date, program?}` بلا أدوار ولا جوال ولا بريد؛ يُنشئ الطالب في مركز الحلقة ويسجّله فيها من `start_date` بعلامة `pending_identity`. و«tmp.» محجوزة في الإنشاء العادي وتغيير اسم المستخدم (`validation:username_reserved`). `public.next_temp_student_username()` يحجز الاسم التالي. والاستجابة للطالب المؤقت `{user_id, student_id, pending_identity: true}` بلا كلمة مرور (الحساب موقوف). و`teacher_sheet_context` يحمل `can_create_student` و`center_id` (ن-2). و`PUT /api/v1/people/{id}/national-id` لطالب «بيانات ناقصة» يكمل حسابه ويعيد أيضاً `identity: {username, temporary_password}` (ن-3)؛ و`users.enable`/`reset_password`/`change_username` لحسابه تُرفض بـ`validation:identity_pending`. `public.admin_complete_student_identity(p_actor, p_person, p_username)` (service_role) بعد حفظ الهوية: اسم المستخدم = رقم الهوية، و`must_change_password`، وتزول العلامة (`identity_not_pending`، `national_id_missing`، `username_taken`).
- (D231، spec/93) `public.get_rakeeza_settings()` و`set_rakeeza_settings(p_enabled, p_base_url, p_anon_key, p_center)` و`set_rakeeza_key(p_token, p_last4)` و`rakeeza_links_list(p_kind)` و`rakeeza_link_set(p_kind, p_rakeeza_id, p_action link|create|skip|review, p_target)` و`rakeeza_runs_list()` (`settings.rakeeza`). `PUT/DELETE/POST /api/v1/settings/rakeeza` (المفتاح مشفّراً، واختبار `export_ping`)، و`POST /api/v1/settings/rakeeza/sync` (مزامنة الآن)، و`POST /api/v1/internal/rakeeza-sync` (المؤقّت بترويسة `x-cron-secret`). ودوال `admin_rakeeza_*` لـ`service_role` وحده. (النسخة ب) `rakeeza_sync_status()` (`sync.rakeeza` أو `settings.rakeeza`)، و`set_rakeeza_schedule(p_freq, p_hour, p_dow, p_dom)` و`rakeeza_conflicts_list()` و`rakeeza_conflict_resolve(p_id, p_choice local|remote)` و`rakeeza_conflicts_resolve_all(p_choice)` (`settings.rakeeza`)؛ و`POST /sync` بجسم `{full?: boolean}` وصلاحية `sync.rakeeza`؛ و`admin_rakeeza_begin(p_trigger, p_by, p_full)` يرجع `skipped: not_due` للمؤقّت خارج الموعد.
- (D236، spec/97) `public.rakeeza_section_type(p_rakeeza_id, p_type hifz|course)` و`rakeeza_program_type(p_program_id, p_type)` (`settings.rakeeza`) ترجعان `{ok, changed}`؛ و`rakeeza_links_list('section')` يضيف لكل عنصر `target_type`، وخياراته الحلقات والدورات النشطة بـ`type`؛ و`rakeeza_link_set('section', …, 'link', p_target)` يقبل حلقة من نوع الشعبة المستهدف وحده (وإلا `validation_failed` على `target`).
- (D233، spec/94) لمدير النظام وحده (`invalid_state`/`forbidden` بسبب `circle_delete_admin_only` أو `student_erase_admin_only` لغيره):
  `public.soft_delete_circle(p_circle, p_reason)` ← الحلقة مع `ended_enrollments`؛ `public.restore_deleted_circle(p_circle)` ← الحلقة مع `restored_enrollments` و`skipped_enrollments`؛
  `public.deleted_circles()` ← `[{id, name, type, center, deleted_at, deleted_by, reason, students, attendance, work, reports, exams}]`؛
  `public.student_erase_preview(p_student)` ← `{name, enrollments, attendance, work, exams, course_results, report_rows, kept_certificates, kept_rewards, orphan_guardians[{user_id, name}]}`.
  و`archive_circle` و`upsert_circle` يرفضان المحذوفة (`circle_is_deleted`)، و`upsert_circle` يقبل `p_active=false` لحلقة فيها طلاب من مدير النظام.
- (D234، spec/95) لمدير النظام وحده، والدفعة كلها أو لا شيء (`validation_failed` بالحقل `circles` إن كان الاختيار فارغاً أو فوق 200): `public.soft_delete_circles(p_circles uuid[], p_reason)` ← `{deleted, ended_enrollments}`؛ `public.restore_deleted_circles(p_circles uuid[])` ← `{restored, restored_enrollments, skipped_enrollments}`؛ `public.purge_deleted_circles(p_circles uuid[])` ← `{purged}` (`invalid_state` بسبب `circle_not_deleted` أو `circle_has_certificates`). و`deleted_circles()` تضيف `has_certificates`.
- (D237، spec/98) `set_enrollment_program(…, p_valid_from date default null)` ← التسجيل و`{valid_from, scheduled}`؛ `public.cancel_scheduled_program(p_enrollment, p_valid_from)` (`enrollments.manage`؛ `invalid_state` بسبب `program_period_started`)؛ و`student_programs_history` تضيف `periods[{enrollment_id, circle, type, program_name, course_code, course_name, from, to, scheduled, by}]` و`today` لكل تسجيل.
- (D243، spec/100) `set_enrollment_state(p_enrollment uuid, p_state text, p_pause_reason text default null, p_expected_return date default null, p_reason text default null)` ← `{changed: boolean}`. الصلاحية `enrollments.state` على الحلقة (المعلم لحلقته). `validation_failed` بالحقل `state` أو `reason` (إلزامي) أو `expected_return` (الإجازة: بعد اليوم وقبل تمام شهر).
- (D243، المرحلة هـ) نوع عملية مزامنة جديد `enrollment_state.set` بحمولة `set_enrollment_state` نفسها (`p_enrollment`، `p_state`، `p_pause_reason`، `p_expected_return`، `p_reason`)، ونطاقه حلقة التسجيل. و`list_circle_day` و`teacher_offline_snapshot` و`teacher_app_students` تضيف لكل طالب `enrollment_id` و`attendance_state` و`pause_reason` و`expected_return`، و`teacher_app_student` يضيفها لكل تسجيل مع `state_since`. والتطبيق 1.3.7 يتجاهلها.
- (D245، spec/101) `set_circle_recording_mode(p_circle, p_mode)` ← `{circle_id, recording_mode, since}` بصلاحية `circles.recording_mode`. و`circle_week_status(p_circle)` ← `{recording_mode, last_week_end, next_due, due, days_overdue, scheduled_days}`. و`record_weekly_attendance(p_circle, p_items, p_week_end default null, p_client_op_id default null)`، العناصر `{student_id, days_present, days_absent, note?, base_version?}` ← `{week_end, items, duplicate}`؛ الأخطاء `invalid_state` (`circle_not_weekly`، `week_too_soon` مع `next_due`، `week_locked`) و`validation_failed` (مع `max`) و`stale_version`.
- (D248، spec/103) `circle_recording_report(p_from date default null, p_to date default null, p_center uuid default null, p_kind text default null)` ← `{from, to, circles:[{circle_id, circle, kind, center_id, center, weekly, weekly_overdue_days, days:[{day, enrolled, recorded, no_session}]}]}` للحلقات النشطة التي يملك فيها الفاعل `stats.read`؛ الفترة حتى 125 يوماً وإلا `validation_failed` (`period`)، و`p_kind` ∈ `hifz|course`.
- (D250، spec/105) `get_course_sheet` يضيف `course.pass_mark` ولكل طالب `exam_date` و`passed` و`enrolled`، و`can.reopen`؛ و`save_course_sheet` يقبل `exam_date` لكل صف (`validation_failed` بسبب `mark_out_of_range` أو `exam_date_future`، و`forbidden{reopen_passed_student}`)؛ و`set_program_exam(p_code, p_has_exam, p_pass_mark?)` (`settings.manage`)؛ و`record_program_exam(p_enrollment, p_mark, p_exam_date?, p_next_program?, p_notes?)` (معلم الحلقة أو `enrollments.manage`؛ `invalid_state{program_has_no_exam, course_exam_in_sheet, enrollment_already_ended, program_not_offered_by_circle}`، `validation_failed{mark_out_of_range, exam_date_future, before_enrollment, next_program_required}`، `forbidden{backdated_exam}`)؛ و`list_program_exams(p_student)`.
