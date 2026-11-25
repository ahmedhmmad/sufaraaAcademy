# 51: مرجع الـ API لتطبيق المعلم (Flutter)

**الحالة**: مرجع للمبني فعلاً حتى 2026-11-20، ومقروء من الهجرات الحالية. **العقود غير مجمَّدة بعد** (الفجوة 50 §4-أ). كل بند مبني عليه علامة ✅، وكل بند لم يُبنَ عليه ⏳ مع رقم الفجوة.

## 1. الاتصال
| البند | القيمة |
|---|---|
| إعداد العميل ✅ | `GET https://app.sufaraaalquran.com/api/v1/config` (عام). يعيد `supabase_url`، و `supabase_anon_key`، و `api_version`، و `min_app_version`، و `offline_max_days`، و `handover_public_key`، و `maintenance`. **التطبيق لا يضمّن عنوان الخادم**، يقرؤه من هنا ويحفظ آخر قيمة (D1) |
| دوال RPC | `POST {supabase_url}/rest/v1/rpc/<fn>` بجسم JSON بأسماء المعاملات، وترويستين: `apikey: <anon>` و `Authorization: Bearer <access_token>` |
| Admin API | `https://app.sufaraaalquran.com/api/v1/*` بنفس التوكن، مع `Idempotency-Key` للعمليات الإدارية |
| Realtime ✅ | قناة `postgres_changes` على `notifications` (للمستخدم نفسه)، وإشارة الرسائل `messages_signal` |
| المنطقة الزمنية | الخادم يحسب «اليوم» بتوقيت المركز (`center_today`). **لا يُرسل التطبيق تاريخاً من ساعة الجهاز إلا ما يختاره المعلم**، والافتراضي `null` ليحدده الخادم |

## 2. الدخول والجلسة ✅
| الحالة | الطريقة |
|---|---|
| اسم مستخدم | يحوَّل في العميل إلى البريد الاصطناعي بنفس قاعدة `apps/web/lib/identity.ts` (تُنقل إلى Dart مع حالاتها، الفجوة ط)، ثم `signInWithPassword` |
| بريد | `signInWithPassword({email, password})` |
| بعد الدخول | `rpc('me')` إلزامي. إذا كان `must_change_password = true` فلا عمل قبل التغيير عبر `POST /api/v1/me/password`. وإذا كان `mfa_required = true` و `aal ≠ aal2` فشاشة MFA |
| الصلاحيات للعرض | من `me().effective_permissions` و `memberships` فقط (M9). والفرض في الخادم |
| الاستعادة | لا استعادة ذاتية ولا بريد (D31). الرسالة: «تواصل مع مشرف المركز أو الإدارة» |

**مخرجات `me()`** (مفاتيح مؤكدة من الهجرة): `profile` (`id`، `full_name`، `username`، `email`، `phone`، `gender`، `active`)، و `global_roles`، و `memberships` (`center_id`، `role`)، و `effective_permissions`، و `mfa_required`، و `mfa_enforced`، و `aal`، و `must_change_password`، و `app_settings`.

## 3. الاصطلاحات
- **الأخطاء**: `{code, message, details}`، والرسالة المعروضة من `apps/web/lib/error-dictionary.json` بالمفتاح `code` أو `code|details.reason` (M6). مثال: `invalid_state|student_absent_or_excused`.
- **عدم التكرار**: كل إنشاء يرسل `p_client_op_id` (uuid v4 يُولَّد مرة ويُحفظ مع العملية). إعادة الإرسال تعيد نفس السجل.
- **التعديل**: يرسل `p_expected_version`. والاختلاف يعيد `stale_version`، فيعيد التطبيق القراءة ويعرض الفرق.
- **المقدار**: المعامل `p_quarters` **بوحدة ربع الصفحة، ويقبل الكسور** (D104): صفحة = 4، ونصف صفحة = 2، و 0.3 صفحة = 1.2. **الواجهة تعرض وتُدخل بالصفحات وتضرب في 4.** الاسم تاريخي ويبقى في v1.
- **الموضع القرآني**: `p_start_idx` و `p_end_idx` بالفهرس العام 1–6236. ويُرسلان معاً أو لا يُرسلان.

## 4. الدوال (مرتبة حسب الشاشة)

