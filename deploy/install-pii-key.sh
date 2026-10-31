#!/usr/bin/env bash
# مفتاح تشفير رقم الهوية (D29/D82). يُشغَّل كـ root من مجلد deploy مرة واحدة (آمن عند التكرار: لا يغيّر مفتاحاً قائماً أبداً).
#   bash install-pii-key.sh          يولّد المفتاح إن لم يوجد، ويربطه بخدمة الويب، ويعيد تشغيلها
#   bash install-pii-key.sh --show   يعرض المفتاح لحفظ نسختيه (مدير كلمات المرور + نسخة مطبوعة عند شخص ثانٍ)
# المفتاح في /etc/sufaraa/pii.env (لا في /opt/sufraa/app.env: provision.sh يعيد كتابة app.env)، ولا يدخل النسخ الاحتياطية.
# فقده = فقد كل أرقام الهوية المشفرة نهائياً.
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "شغّله كـ root"; exit 1; }
F=/etc/sufaraa/pii.env
mkdir -p /etc/sufaraa; chmod 700 /etc/sufaraa
if [ "${1:-}" = "--show" ]; then
  [ -s "$F" ] || { echo "لا مفتاح بعد"; exit 1; }
  echo "احفظ السطر التالي كاملاً في مدير كلمات المرور، ونسخة مطبوعة عند الشخص الثاني. لا ترسله لأحد:"
  cat "$F"; exit 0
fi
if [ -s "$F" ]; then
  echo "المفتاح موجود مسبقاً ($F): لم يتغير."
else
  ( umask 077; echo "PII_ENCRYPTION_KEY=$(openssl rand -base64 32)" > "$F" )
  echo "وُلِّد مفتاح جديد في $F"
fi
chown root:root "$F"; chmod 600 "$F"
grep -Eq '^PII_ENCRYPTION_KEY=[A-Za-z0-9+/]{43}=$' "$F" || { echo "صيغة المفتاح في $F غير صحيحة"; exit 1; }
# drop-in: لا يمسحه provision.sh حين يعيد كتابة sufraa-web.service (systemd يقرأ الملف كـ root قبل خفض الصلاحية)
mkdir -p /etc/systemd/system/sufraa-web.service.d
printf '[Service]\nEnvironmentFile=%s\n' "$F" > /etc/systemd/system/sufraa-web.service.d/pii.conf
systemctl daemon-reload
if systemctl is-active --quiet sufraa-web; then systemctl restart sufraa-web; echo "أُعيد تشغيل خدمة الويب بالمفتاح."; fi
echo "التالي: احفظ نسختي المفتاح الآن:  bash $0 --show"
