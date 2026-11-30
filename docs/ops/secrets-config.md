# الإعدادات والأسرار

## 1. المبادئ
- لا سر في git. و `gitleaks` في CI و pre-commit.
- **مكان الأسرار**: إعدادات المنصة (Vercel أو env الـ VPS)، و GitHub Actions secrets للـ CI، ومدير كلمات مرور للأكاديمية للنسخ الاحتياطية من المفاتيح.
- **التدوير**: كل مفتاح له مالك وتاريخ تدوير. ويُسجَّل التدوير في §4.
- `service_role` في Next.js فقط (`lib/server/admin-client.ts`). وفحص CI يبحث عن قيمته وعن اسم المتغير في حزم الويب و Flutter.

## 2. المتغيرات
| المتغير | أين | سري؟ | ملاحظات |
|---|---|---|---|
| `NEXT_PUBLIC_SUPABASE_URL`، `NEXT_PUBLIC_SUPABASE_ANON_KEY` | الويب | لا | — |
| `SUPABASE_SERVICE_ROLE_KEY` | خادم Next.js | **نعم** | لا يصل للمتصفح |
| `SEAL_PRIVATE_KEY` (Ed25519)، `SEAL_KEY_ID` | خادم Next.js | **نعم** | المفتاح العام في `seal_keys` |
| `HANDOVER_PRIVATE_KEY` (X25519) | خادم Next.js | **نعم** | المفتاح العام في `/config` |
| `PII_ENCRYPTION_KEY` | القاعدة (عبر `app.pii_key` يُضبط في جلسة الدالة من env الخادم) | **نعم** | **فقده = فقد أرقام الهوية**. نسخة في مدير كلمات المرور لدى شخصين |
| `FCM_SERVICE_ACCOUNT` | خادم Next.js | **نعم** | — |
| ~~`SMTP_*`~~ | Auth | — | غير مُعد لبريد الدخول والاستعادة (D31) |
| `SENDPULSE_API_KEY`، `SENDPULSE_FROM_EMAIL`، `SENDPULSE_FROM_NAME`، `SUBSCRIPTION_EMAIL_CRON_SECRET` | خادم Next.js | المفتاح ورمز المؤقّت | D188. `deploy/install-subscription-email.sh --prepare` يتحقق من المفتاح من الخادم ويحفظ الإعداد في `/etc/sufaraa/sendpulse.env` (ملف `600` للمالك `root`). يحفظ رمز المؤقّت في ملف الترويسة الخاص ويضيف `EnvironmentFile` لخدمة `sufraa-web`. بعد نشر الهجرتين والعامل، يُختبر إرسال واحد عبر العامل وتُراجع نتيجة التسليم في SendPulse، ثم يُفعّل المؤقّت باستخدام `--enable`. عنوان المرسل موثّق في SendPulse. |
| `LEARNING_TEAMS_TENANT_ID`، `LEARNING_TEAMS_CLIENT_ID`، `LEARNING_TEAMS_CLIENT_SECRET` | خادم Next.js | اعتماد Microsoft Graph | D187. يجهز مسؤول جهة Microsoft تطبيق Entra بصلاحية التطبيق `OnlineMeetings.ReadWrite.All` المفوّضة إداريًا، ويطبّق سياسة وصول التطبيق على حسابات المعلمين المضيفين. يُحفظ الاعتماد في ملف بيئة خدمة الويب مملوك لـ`root`، وتُربط معرّفات Entra بالمعلمين في `private.learning_teams_hosts`. يستخدم عامل الحصص اعتماد SendWhats القائم ورمز مؤقّت تأكيد الاشتراك لمساره المحلي. |
| `LEARNING_GOOGLE_SERVICE_EMAIL`، `LEARNING_GOOGLE_PRIVATE_KEY` | خادم Next.js | اعتماد Google Meet | يُفعّل Google Meet API في مشروع الأكاديمية. يفوّض مسؤول Workspace حساب الخدمة باستخدام نطاق `https://www.googleapis.com/auth/meetings.space.created` فقط. يحفظ المفتاح في ملف بيئة مقروء للمالك `root`، ويمكن تمثيل الأسطر داخل المفتاح بصيغة `\\n`. يربط مسؤول الأكاديمية بريد المضيف المرخّص من `/elrean/settings`. |
| `LEARNING_ZOOM_ACCOUNT_ID`، `LEARNING_ZOOM_CLIENT_ID`، `LEARNING_ZOOM_CLIENT_SECRET` | خادم Next.js | اعتماد Zoom Server-to-Server OAuth | يفعّل مسؤول حساب Zoom تطبيق الخادم ويمنحه نطاق `meeting:write:meeting:admin`. يربط مسؤول الأكاديمية بريد المضيف المرخص من شاشة إعدادات اللقاءات. |
| `SENTRY_DSN` | الكل | لا | — |
| `AGE_RECIPIENT_*` (عامة)، و `B2/R2` keys (كتابة فقط) | CI للنسخ | **نعم** للمفاتيح | — |
| `TURNSTILE_SECRET` | Auth | **نعم** | — |
| `DB_URL` للنسخ والترحيل | CI | **نعم** | — |

