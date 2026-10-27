# سجل بروفة الانتقال إلى VPS (D34)

## 2026-10-28: أول نشر فعلي (Oracle Cloud، Ubuntu 26.04، 4 vCPU و23GB، CloudPanel 6.0.8)
**النتيجة**: القاعدة (Postgres 17.11) وAuth (v2.197.0) وPostgREST (v16.5) والبوابة تعمل بـ Docker، وطُبِّقت 22 migration بلا خطأ، والويب (Next.js standalone) تحت systemd على `127.0.0.1:3000`، وموقع Reverse Proxy في CloudPanel، وأُنشئ المدير الأول، وسجل الدخول عبر وكيل التطبيق يعمل.

### ما تعثّر وكيف عولج
| # | المشكلة | الحل |
|---|---|---|
| 1 | صورة `supabase/postgres` تنشئ الأدوار **بلا كلمات مرور**: فشل Auth بـ `password authentication failed for supabase_auth_admin` | `provision.sh` يضبط كلمات مرور `authenticator` و`supabase_auth_admin` من سرّ الحزمة بعد صحة القاعدة وقبل تشغيل Auth |
| 2 | `psql -U supabase_admin` بلا `-d postgres` يفشل (يبحث عن قاعدة بنفس اسم المستخدم) | `-d postgres` صريح |
| 3 | الدخول على الخادم بمستخدم `ubuntu` لا `root` | كل أوامر النشر عبر `sudo` |
| 4 | `ls`/`cd` داخل `/opt/sufraa/releases` يتطلبان root | تنفيذ كتلة كاملة بـ `sudo bash -c` |
| 5 | **المنفذان 80 و443 مغلقان من الإنترنت** رغم `ufw` (قاعدة الشبكة في Oracle Cloud)، بينما 8443 مفتوح | يجب فتح 80 و443 في Security List/NSG للـ VCN: شرط لشهادة Let's Encrypt وللوصول |

### حالة الإنتاج بعد البروفة (لم تكتمل)
- شهادة TLS لـ `app.141.147.106.208.sslip.io`: **لم تُصدَر** (تنتظر فتح 80/443 في Oracle، ثم زر Let's Encrypt في CloudPanel).
- النسخ الاحتياطي المؤتمت والمشفر: **لم يُفعَّل** (مرتبط ببنود D34-أ/ب).
- لم تُقَس أزمنة RPO/RTO (D34-د).