### 4.1 يومي ✅
**`list_teacher_day(p_date date = null)`**: يوم المعلم في مركزه.
```json
{ "date": "2026-11-19", "today": "2026-11-19", "min_date": "2026-11-12",
  "attendance": { "id": "...", "status": "present", "work_date": "...", "...": "..." } | null,
  "work_enabled": true,
  "circles": [ { "id": "...", "name": "...", "type": "hifz|course", "center_id": "...", "closed": false } ],
  "cancelled_circles": [ { "id": "...", "name": "...", "reason": "..." } ] }
```
- **أخطاء**: `forbidden` (ليس معلماً، أو بلا مركز)، و `validation_failed` (`fields: ["date"]`، أي التاريخ خارج النافذة).
- `min_date` = اليوم − `sync_backdate_days` للمركز (افتراضياً 7). منه يُبنى منتقي التاريخ.

**`record_teacher_attendance(p_client_op_id uuid = null, p_work_date date = null)`**: إقرار الحضور (D54).
- **المخرج**: صف `teacher_attendance` + `already_recorded`. الإعادة آمنة (idempotent بالمستخدم والتاريخ).
- **أخطاء**: `validation_failed` (`work_date`)، و `invalid_state` بالسبب `not_a_work_day` أو `day_closed`.

### 4.2 الحلقة اليوم ✅
**`list_circle_day(p_circle uuid, p_work_date date = null)`**
```json
{ "circle": { "id", "name", "type", "center_id" }, "date": "...",
  "attendance_required": false, "scheduled": true, "cancelled": false, "closed": false,
  "students": [ {
     "student_id", "name", "program", "program_info": { "name", "measure", "book_title", "book_pages" },
     "program_progress": { "pages_done", "total_pages", "percent", "last_page", "sessions", "completed_at" },
     "progress": { "current_juz", "quarters_in_current_juz", "juz_limit_quarters", "juz_completion_pending", "total_new_quarters" },
     "attendance": { "status", "note" } | null,
     "work": [ <صف student_work> ],
     "open_assignments": [ { "id", "work_date", "quarters", "note" } ] } ] }
```
- إذا كان `attendance_required = true` تأتي `students` فارغة، ويعرض التطبيق «أقرّ حضورك أولاً» (D54).
- **صف `student_work`**: `id`، و `student_id`، و `circle_id`، و `center_id`، و `teacher_id`، و `work_date`، و `kind`، و `quarters`، و `start_idx`، و `end_idx`، و `note`، و `fulfills_id`، و `program`، و `version`، و `entered_at`، و `voided_at`.

**`record_student_attendance(p_circle uuid, p_items jsonb, p_work_date date = null, p_client_op_id uuid = null)`** ✅ (الفجوتان ب وج سُدّتا بـ D135)
- `p_items` = `[{ "student_id": "...", "status": "present|absent|late|excused", "note": "...", "base_version": 1 }]`، حتى 500 عنصر. «تحضير الكل» = عنصر لكل طالب بـ `present`.
- **`p_client_op_id`**: معرّف واحد للدفعة. الإعادة به ترجع ما سُجّل أول مرة بـ `duplicate: true` دون تطبيق جديد.
- **`base_version`**: إصدار الحضور الذي قرأه التطبيق من `list_circle_day` (`attendance.version`)، ويُترك للطالب الذي لا حضور له. إن تغيّر في الخادم: `stale_version` ومعه `{student_id, version, status}`، فيعيد التطبيق القراءة.
- **المخرج**: `{ circle_id, work_date, count, items: [{student_id, status, version}], duplicate }`.
- **اليوم السابق** (ت-2): معلم الحلقة الذي أقرّ بحضوره في ذلك اليوم ضمن نافذة المركز، كقاعدة `create_work`.
- **أخطاء**: `invalid_state` بالأسباب `circle_not_scheduled`، و `circle_cancelled`، و `teacher_attendance_required`، و `student_not_enrolled_on_date`؛ و `stale_version`؛ و `forbidden`.

### 4.3 رصد الطالب ✅
**`create_work(p_student, p_circle, p_kind, p_quarters, p_work_date = null, p_start_idx = null, p_end_idx = null, p_note = null, p_fulfills = null, p_teacher = null, p_client_op_id = null)`**
- **`p_kind`**:
  - `new_memorization` (حفظ جديد)
  - `review` (مراجعة)
  - `new_assignment` (واجب)
  - `reading` (قراءة: لبرامج القياس بالكتاب، D128)
  - `tathbeet` (تثبيت)
