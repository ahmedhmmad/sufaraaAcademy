# رسائل الواتساب في الأرشيف: خطة التنفيذ

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** شاشة «رسائل الواتساب» في الأرشيف: تذكير من لم يرصد، ورسائل إدارية، وقوالب، وأرشيف لكل الرسائل.

**Architecture:** القاعدة تحسب المستلمين وتملأ الخانات وتحفظ الرسائل (دالة ملء واحدة للمعاينة والإرسال). خادم Next.js يرسل الدفعات عبر SendWhats ويسجل النتيجة بدور الخدمة. الأرشيف دالة قراءة واحدة تجمع المصادر الستة.

**Tech Stack:** Postgres 17 (Supabase)، pgTAP، Next.js 15، React 19، Vitest.

**Spec:** `docs/spec/131-whatsapp-messages-plan.md`

## Global Constraints
- «تصميم بسيط مفهوم سهل الاستخدام» (شرط المالك عند الاعتماد): ثلاث خطوات من أعلى إلى أسفل، وثلاثة خيارات للمستلمين بدل خمسة: «من لم يرصد»، و«العاملون» (قائمة واحدة تُصفّى بالدور والمركز والاسم)، و«أولياء الأمور».
- ألوان الهوية من رموز Tailwind فقط. لا أسماء ولا أرقام في السجلات.
- كل UPDATE وDELETE بشرط WHERE (`safeupdate`).
- لا نشر ولا دمج إلا بأمر المالك. ولا رسالة حقيقية أثناء الاختبار.

## Review Focus
- ضغطتان على «إرسال»، أو انقطاع الشبكة بعد القبول: رسالة واحدة (المهمتان 1 و2).
- دورة منتهية ما زالت نشطة: لا تذكير لمعلمها (المهمة 1).
- معلم تولى الحلقة وسط الفترة: لا يُحاسَب على ما قبله (المهمة 1).
- اسم فيه «{» أو «…» لا يُفسد الرسالة ولا يمنعها (المهمة 1).
- من مُنح الصلاحية لمركز ويرسل معرّف شخص من مركز آخر: مرفوض (المهمة 1).

### Task 1: القاعدة
**Files:** `docs/spec/permissions.yaml`، `scripts/gen-permissions.mjs`، `supabase/migrations/20261230000101_seed_permissions_whatsapp.sql` (مولَّد)، `supabase/migrations/20261230000201_whatsapp_messages.sql`، `supabase/tests/database/169_whatsapp_messages.test.sql`

**Produces (public RPC):**
- `wa_unrecorded(p_days int)` → `{from, to, teachers: [{user_id, name, circles: [{name, kind, center, missed, sessions, overdue}], centers, no_entry, reminded_at, has_phone}], no_teacher: [text]}`
- `wa_staff_options()` → `[{user_id, name, roles, titles, centers, has_phone}]`
- `wa_circle_options()` → `[{id, name, kind, center, students}]`، و`wa_circle_students(p_circles uuid[])` → `[{id, name}]`
- `wa_preview(p_audience, p_users uuid[], p_students uuid[], p_body, p_days)` → `{count, no_phone: [text], opted_out, sample}`
- `wa_send(p_id, p_title, p_audience, p_users, p_students, p_body, p_days)` → `{campaign, duplicate, messages: [{id, phone, text, batch}]}`
- `wa_retry(p_ids uuid[])`، `wa_mark_opened(p_id)`، `wa_archive(p_days, p_status, p_source, p_q, p_limit, p_offset)`
- `wa_templates()`، `wa_save_template(p_id, p_title, p_body)`، `wa_delete_template(p_id)`
- لدور الخدمة: `admin_wa_result(p_batch, p_rejected, p_error, p_unconfirmed)`، `admin_wa_open_batches()`، `admin_wa_sync(p_batch, p_messages)`، `admin_wa_missing(p_batch)`، `admin_wa_log_sign(p_letter, p_sender, p_messages)`

- [ ] الاختبار أولاً (AC-WM1 إلى AC-WM9)، ثم الهجرة، ثم كل اختبارات pgTAP.

### Task 2: خادم التطبيق
**Files:** `lib/server/sendwhats.ts` (`SendResult.unconfirmed`، و`fetchBatch` → `found|missing|error`)، `lib/server/wa-messages.ts`، `app/api/v1/whatsapp/{send,retry,refresh}/route.ts`، `request-signing/route.ts`، والاختبارات بجوارها.

- [ ] Vitest: انتهاء المهلة = غير مؤكد، ورفض الاتصال = فشل، و404 = لم تصل. ثم المسارات.

### Task 3: الشاشة
**Files:** `app/(app)/correspondence/whatsapp/{page,NewMessage,Archive,Templates}.tsx`، `lib/wa-messages.ts` (الحالات والخانات ونص التفاصيل) واختباره، `layout.tsx`، `lib/screens.ts`، `lib/permission-labels.ts`، `lib/view-as.ts`، قاموس الأخطاء.

- [ ] Vitest للمنطق، ثم typecheck، ثم تجربة متصفح ببيانات وهمية على الحاسوب والجوال.

### Task 4: الوثائق والمراجعة
- [ ] `131` و`09` و`16` و`decisions.md` و`05` و`02`، ثم مراجعة مستقلة، ثم Pull Request بلا دمج.
