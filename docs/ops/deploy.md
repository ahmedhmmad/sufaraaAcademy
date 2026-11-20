# البيئات والنشر و CI

## 1. البيئات
| البيئة | Supabase | الويب | البيانات |
|---|---|---|---|
| local | `supabase start` (Docker) | `pnpm dev` | `seed/test` |
| staging | مشروع Free (D16) | Vercel preview أو staging (D15) | `seed/test`، أو نسخة إنتاج **مخفاة الهوية** |
| production | مشروع Pro | Vercel أو VPS (D15) | حقيقية |

## 2. CI (GitHub Actions، D20)
**لكل PR**:
1. `pnpm install --frozen-lockfile`.
2. lint و typecheck (الويب)، و `flutter analyze`.
3. gitleaks، وفحص `service_role`، و `osv-scanner`.
4. `supabase start`، ثم `supabase db reset` (كل الـ migrations من الصفر + seed)، ثم `supabase db diff` فارغ.
5. `supabase test db` (pgTAP: RLS، والمصفوفة المولَّدة، وقواعد العمل، والتزامن).
6. `rls_coverage`.
7. `tests/api` (Vitest، بتوكن كل دور).
8. Vitest (الويب) و `flutter test`، بما فيه test-vectors.
9. تكامل المزامنة (عميل Dart محاكٍ)، من المرحلة 3.

**عند الـ merge إلى `main`**: كل ما سبق، ثم Playwright E2E، ثم `supabase db push` إلى staging، ثم نشر الويب على staging، ثم smoke tests.

**الإصدار إلى الإنتاج** (tag يدوي `vX.Y.Z`):
1. موافقة يدوية في GitHub Environment.
2. نسخة احتياطية فورية (backup.sh).
3. `supabase db push` إلى الإنتاج.
4. نشر الويب.
5. smoke tests.
6. تسجيل في CHANGELOG.

**Flutter**: بناء الإصدارات عبر CI، والتوزيع الداخلي (Firebase App Distribution أو TestFlight)، ثم المتاجر. و `min_app_version` في `/config` لا يُرفع إلا بعد توفر الإصدار في المتاجر.

## 3. قواعد الـ migrations
- ملف لكل تغيير، ولا تعديل لـ migration بعد دمجها.
- **التغيير الكاسر على مرحلتين**: (1) إضافة الجديد ودعم القديم، (2) الإزالة بعد أن يصبح `min_app_version` يدعم الجديد.
- كل migration تمر على لقطة staging في CI قبل الإنتاج.
- لا `DROP` لبيانات دون نسخة احتياطية مؤكدة في نفس اليوم.

## تنزيل PDF من الخادم (D139)
زر «تنزيل PDF» يستعمل Chromium نفسه المثبَّت للشهادات (`/opt/sufraa/browsers`، `install-certificates.sh`) ويفتح صفحات الطباعة على `http://127.0.0.1:$PORT` (أو `PDF_RENDER_ORIGIN`). إن تعذّر Chromium تظهر للمستخدم رسالة ويبقى زر «نسخة PDF» يعمل.
