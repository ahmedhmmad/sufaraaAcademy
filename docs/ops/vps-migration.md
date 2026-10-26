# الانتقال من Supabase Cloud إلى VPS

**المراجع الرسمية**:
- Supabase: [Restore a Platform Project to Self-Hosted](https://supabase.com/docs/guides/self-hosting/restore-from-platform).
- [Backup and Restore using the CLI](https://supabase.com/docs/guides/platform/migrating-within-supabase/backup-restore).

**ملاحظة**: الدليل الرسمي يغطي قاعدة البيانات فقط، ولا يشمل ملفات Storage ولا Edge Functions. ووثائق Supabase نفسها **غير متسقة** في وصف ما يشمله الـ dump من مخططَي `auth` و `storage`. لذلك نتحقق بالمقارنة في §5، ولا نفترض الشمول.

## 1. التحضير (قبل أي بروفة)
1. `ops/versions.md`: تسجيل إصدارات السحابة (Postgres، و Auth، و Storage، و Realtime، و PostgREST)، من لوحة التحكم ومن `select version()`.
2. **D21**: الـ VPS يشغّل صور docker-compose الرسمية، **مع نفس الإصدار الرئيسي لـ Postgres**، وإصدارات Auth و Storage مساوية لما في السحابة أو أحدث.
3. مطابقة الإضافات: `select extname, extversion from pg_extension` في الطرفين، وتفعيل الناقص (pg_cron، و pg_trgm، و pgcrypto، و pgtap في staging فقط).
4. إعداد `.env` على الـ VPS: `POSTGRES_PASSWORD`، و `JWT_SECRET` (جديد)، و `ANON_KEY` و `SERVICE_ROLE_KEY` (مولَّدان منه)، و `SITE_URL`، و `API_EXTERNAL_URL`، و `GOTRUE_*` (بلا SMTP، D31) بالقيم في `ops/secrets-config.md` §3.
5. التخزين: S3 متوافق (MinIO على نفس الخادم، أو خدمة خارجية)، حسب D21.
6. Caddy مع SSL لنطاقات: `api.<domain>` (Kong)، و `app.<domain>` (Next.js).

## 2. التصدير من السحابة
```bash
SUPABASE_DB_URL="$CLOUD_DB_URL" AGE_RECIPIENTS="age1... age1..." bash scripts/backup.sh
```
ينتج أرشيفاً مشفراً فيه: `roles.sql` و `schema.sql` و `data.sql` (بالطريقة الرسمية: `supabase db dump`)، و `catalog.json` و `rows.json` (بنية وبصمات بيانات وقت النسخ)، و `manifest.json` (هاشات الملفات، **و commit الـ git، وبصمة `supabase/migrations`**). يحتاج `psql` على المضيف لأخذ اللقطتين.

**في الانتقال الفعلي**: قبل التصدير، وضع الصيانة (Next.js يعرض صفحة صيانة، و `/config` يعيد `maintenance: true`، والكتابة تُغلق بإعداد `settings.read_only = true` تفحصه كل RPC).

## 3. الاستعادة (مُجرَّبة فعلياً، انظر §7)
**المخطط من الـ migrations لا من `schema.sql`، والبيانات من النسخة.** هذا قرار فرضته البروفة الأولى: `pg_dump` لا يعبّر عن *سحب* الامتيازات الافتراضية التي تمنحها صورة Supabase لـ `anon` و `authenticated` عند إنشاء الجداول، ويفقد `ALTER DEFAULT PRIVILEGES` لمخططَي `private` و `audit`. فخرجت الاستعادة من `schema.sql` بوضع امتيازات **أضعف** من المصدر (`anon` بـ 118 امتيازاً على الجداول و `EXECUTE` على دوال `admin_*`). RLS كانت ما زالت تحجب البيانات، لكن طبقة الامتيازات انكسرت، وقد كشفها `restore-verify` فقط.

```bash
# الهدف: Supabase تعمل بإصدارات متوافقة، بلا migrations، و PostgREST مضبوط على كشف public فقط
TARGET_DB_URL="$VPS_DB_URL" BACKUP_PASSPHRASE_FILE=... bash scripts/restore.sh <النسخة> --dry-run   # يغيّر الهدف!
# أعد إنشاء الهدف نظيفاً، ثم:
TARGET_DB_URL="$VPS_DB_URL" EXPECTED_DIR=./expected bash scripts/restore.sh <النسخة>               # معاملة واحدة
# أضف ref إلى مخططات PostgREST (PGRST_DB_SCHEMAS=public,ref) وأعد تشغيله، ثم:
TARGET_DB_URL="$VPS_DB_URL" EXPECTED_DIR=./expected node scripts/restore-verify.mjs
```
ما يفعله `restore.sh`:
1. يتحقق من هاش الأرشيف وهاشات ملفاته مقابل البيان.
2. **يرفض إن اختلفت بصمة `supabase/migrations` الحالية عن وقت النسخة** (يجلب المشغّل نفس الـ commit المكتوب في البيان).
3. يطبّق `roles.sql` ثم الـ migrations، ويسجّلها في `supabase_migrations.schema_migrations` حتى لا يعيدها `supabase db push`.
4. يفرّغ الجداول التي تملؤها الـ migrations ببيانات أولية (`user_permission_grants`, `role_permissions`, `permissions`, `audit.chain_head`) ثم يحمّل `data.sql` والـ triggers معطلة (`session_replication_role = replica`).
5. معالجات توافق المنصة، **كل واحدة تُطبع**: حذف سطر `GRANT SET ON PARAMETER` من `roles.sql` (يتطلب superuser وتأتي به صورة الهدف)، وتخطي كتلتَي COPY لـ `storage.buckets_vectors` و `storage.vector_indexes` **فقط إن كانتا فارغتين** (وإلا يرفض)، لأن `postgres` لا يملك الكتابة عليهما.

**اكتشافات البروفة التي تغيّر الإجراء:**
- `data.sql` الرسمي يحمل جداول `auth.*` (المستخدمون وكلمات المرور المجزأة والهويات وعوامل MFA) و `storage.*` (البيانات الوصفية) و `private` و `audit`، **لكنه لا يحمل تعريفات (DDL) مخططَي `auth` و `storage`**. يجب أن تكون GoTrue و Storage شغالتين في الهدف أولاً، بإصدار متوافق.
- PostgREST في الهدف الفارغ لا يقلع إن كان مضبوطاً على كشف `ref` (غير موجود قبل الاستعادة): `PGRST_DB_SCHEMAS=public` أثناء الإقلاع الأول، ثم إضافة `ref` بعد الاستعادة وإعادة التشغيل.
- التشغيل التجريبي يغيّر الهدف فعلاً (بلا معاملة واحدة): **أعد إنشاء الهدف نظيفاً بعده** قبل الاستعادة النهائية.
- بصمة `specific_name` للدوال في `information_schema` تحمل OID يختلف بين القواعد: لقطة catalog تقارن `proacl` النصية بدلاً منها.
- في ويندوز (Git-Bash)، برامج مثل `openssl` و `node` و Supabase CLI تحتاج مسارات بصيغة ويندوز؛ السكربتات تحوّلها بـ `cygpath`.

للتمرين الكامل المؤتمت على جهاز التطوير: `bash scripts/restore-drill.sh` (انظر `ops/local-dev.md`).

## 4. ما يُنقل أو يُعَد منفصلاً (جرد كامل)
| # | العنصر | الإجراء |
|---|---|---|
| 1 | ملفات Storage | `scripts/migrate-storage`: S3 إلى S3 (rclone) بنفس المسارات، ثم مقارنة العدد والحجم و checksum |
| 2 | JWT secret و anon و service keys | جديدة. **كل الجلسات تنتهي** |
| 3 | إعدادات Auth (بلا SMTP، D31): مدة الجلسة، والخمول، و rate limits، و CAPTCHA، وسياسة كلمات المرور، وفحص كلمات المرور المسربة، و MFA، والقوالب، وروابط التحويل | `GOTRUE_*` حسب secrets-config.md. **فحص كلمات المرور المسربة ميزة Pro، وقد لا تتوفر بنفس الشكل في الاستضافة الذاتية**، ويُبحث بديل (D21) |
| 4 | مزود SMS أو WhatsApp للـ OTP (إن فُعّل، D19) | `GOTRUE_SMS_*` |
| 5 | إعدادات Realtime (tenant) | `.env` لخدمة Realtime. والـ publication تأتي مع الـ schema |
| 6 | إعدادات Storage: الحجم الأقصى والواجهة الخلفية | `.env` لخدمة Storage. وإعدادات الـ buckets تأتي مع البيانات |
| 7 | Supavisor و pooler | docker-compose |
| 8 | أدوار LOGIN مخصصة | لا يوجد (قرار تصميم) |
| 9 | Vault، و Auth Hooks، و DB Webhooks، و Edge Functions | لا تُستخدم (قرار تصميم) |
| 10 | مهام pg_cron | تأتي مع الـ schema. **التحقق أنها تعمل** (§5-و) |
| 11 | مفتاح ختم الشهادات Ed25519، ومفتاح التسليم X25519، ومفتاح تشفير رقم الهوية | نقل من مدير الأسرار إلى env الـ VPS. **بدون مفتاح تشفير الهوية تصبح الأرقام غير قابلة للقراءة** |
| 12 | DNS والنطاقات و SSL | Caddy و DNS |
| 13 | `/api/v1/config` | تحديث `supabase_url` و `anon_key` |
| 14 | FCM (مفتاح خدمة Firebase) | لا يتغير، ويُنقل مع أسرار Next.js |
| 15 | النسخ الاحتياطي | تفعيل WAL archiving و `backup.sh` بالعنوان الجديد |
| 16 | المراقبة | تحديث فحوص uptime، و Sentry DSN كما هو |

## 5. التحقق `scripts/restore-verify` (يفشل عند أي اختلاف)
**أ. البنية**: مقارنة `catalog.source.json` مع لقطة الهدف:

| البند | المصدر في الـ catalog |
|---|---|
| الجداول والأعمدة والأنواع والقيم الافتراضية و NOT NULL | `information_schema.columns` |
| القيود | `pg_get_constraintdef` لكل `pg_constraint` |
| الفهارس | `pg_get_indexdef` |
| الدوال | md5(`pg_get_functiondef`)، و `prosecdef`، و `proconfig` (search_path)، والمالك |
| الـ triggers | `pg_trigger` (الاسم، والتعريف، و `tgenabled`) |
| RLS | `relrowsecurity` و `relforcerowsecurity`، و `pg_policies` (الأوامر، والأدوار، و qual، و with_check) |
| الامتيازات | `role_table_grants` و `column_privileges`، و **`relacl` و `proacl` النصية** (تشمل PUBLIC)، واستخدام المخططات، و `pg_default_acl`، والأدوار |
| الإضافات | `pg_extension` |
| الـ views | التعريف، و `security_invoker` |
| Realtime | `pg_publication_tables` |
| pg_cron | `cron.job` (الجدول الزمني والأمر) |
| Storage | `storage.buckets` (public، و file_size_limit، و allowed_mime_types) |
| الـ sequences | `last_value` |

بالإضافة: `supabase db diff --db-url $VPS_DB_URL` مقابل `supabase/migrations` = فارغ.

**ب. البيانات**: `rows.source.json` مقابل الهدف: عدد الصفوف و md5 مرتب بالمفتاح لكل جدول في `public` و `ref` و `audit` و `auth` و `storage.objects`. ثم `verify_audit_chain()`.

**ج. Auth**:
1. `GET /auth/v1/settings` مطابق للقيم الموثقة.
2. الدخول بكلمات المرور القديمة: طالب (اسم مستخدم)، وولي أمر (جوال)، وموظف (بريد).
3. TOTP لمستخدم MFA.
4. رفض توكن السحابة القديم.
5. التجديد.
6. حساب معطل مرفوض.
7. التأكد أن Auth لا يحاول إرسال أي بريد (SMTP غير مُعد، D31)، وأن مسار "نسيت كلمة المرور" بالبريد معطل.
8. إعادة التعيين من الطاقم (Admin API).

**د. Storage**:
1. رفع وتنزيل وحذف بحساب مخوَّل.
2. الرفض لحساب من مركز آخر.
3. رابط موقَّع يعمل.
4. حد الحجم ونوع MIME مفروضان.
5. checksum للملفات المنقولة.
6. `signatures` غير مقروءة.

**هـ. Realtime**: المشارك يستلم رسالة، وغير المشارك لا يستلم، والإشعار يصل.

**و. التطبيق**:
1. `POST /api/v1/users` بالمفاتيح الجديدة.
2. pg_cron ينفذ مهمة اختبار خلال دقيقتين.
3. التحقق من شهادة قديمة (الختم صحيح).
4. `get_pii` يقرأ رقم هوية (مفتاح التشفير نُقل).
5. Flutter: تغيير `/config`، ثم إعادة الدخول، ثم دفع outbox معلّقة.

**ز. الأمان**: كامل pgTAP و `tests/api` على الهدف.

**ح. الخصوصية**: `reapply_erasures` (إن كانت الاستعادة من نسخة قديمة)، ثم التحقق أن كل معرف في الدفتر مُخفى.

## 6. الانتقال الفعلي (Runbook)
1. **قبل 7 أيام**: إشعار المستخدمين بنافذة الصيانة. والتأكد من أن آخر إصدار من التطبيق يدعم تغيير `/config` (منذ F1).
2. **T-0**: وضع القراءة فقط، ثم الانتظار حتى تفرغ مزامنات Flutter الجارية (مراقبة `sync_ops` 10 دقائق).
3. التصدير (§2) والملفات (§4-1).
4. الاستعادة (§3)، ثم `restore-verify` (§5).
5. **قرار المتابعة**: إذا كان كل شيء أخضر، تحديث DNS و `/config`. وإلا **التراجع**: إلغاء وضع القراءة فقط على السحابة، والسحابة ما زالت المصدر.
6. مراقبة 48 ساعة، والسحابة تبقى للقراءة 30 يوماً ثم تُلغى بعد نسخة نهائية.

## 7. سجل البروفات
| التاريخ | النوع (بروفة 1 / كاملة / فعلي) | الإصدارات | تعديلات على الـ dump | نتيجة restore-verify | زمن التوقف | ملاحظات |
|---|---|---|---|---|---|---|
| 2026-10-26 | **بروفة 1 (محلية)**: Supabase محلية (مصدر) ← مشروع Supabase محلي ثانٍ فارغ (هدف)، Podman على WSL. **ليست VPS حقيقياً** | Postgres 17.11، GoTrue v2.197.0، Storage v1.84.19، PostgREST v16.5 (الصور نفسها في الطرفين) | حذف `GRANT SET ON PARAMETER`، وتخطي كتلتَي COPY فارغتين لـ storage vector. **المخطط من migrations لا من schema.sql** (انظر §3) | **نجح كل شيء** (`scripts/restore-drill.sh` من الصفر، 0 أخطاء في التشغيل التجريبي): بنية 18 قسماً متطابقاً، بيانات 36 جدولاً متطابقة (بما فيها `auth.users`)، سلسلة التدقيق سليمة، الدخول بكلمة المرور القديمة و `me()` عبر PostgREST يعملان، `anon` محروم | لا ينطبق (لا مستخدمين) | **اختبار سلبي أُجري**: منح `anon` قراءة جدول، وتعطيل trigger، وتعديل بيانات: اكتُشفت كلها. المحاولة الأولى بـ `schema.sql` **فشلت** (امتيازات أضعف)، وهي سبب القرار أعلاه |
| — | بروفة كاملة (VPS حقيقي + نسخة إنتاج) | — | — | — | — | المرحلة 11 |

**ما لم تغطّه البروفة 1**: ملفات Storage (لا ملفات بعد)، ورفض توكن المصدر في الهدف (المفتاحان متطابقان محلياً)، و MFA بعد الاستعادة، وإصدارات Postgres/GoTrue مختلفة بين الطرفين، وSMTP/DNS/SSL/Caddy، والنسخ المشفر بـ `age` (استُخدم openssl لعدم توفر age)، والزمن تحت بيانات حقيقية.
