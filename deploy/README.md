# النشر على خادم Ubuntu مع CloudPanel

## البنية
```
المتصفح ──HTTPS──► CloudPanel (nginx، المنفذان 80/443) ──► 127.0.0.1:3000  Next.js (systemd: sufraa-web)
                                                              │  /auth/v1، /rest/v1 (وكيل next.config)
                                                              ▼
                                                  127.0.0.1:8000  بوابة nginx داخلية (Docker)
                                                    ├─ Auth (GoTrue v2.197.0)   :9999
                                                    └─ PostgREST v16.5          :3001
                                                  127.0.0.1:5432  Postgres 17 (supabase/postgres) ← بياناتك في volume
```
- **كل شيء على `127.0.0.1`** ما عدا CloudPanel: لا منفذ للقاعدة ولا Auth على الإنترنت.
- **أصل واحد وشهادة واحدة**: واجهات Supabase تُخدَم من نطاق التطبيق نفسه (بلا CORS).
- لا Realtime ولا Storage الآن (لا تستخدمهما المراحل المنجزة)؛ يُضافان إلى `docker-compose.yml` عند الحاجة.

## العنوان الحالي
التطبيق على **`https://app.sufaraaalquran.com`** (D99)، وهو المحفوظ في `PUBLIC_URL` في `/opt/sufraa/stack/.env`.
**لا تمرّر لـ`provision.sh` عنواناً غيره** (مثل `app.141.147.106.208.sslip.io` القديم): يغيّر عنوان التطبيق، ويُنهي جلسات الجميع، ويكسر الدخول حتى يُعاد النشر بالعنوان الصحيح.
تغيير العنوان عمداً له قسمه («تغيير النطاق»).

## التثبيت الأول (خادم جديد)
1. **على جهازك**: أنشئ أرشيف الكود من آخر commit: `git archive --format=tar.gz -o sufraa-source.tar.gz HEAD`.
2. انسخ إلى الخادم: `scp sufraa-source.tar.gz deploy/* <المستخدم>@<IP>:` ثم انقلها بـ`sudo` إلى `/root/sufraa/` (أو `rsync`).
3. **على الخادم** كـ root (`sudo -i`)، بعنوان نطاقك:
   ```bash
   mkdir -p /root/sufraa/src && tar -xzf /root/sufraa/sufraa-source.tar.gz -C /root/sufraa/src
   cd /root/sufraa/src/deploy
   bash provision.sh https://app.<نطاقك>                       # Docker و Node والقاعدة و Auth والـ migrations
   bash release.sh /root/sufraa/sufraa-source.tar.gz          # بناء الويب وتشغيله
   ```
4. **CloudPanel** (واجهة `https://<IP>:8443`): أضف موقعاً من نوع **Reverse Proxy** للنطاق أعلاه بالعنوان `http://127.0.0.1:3000`، ثم أصدر شهادة Let's Encrypt من تبويب SSL/TLS.
5. أنشئ أول مدير (على الخادم، يطبع كلمة مؤقتة مرة واحدة):
   ```bash
   cd /opt/sufraa/current/app && set -a && . /opt/sufraa/app.env && set +a
   NEXT_PUBLIC_SUPABASE_URL=http://127.0.0.1:8000 node /root/sufraa/src/scripts/bootstrap-admin.mjs --email admin@yourdomain --name "مدير النظام"
   ```
6. ادخل من المتصفح، غيّر كلمة المرور، وفعّل التحقق بخطوتين.
   هذا الحساب **مدير النظام** لا مدير الأكاديمية. مدير الأكاديمية حساب شخص بعينه يُمنح دور «مدير الأكاديمية» من صفحته في «المعلمون والطاقم» (D155)، ولا يحمل دور مدير النظام إلا إن مُنح له صراحة.

