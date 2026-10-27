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

## بلا نطاق الآن: استخدم sslip.io
النطاق `app.141.147.106.208.sslip.io` يُحَلّ إلى عنوان الخادم نفسه، ويصدر له Let's Encrypt شهادة حقيقية (يلزم أن يكون المنفذ 80 مفتوحاً للإنترنت). عند توفر نطاقك الحقيقي: أنشئ موقعاً جديداً به، ثم أعد `provision.sh` بعنوانه، ثم أعد النشر (انظر «تغيير النطاق»).

## الخطوات
1. **على جهازك** (مرة): أنشئ أرشيف الكود من آخر commit: `git archive --format=tar.gz -o sufraa-source.tar.gz HEAD`.
2. انسخ إلى الخادم: `scp sufraa-source.tar.gz deploy/* root@<IP>:/root/sufraa/` (أو `rsync`).
3. **على الخادم** كـ root:
   ```bash
   mkdir -p /root/sufraa/src && tar -xzf /root/sufraa/sufraa-source.tar.gz -C /root/sufraa/src
   cd /root/sufraa/src/deploy
   bash provision.sh https://app.141.147.106.208.sslip.io     # Docker و Node والقاعدة و Auth والـ migrations
   bash release.sh /root/sufraa/sufraa-source.tar.gz          # بناء الويب وتشغيله
   ```
4. **CloudPanel** (واجهة `https://<IP>:8443`): أضف موقعاً من نوع **Reverse Proxy** للنطاق أعلاه بالعنوان `http://127.0.0.1:3000`، ثم أصدر شهادة Let's Encrypt من تبويب SSL/TLS.
5. أنشئ أول مدير (على الخادم، يطبع كلمة مؤقتة مرة واحدة):
   ```bash
   cd /opt/sufraa/current/app && set -a && . /opt/sufraa/app.env && set +a
   NEXT_PUBLIC_SUPABASE_URL=http://127.0.0.1:8000 node /root/sufraa/src/scripts/bootstrap-admin.mjs --email admin@yourdomain --name "مدير الأكاديمية"
   ```
6. ادخل من المتصفح، غيّر كلمة المرور، وفعّل التحقق بخطوتين.

## التحديث لاحقاً
أعد الخطوات 1–2 ثم `bash release.sh <الأرشيف>`: يبني إصداراً جديداً ويبدّله، ويتراجع تلقائياً إن لم يقلع. وإن تغيّرت migrations فشغّل `provision.sh` أولاً (يطبّق الجديد فقط).

## تغيير النطاق
1. أضف الموقع الجديد في CloudPanel وأصدر شهادته.
2. `bash provision.sh https://app.<نطاقك>` (يحدّث العنوان العام فقط، ولا يمس الأسرار).
3. أعد `release.sh` (العنوان العام يُثبَّت وقت البناء).
4. **كل الجلسات تنتهي** ويُعاد الدخول (مفتاح JWT لا يتغير، لكن الكوكي مرتبط بالأصل).
- `NEXT_PUBLIC_ACADEMY_DOMAIN` يبقى `academy.local` عمداً: هو معرّف داخلي لأسماء الدخول لا نطاق الموقع، وتغييره يكسر حسابات الطلاب.

## الأمان والتشغيل
- جدار ناري: افتح `22` و`80` و`443` (و`8443` لـ CloudPanel، والأفضل تقييده بعنوانك). على Oracle Cloud افتح المنافذ أيضاً في Security List/NSG.
- الأسرار في `/opt/sufraa/stack/.env` و`/opt/sufraa/app.env` (600). **انسخ `.env` إلى مدير كلمات مرور الآن**: فقد `JWT_SECRET` يعني إعادة إصدار المفاتيح وإنهاء الجلسات.
- **النسخ الاحتياطي**: لم يُفعَّل بعد. حتى ذلك: `docker compose -f /opt/sufraa/stack/docker-compose.yml exec -T db pg_dump -U postgres -Fc postgres > /root/backup-$(date +%F).dump` ثم انقله خارج الخادم. (النسخ المشفر المؤتمت: `docs/ops/backup-restore.md`، وهو من بنود D34.)
- السجلات: `journalctl -u sufraa-web -f` و`docker compose -f /opt/sufraa/stack/docker-compose.yml logs -f auth rest`.
- هذه **بروفة D34** العملية: دوّن في `docs/ops/migration-rehearsal.md` ما تعثّر.