- **`p_fulfills`**: يربط حفظاً جديداً بواجب مفتوح من `open_assignments`.
- **`p_teacher`**: للمشرف فقط. المعلم يتركه `null`. يفرضه الخادم (D152): معلم غير الفاعل بلا `recitation.edit_any` ← `forbidden`.
- **قواعد يفرضها الخادم**: لا أداء لغائب أو معذور (D55)، والإقرار أولاً (D54)، ونافذة الأيام السابقة، وإتمام الجزء تلقائياً مع ترحيل الفائض (D53)، ونوع العمل مع قياس البرنامج.
- **المخرج**: الصف المنشأ، ومعه حالة التقدم. يُحدَّث `progress` من المخرج، أو بإعادة قراءة `list_circle_day`.

**`update_work(p_work, p_expected_version, p_quarters = null, p_start_idx = null, p_end_idx = null, p_clear_position = false, p_note = null)`**: تعديل خلال نافذة التعديل.

**`void_work(p_work, p_reason, p_expected_version)`**: إلغاء بسبب (3–500 حرف). لا حذف فعلي (M3).

**`confirm_juz_completion(p_student, p_carry_quarters = 0)`**: التأكيد اليدوي لختم الجزء 30 فقط (D53). يظهر حين يكون `progress.juz_completion_pending = true`.

**اقتراح الصفحات من الآيات**: يُحسب في العميل (`lib/quran.ts`، D53). ⏳ نسخة Dart (الفجوة ح).

### 4.4 تقدم الطالب ✅
**`get_student_progress(p_student uuid)`**: يشمل الجزء الحالي، والأرباع في الجزء، والحد، والإتمامات (`completions`)، ومجاميع الحفظ والمراجعة، وآخر مراجعة. **شكل المخرج الكامل يُثبَّت عند تجميد v1** (الفجوة أ).

**`list_student_work(p_student uuid, p_limit int = 30, p_cursor text = null)`** ✅ (D135، الفجوة هـ): سجل الأعمال الأحدث أولاً بلا الملغى. المخرج `{items: [{id, work_date, kind, quarters, start_idx, end_idx, note, program, circle_id, cursor}], next_cursor}`؛ و`next_cursor = null` في آخر صفحة.

### 4.5 التقرير الشهري ✅
| الدالة | الغرض |
|---|---|
| `list_monthly_reports(p_center uuid = null, p_period date = null)` | تقارير حلقات المعلم للشهر |
| `get_monthly_report(p_report uuid)` | الترويسة والطلاب والمجاميع |
| `set_monthly_report_summary(p_report, p_lessons text, p_meetings int, p_expected int = null)` | الدروس المنجزة، وعدد اللقاءات (المقترح `suggested_meetings`، D108) |
| `set_monthly_report_note(p_report, p_student, p_notes text)` | ملاحظة كل طالب |

**يُتحقق عند التجميد**: ما يُسمح للمعلم بعد اعتماد التقرير (`approve_monthly_report` للإدارة).

### 4.6 رصد الاختبارات ✅
| الدالة | الغرض |
|---|---|
| `get_exam_scoring_sheet(p_exam uuid)` | ورقة الرصد: المختبَرون والبنود |
| `submit_exam_scores(p_exam uuid, p_items jsonb)` | رصد الدرجات. الخادم يحسب المجموع والتقدير، ويرفض بعد الاعتماد (BR-3.3) |

**`my_exams_to_score(p_limit int = 20, p_cursor text = null)`** ✅ (D135، الفجوة هـ): الاختبارات في حالة «الرصد» التي أنا مُختبِرها أو أملك `exams.score` في مركزها. المخرج `{items: [{id, title, kind, status, scheduled_at, circle{id, name, type}, candidates, scored, cursor}], next_cursor}`.

**ورقة الرصد**: `get_exam_scoring_sheet` يعيد `exam` (ومعه `template_snapshot.criteria.items[{key, label, weight, max}]` و`penalties` و`pass_mark`) و`rows[{student_id, name, result}]`. و`submit_exam_scores` يقبل لكل عنصر `{student_id, scores: {key: درجة}, mistakes, hesitations, notes?, client_op_id?, base_version?}`، والخادم يحسب المجموع والتقدير.