## التحديث لاحقاً (كل نشر)
الدخول بمستخدم `ubuntu` ثم `sudo` (دخول root مباشرة مرفوض). على الخادم كـ root:
```bash
pg() { docker compose -f /opt/sufraa/stack/docker-compose.yml exec -T db "$@"; }
pg pg_dump -U postgres -Fc postgres > /root/before-dNNN.dump && pg pg_restore -f /dev/null < /root/before-dNNN.dump   # نسخة قبل النشر، وتُقرأ كاملة
tar -xzf /root/sufraa/sufraa-source.tar.gz -C /root/sufraa/src && cd /root/sufraa/src/deploy
bash provision.sh "$(sed -n 's/^PUBLIC_URL=//p' /opt/sufraa/stack/.env)"   # العنوان الحالي نفسه: يطبّق الـ migrations الجديدة فقط
bash release.sh /root/sufraa/sufraa-source.tar.gz                         # يبني ويبدّل، ويتراجع تلقائياً إن لم يقلع
```
- `provision.sh` لازم فقط إن تغيّرت migrations، ويعيد تشغيل البوابة لثوانٍ.
- `release.sh` يُبقي آخر ثلاثة إصدارات في `/opt/sufraa/releases`.

## تغيير النطاق
1. أضف الموقع الجديد في CloudPanel وأصدر شهادته.
2. `bash provision.sh https://app.<نطاقك>` (يحدّث العنوان العام فقط، ولا يمس الأسرار).
3. أعد `release.sh` (العنوان العام يُثبَّت وقت البناء).
4. **كل الجلسات تنتهي** ويُعاد الدخول (مفتاح JWT لا يتغير، لكن الكوكي مرتبط بالأصل).
5. **صفحة الهبوط (D99)**: إن كان عنوان التطبيق `https://app.<نطاقك>` فالنطاق الرئيسي `<نطاقك>` و`www.<نطاقك>` يعرضان صفحة الهبوط. أضف لكل منهما موقع Reverse Proxy في CloudPanel إلى `http://127.0.0.1:3000` بشهادته؛ لا إعداد آخر.
7. انسخ مقطع `location ^~ /realtime/v1/` (التحديث الحي) من Vhost الموقع القديم إلى Vhost موقع التطبيق الجديد؛ CloudPanel لا يضيفه تلقائياً.
6. أبقِ موقع العنوان القديم يعمل: رموز QR في الشهادات المطبوعة تحمله.
- `NEXT_PUBLIC_ACADEMY_DOMAIN` يبقى `academy.local` عمداً: هو معرّف داخلي لأسماء الدخول لا نطاق الموقع، وتغييره يكسر حسابات الطلاب.

## النسخ الاحتياطي اليومي (D82)
**المكونات**: `backup-server.sh` (قاعدة البيانات + ملفات الأرشيف + أعداد الصفوف والأدوار ← حزمة مشفرة بـ age ← R2) و`restore-drill-server.sh` (بروفة استعادة في حاوية مؤقتة) و`sufaraa-backup.timer`.
**الأسرار** (مجلد `/etc/sufaraa`، 700، root؛ **لا تدخل النسخة**):
- `r2.env`: `R2_ACCESS_KEY_ID` و`R2_SECRET_ACCESS_KEY` و`R2_BUCKET` و`R2_ENDPOINT`. المفتاح مقيَّد بالـ bucket بصلاحية Object Read & Write (لذلك `--s3-no-check-bucket`).
- `backup-recipients.txt`: المفتاح العام لـ age لكل شخص مخوَّل (سطر لكل مفتاح). **المفتاح الخاص لا يوضع على الخادم.**

**التثبيت** (مرة، من مجلد deploy في نسخة الكود، كـ root): `bash install-backup.sh` ← يثبّت السكربتين في `/usr/local/sbin` ويفعّل المؤقت ويشغّل نسخة أولى ويعرض نتيجتها.
**المتابعة**: `systemctl list-timers sufaraa-backup.timer` و`journalctl -u sufaraa-backup -n 30`.
**الاحتفاظ**: يومية 30 يوماً (`daily/`)، وشهرية سنة (`monthly/`، نسخة اليوم الأول)، و7 محلياً في `/var/backups/sufaraa`.
**بروفة الاستعادة** (شهرياً، وبعد أي تغيير كبير): انسخ ملف المفتاح الخاص مؤقتاً إلى الخادم ثم `sufaraa-restore-drill latest /root/key.txt` ← يطابق عدد صفوف كل جدول (ومنها الحسابات `auth.users`) ← **ثم `shred -u /root/key.txt`**.
**ملاحظة rclone 1.60**: خطأ `501 NotImplemented` في المحاولة الأولى مع R2 عابر وتُعيده المحاولات؛ والسكربت يتحقق من الحجم بعد الرفع. تحديث rclone يزيله (`curl https://rclone.org/install.sh | bash`).

