#!/usr/bin/env bash
# يمسح قاعدة التطوير المحلية بالكامل ويعيد بناءها: migrations ← مدير جديد ← (اختيارياً) استيراد نموذج الدورات COURSES_XLSX=ملف.xlsx.
# **مدمِّر**: كل بيانات التطوير المحلية (بما فيها حساباتك التجريبية وتسجيل MFA) تُحذف. لا يعمل إلا على عنوان محلي.
#   bash scripts/reset-demo.sh                       (يطلب تأكيداً)
#   bash scripts/reset-demo.sh --yes --admin-email me@example.org
set -euo pipefail
export MSYS_NO_PATHCONV=1
cd "$(dirname "$0")/.."

YES=0
EMAIL="admin@example.org"
while [ $# -gt 0 ]; do
  case "$1" in
    --yes) YES=1 ;;
    --admin-email) EMAIL="$2"; shift ;;
  esac
  shift
done

if [ "$YES" != 1 ]; then
  read -r -p "سيُمسح كل ما في قاعدة التطوير المحلية. اكتب yes للمتابعة: " ans
  [ "$ans" = "yes" ] || { echo "أُلغي"; exit 1; }
fi

export DOCKER_HOST="${DOCKER_HOST:-npipe:////./pipe/docker_engine}"
npx --yes supabase@latest db reset --local --yes
set -a; . apps/web/.env.local; set +a
node scripts/bootstrap-admin.mjs --email "$EMAIL" --name "مدير الأكاديمية" --force
if [ -n "${COURSES_XLSX:-}" ]; then node scripts/import-courses-form.mjs "$COURSES_XLSX" "${COURSES_CREDS_CSV:-courses-credentials.csv}"; fi
echo
echo "جاهز. شغّل الويب (bash scripts/dev-up.sh) وادخل بحساب المدير أعلاه، ثم فعّل التحقق بخطوتين."
