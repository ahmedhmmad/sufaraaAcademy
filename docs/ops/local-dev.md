# التطوير المحلي

## 0. كيف ترى النتيجة في المتصفح
**الأسرع**: افتح **http://localhost:3100** في أي متصفح على جهازك، (أو في لوحة المتصفح داخل تطبيق Claude).

إن لم تفتح الصفحة (بعد إعادة تشغيل الجهاز مثلاً)، شغّل البيئة كلها بأمر واحد من مجلد المشروع في **Git Bash**:
```bash
bash scripts/dev-up.sh      # آلة Podman + الجسر + Supabase + الويب. اتركه يعمل، وCtrl+C يوقف الويب
```
| ما تريد رؤيته | العنوان |
|---|---|
| التطبيق (تسجيل الدخول ثم اللوحة) | http://localhost:3100 |
| قاعدة البيانات بواجهة Supabase Studio (الجداول، السياسات، المستخدمون) | http://127.0.0.1:54323 |
| بريد Supabase التجريبي (لا يُستخدم، D31) | http://127.0.0.1:54324 |

**إنشاء مدير تجريبي جديد** (الحساب يطبع كلمة مؤقتة مرة واحدة):
```bash
node --env-file=apps/web/.env.local scripts/bootstrap-admin.mjs --email you@example.org --name "اسمك" --force
```
**أول دخول**: كلمة مؤقتة ← صفحة تغيير كلمة المرور ← اللوحة. التحقق بخطوتين اختياري (D77): يفعّله المستخدم من «أمان الحساب» (رمز QR بتطبيق مصادقة)، وبعدها يُطلب الرمز في كل دخول جديد. هذه البيانات **محلية على جهازك فقط** ولا علاقة لها بأي خادم.

## 1. اختبارات قاعدة البيانات (تعمل الآن)
```bash
bash scripts/db-test.sh          # Podman (الافتراضي)
CONTAINER_RT=docker bash scripts/db-test.sh
```
- يشغّل حاوية `sufraa_testdb` من صورة Postgres الرسمية لـ Supabase (`public.ecr.aws/supabase/postgres:17.11.0.006`)، ويصفّر مخططاتي، ويطبّق كل `supabase/migrations/*.sql` بالترتيب، ثم يشغّل `supabase/tests/database/*.test.sql` (pgTAP).
- **لا يحتاج أي منفذ على الجهاز**: كل شيء عبر `podman exec`. لذلك يعمل حتى مع مشكلة تمرير المنافذ أدناه.
- `scripts/db-test-harness.sql` يضيف ما تأتي به GoTrue في الحقيقة (`auth.jwt()` و `auth.uid()` بصيغتي JWT) ويثبّت pgTAP. **في CI يُستخدم `supabase test db` الرسمي** بدلاً من هذا المشغّل، فلا يتأثر بهذا الملف.
- بعد pgTAP يشغّل `scripts/db-concurrency.sh` حالات **تزامن حقيقي** بجلستين منفصلتين (لا تُختبر داخل معاملة واحدة): D69، والبناء الأول للتقرير الشهري، وتفويض Admin بالمفتاح نفسه.
- صورة أخرى أو كلمة مرور: `DB_IMAGE=supabase/postgres:17.6.1.054 DB_PASSWORD=postgres CONTAINER_RT=docker bash scripts/db-test.sh` (الصور الأحدث تطلب كلمة المرور حتى عبر المقبس المحلي، فيمررها المشغّل).
- `db-test-harness.sql` يضيف أيضاً جدول `auth.sessions` مبسَّطاً (يوفره GoTrue في CI) لاختبار إنهاء الجلسات.
- آخر نتيجة (2026-10-31): 24 ملفاً، 585 تأكيداً (583 نجاح، و2 `TODO` مقصودان لبيانات المصحف المرخّصة D5-a)، و4 حالات تزامن ناجحة.

## 1.1 الويب (apps/web)
```bash
cd apps/web
npx pnpm@9.15.0 install        # مرة واحدة (أو pnpm إن ثبّتّه)
npx pnpm@9.15.0 test           # 160 اختبار وحدة (Vitest)
npx pnpm@9.15.0 typecheck
npx pnpm@9.15.0 build
```
- معاينة الواجهة بلا قاعدة بيانات: `apps/web/.env.local` (خارج git) بقيم Supabase وهمية، ثم الأمر `preview_start web` (انظر `.claude/launch.json`) أو `next dev apps/web -p 3100`.
- الدخول الفعلي يحتاج حزمة Supabase (القسم 2).
- `output: 'standalone'` معطل محلياً على ويندوز (EPERM للروابط الرمزية)، ويُفعَّل بـ `NEXT_OUTPUT=standalone` في الحاوية و CI.