## تشفير رقم الهوية (D29/D82)
الرقم يُشفَّر في خادم التطبيق (AES-256-GCM) بمفتاح في `/etc/sufaraa/pii.env`، ولا يدخل القاعدة ولا النسخ الاحتياطية. **فقد المفتاح = فقد كل أرقام الهوية.**
1. **قبل نشر الإصدار الذي يحمله** (مرة، كـ root من مجلد deploy): `bash install-pii-key.sh` ← يولّد المفتاح إن لم يوجد (لا يغيّر مفتاحاً قائماً أبداً) ويربطه بخدمة الويب بملف drop-in (`sufraa-web.service.d/pii.conf`، لا يمسحه provision.sh).
2. **احفظ نسختي المفتاح فوراً**: `bash install-pii-key.sh --show` ← مدير كلمات المرور + نسخة مطبوعة عند شخص ثانٍ (D82-2).
3. انشر كالمعتاد (`provision.sh` ثم `release.sh`).
4. ✅ **التحويل تم على الخادم (2026-10-31)**: 24 رقماً، والمتبقي 0. سكربت التحويل حُذف بعد ذلك، وهجرة `20261031000015` تحذف الأعمدة النصية (وترفض التطبيق إن وُجد رقم غير مشفر).
5. **لاحقاً** (إصدار منفصل): هجرة تحذف الأعمدة النصية القديمة، وترفض التنفيذ إن بقي رقم غير محوَّل.

## الشهادات (المرحلة 8، D91)
مرة واحدة، كـ root من مجلد deploy **بعد** `provision.sh` و`release.sh` للإصدار الذي يحمل الشهادات:
1. `bash install-certificates.sh`: يثبّت Chromium الخفي (لرسم الشهادات PDF على الخادم) في `/opt/sufraa/browsers`، ويولّد **مفتاح الختم** Ed25519 في `/etc/sufaraa/cert.env` (لا يغيّر مفتاحاً قائماً)، ويربطه بخدمة الويب.
2. `bash install-certificates.sh --show`: احفظ الأسطر الثلاثة في مدير كلمات المرور ونسخة مطبوعة عند الشخص الثاني (كمفتاح الهوية).
3. من الواجهة: «الشهادات ← القوالب والموقّعون»: أضف الموقّعين وارفع صور توقيعاتهم (PNG بخلفية شفافة)، ثم القوالب.

ملفات الشهادات وصور التوقيعات في `/opt/sufraa/data/certificates` و`signatures` (700)، وتدخل النسخة الاحتياطية المشفرة.

## الأمان والتشغيل
- جدار ناري: افتح `22` و`80` و`443` (و`8443` لـ CloudPanel، والأفضل تقييده بعنوانك). على Oracle Cloud افتح المنافذ أيضاً في Security List/NSG.
- الأسرار في `/opt/sufraa/stack/.env` و`/opt/sufraa/app.env` (600). **انسخ `.env` إلى مدير كلمات مرور الآن**: فقد `JWT_SECRET` يعني إعادة إصدار المفاتيح وإنهاء الجلسات.
- **النسخ الاحتياطي (D82)**: يومي 02:17، مشفَّر بـ age، إلى Cloudflare R2، بتحقق بعد الرفع. انظر القسم التالي.
- السجلات: `journalctl -u sufraa-web -f` و`docker compose -f /opt/sufraa/stack/docker-compose.yml logs -f auth rest`.
- هذه **بروفة D34** العملية: دوّن في `docs/ops/migration-rehearsal.md` ما تعثّر.