**ملاحظة تصميم مفتوحة**: آلية تمرير `PII_ENCRYPTION_KEY` إلى Postgres دون تخزينه في القاعدة (البديل: التشفير وفك التشفير في Admin API فقط). **أُضيفت كـ D29.**

## 3. إعدادات Auth الموثقة (تُطابق في السحابة والـ VPS)
| الإعداد | القيمة المقترحة |
|---|---|
| التسجيل الذاتي (signup) | **معطل** (الحسابات عبر Admin API فقط) |
| تأكيد البريد | لا يلزم (الإنشاء بـ `email_confirm=true`) |
| SMTP | **غير مُعد** (D31). البريد للطاقم معرّف دخول فقط، ولا يُرسل إليه شيء. لا روابط "نسيت كلمة المرور" عبر البريد؛ الاستعادة عبر Admin API (انظر spec/11-authentication.md) |
| مدة الـ access token | 3600 ثانية |
| تدوير الـ refresh token وكشف إعادة الاستخدام | مفعّل، مع فترة 10 ثوانٍ |
| مهلة الخمول | 30 يوماً (أكبر من `offline_max_days`) |
| أقل طول لكلمة المرور | 8 (والطاقم 10، يُفحص في Admin API) |
| فحص كلمات المرور المسربة | مفعّل (Pro) |
| MFA TOTP | مفعّل في Auth (التسجيل متاح)، واستعماله اختياري لكل مستخدم (D77) |
| rate limits | الافتراضي، وتسجيل الدخول 30 محاولة في الساعة لكل IP |
| CAPTCHA | Turnstile (الويب) |
| Site URL، وروابط التحويل | `https://app.<domain>`، و `sufraa://auth-callback` |

## 4. سجل التدوير
| التاريخ | المفتاح | السبب | المنفذ |
|---|---|---|---|
| — | — | — | — |

## أسرار الخادم في `/etc/sufaraa` (D82)
| الملف | المحتوى | ملاحظات |
|---|---|---|
| `r2.env` | `R2_ACCESS_KEY_ID`، `R2_SECRET_ACCESS_KEY`، `R2_BUCKET`، `R2_ENDPOINT` (و`R2_ACCOUNT_ID`) | 600 root. المفتاح Object Read & Write على bucket واحد |
| `backup-recipients.txt` | المفاتيح **العامة** لـ age (سطر لكل شخص) | ليس سراً، لكنه يحدد من يفتح النسخ. المفاتيح الخاصة عند أصحابها فقط |
| `pii.env` | `PII_ENCRYPTION_KEY` (32 بايت base64) | يولّده `deploy/install-pii-key.sh` ويربطه بخدمة الويب بـ drop-in. **خارج `/opt/sufraa/app.env` عمداً (provision.sh يعيد كتابته)**، وخارج النسخ الاحتياطية. نسختان: مدير كلمات مرور المالك + مطبوعة عند شخص ثانٍ |
| `sendwhats.env` | `SENDWHATS_URL` (افتراضياً `http://127.0.0.1:4100`)، `SENDWHATS_API_KEY` | D133. يضعه `deploy/install-sendwhats-key.sh` (يُلصق المفتاح فلا يظهر ولا يُحفظ في سجل الأوامر) ويربطه بخدمة الويب بـ drop-in؛ `--check` يتحقق، و`--remove` يوقف الإرسال الآلي. المفتاح يُنشأ من مؤسسة الأكاديمية في SendWhats ويُلغى منها |
| `guardian-wa.env` | `GUARDIAN_WA_CRON_SECRET` | D146. يولّده `deploy/install-guardian-wa.sh` (مرة واحدة، ولا يُطبع)، ويربطه بخدمة الويب بـ drop-in، ويثبّت `sufaraa-guardian-wa.timer` (كل 5 دقائق) الذي يستدعي `POST /api/v1/internal/guardian-wa` بترويسة `x-cron-secret`. الإرسال يحتاج `sendwhats.env` أيضاً؛ و`--remove` يوقف المؤقّت |
| `rakeeza-sync.env` | `RAKEEZA_CRON_SECRET` | D231. يولّده `deploy/install-rakeeza-sync.sh` (مرة واحدة، ولا يُطبع)، ويربطه بخدمة الويب، ويثبّت `sufaraa-rakeeza-sync.timer` (كل ساعة؛ والخادم يشغّل المزامنة في موعد الجدولة المضبوط في الصفحة فقط) الذي يستدعي `POST /api/v1/internal/rakeeza-sync`. مفتاح الركيزة نفسه ليس هنا: يُحفظ من صفحة «التكامل مع الركيزة» مشفّراً في القاعدة؛ و`--remove` يوقف المؤقّت |