## 2. حزمة Supabase الكاملة (`supabase start`) على Podman + WSL
**السبب الجذري لفشل الاتصال** (`ECONNREFUSED` على `127.0.0.1:54322`): مُرحِّل WSL يمرر منافذ الحاويات إلى ويندوز على **`[::1]` فقط**، بينما Supabase CLI يتصل بـ `127.0.0.1`. جُرِّب بلا جدوى: آلة rootful مع/بدون user-mode networking، وآلة rootless. التمرير نفسه يعمل (`localhost` و `::1`).

**الحل المعتمد** (بلا تغيير على النظام ولا صلاحيات إدارية):
1. آلة Podman مخصصة: `podman machine init sufraa --user-mode-networking` ثم `podman machine start sufraa`. (على WSL تعمل آلة واحدة في كل مرة؛ توقف الأخرى عند تشغيلها. آلتك القديمة `podman-machine-default` باقية بصورها.)
2. جسر `scripts/loopback-bridge.mjs`: `node scripts/loopback-bridge.mjs` يحوّل `127.0.0.1:{54321..54324}` إلى `[::1]`. يبقى يعمل في نافذة/خلفية أثناء التطوير.
3. `DOCKER_HOST=npipe:////./pipe/docker_engine` عند تشغيل `supabase`.
4. عُطِّلت في `supabase/config.toml` خدمات لا نستخدمها (edge_runtime، و analytics، و vector) لأنها تحتاج مقبس Docker.

```bash
export DOCKER_HOST=npipe:////./pipe/docker_engine
node scripts/loopback-bridge.mjs &      # مرة لكل جلسة عمل
npx supabase start
bash scripts/e2e.sh                     # اختبار التكامل الفعلي (القسم 3)
```

## 3. اختبار التكامل الفعلي (`scripts/e2e.sh`)
يشغّل خادم Next.js ضد Supabase المحلية، ثم `apps/web/e2e/*.e2e.test.ts` (Vitest) بجلسات حقيقية: إنشاء المدير بالسكربت، وتغيير كلمة المرور، وTOTP برمز محسوب، وAdmin API (إنشاء/تكرار/تعارض/إعادة تعيين/تعطيل)، وعزل المراكز عبر REST، وفحص سلسلة التدقيق.

## 4. النسخ الاحتياطي وتمرين الاستعادة
```bash
export DOCKER_HOST=npipe:////./pipe/docker_engine CONTAINER_CONNECTION=sufraa   # Podman: اسم الاتصال
node scripts/loopback-bridge.mjs 58321 58322 &       # جسر منافذ مشروع الهدف (54321/54322 للمصدر)
bash scripts/restore-drill.sh                        # نسخة، هدف نظيف، تشغيل تجريبي، استعادة، تحقق
```
- أضف `VERIFY_EMAIL` و `VERIFY_PASSWORD` لمستخدم موجود في المصدر ليتحقق التمرين من الدخول في الهدف.
- الهدف مشروع Supabase ثانٍ في `.rehearsal/` (خارج git) على المنافذ 58321 وما حولها. **لا تستخدم المنافذ 55224–55323 و55931–56030**: يحجزها ويندوز (Hyper-V).
- النسخ والاستعادة منفردين: `scripts/backup.sh` و `scripts/restore.sh` و `scripts/restore-verify.mjs` (التفاصيل في `ops/backup-restore.md` و `ops/vps-migration.md`).
- سكربتات bash تحوّل المسارات بـ `cygpath` للأدوات الأصلية في ويندوز (openssl، node، supabase CLI).

## حسابات الفحص المحلية (للمتصفح فقط، لا تُستعمل على الخادم)
- المدير: `verify-ui@example.org`.
- معلم «حلقة البقرة» (مركز الرمال): `t.yusuf@users.academy.local`.
- كلمة المرور نفسها للحسابين، وتُضبط محلياً بـ`update auth.users set encrypted_password = extensions.crypt('<كلمة المرور>', extensions.gen_salt('bf')) where email = '…'`.