### 4.7 المراسلات والإشعارات ✅
| الدالة | الغرض |
|---|---|
| `list_conversations()` | قائمة المحادثات |
| `get_conversation(...)` | الرسائل |
| `send_message(p_conversation, p_body)` | إرسال |
| `start_conversation(...)` | محادثة جديدة |
| `list_message_recipients(...)` | من يحق مراسلتهم |
| `unread_message_count()` | عدد الرسائل غير المقروءة |
| `my_notifications(p_limit = 50)` | الإشعارات |
| `unread_notification_count()` | عدد الإشعارات غير المقروءة |
| `mark_notifications_read(p_ids uuid[] = null)` | تعليم كمقروء (`null` = الكل) |

**الجهاز** ✅ (D135، الفجوة د):
- `register_device(p_platform, p_app_version, p_public_key, p_fcm_token = null)` بعد الدخول: المفتاح العام Ed25519 (32 بايت base64) يولّده التطبيق **لكل مستخدم** ويحفظه. المخرج `{device_id}`.
- `device_heartbeat(p_device, p_app_version, p_pending_ops = 0, p_oldest_pending_at = null, p_fcm_token = null)` عند الفتح ودورياً. `revoked = true`: ادفع ما يمكن ثم سجّل الخروج وامحُ.
- `unregister_push(p_device)` عند الخروج.

⏳ **مرسل Push**: إرسال FCM من Admin API عند إنشاء إشعار ينتظر مشروع Firebase وحساب الخدمة (`FCM_SERVICE_ACCOUNT`). حمولة الإشعار: `{ type, entity_type, entity_id }` فقط، **بلا أسماء ولا بيانات طلاب** (08 §1)، ويجلب التطبيق التفاصيل بعد الفتح.

## 5. ما سيُبنى لاحقاً (للعلم، لا يُستدعى الآن) ⏳
| الدالة أو الـ endpoint | المرحلة | المرجع |
|---|---|---|
| مرسل FCM في Admin API | F1 | الفجوة د (ينتظر Firebase) |
| `POST /api/v1/sync/handover` (التسليم الآمن) | F2.5 | 07 §6.1 (ف-5، مؤجَّل) |

### 4.8 دون اتصال (F2) ✅ (D140، [07](07-offline-sync.md) v0.2)
- **القراءة**: `teacher_offline_snapshot(p_device)` بعد كل إرسال، ومنها تُبنى شاشات يومي والحلقة والرصد وورقة الاختبار على الجهاز.
- **الكتابة**: «يومي» و«الحلقة اليوم» و«رصد الطالب» ورصد الاختبار تكتب في الطابور المحلي، ثم `POST /api/v1/sync/push` بالترتيب. لا تُستدعى `record_teacher_attendance` و`record_student_attendance` و`create_work` و`void_work` و`submit_exam_scores` مباشرة من التطبيق بعد 0.2.0.
- **المرفوضات**: للمشرف `list_sync_rejections` و`resubmit_sync_rejection` و`dismiss_sync_rejection` (الويب `/sync-rejections`).
- **غير مجمَّدة بعد**: التطبيق يُوزَّع على المتجر قبل التجميد (D176 يعدّل D138)، والتجميد مؤجل حتى يستقر التطبيق. أي تعديل هنا يبقى يقبل ما ترسله النسخة المثبتة عند المعلمين، وإلا فبدالة جديدة.

## 6. تدفق المعلم النموذجي (F1)
1. `GET /config` ← الدخول ← `me()` ← `register_device` ← `device_heartbeat`.
2. `list_teacher_day()` ← إذا كانت `attendance = null`: زر «أقرّ حضوري» ← `record_teacher_attendance(op_id)`.
3. اختيار حلقة ← `list_circle_day(circle)` ← «تحضير الكل» ← `record_student_attendance(..., op_id)` مع `base_version` لكل طالب له حضور.
4. لكل طالب حاضر: `create_work(..., p_client_op_id)` ← «حفظ والانتقال للتالي».
5. عند `juz_completion_pending` للجزء 30: `confirm_juz_completion`.
6. نهاية الشهر: `list_monthly_reports` ← `get_monthly_report` ← الملخص والملاحظات.

## سجل التغييرات
- 2026-11-19: الإصدار الأول (D132)، مقروء من الهجرات حتى `20261119000003`.
- 2026-11-20: الفجوات ب وج ود (عدا مرسل FCM) وهـ مبنية بالهجرة `20261120000001_teacher_app_gaps.sql` (D135).
- 2026-11-25: التوزيع على المتجر قبل التجميد (D176).
