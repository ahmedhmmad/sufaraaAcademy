#!/usr/bin/env bash
# يشغّل اختبارات pgTAP داخل حاوية Postgres (صورة Supabase الرسمية) دون أي منفذ.
# للتطوير المحلي حيث لا يعمل تمرير المنافذ (Podman على WSL). في CI يُستخدم: supabase test db
#   CONTAINER_RT=docker bash scripts/db-test.sh   # لاستخدام Docker بدل Podman
set -euo pipefail
export MSYS_NO_PATHCONV=1
cd "$(dirname "$0")/.."

RT="${CONTAINER_RT:-podman}"
IMG="${DB_IMAGE:-public.ecr.aws/supabase/postgres:17.11.0.006}"
NAME="${DB_TEST_CONTAINER:-sufraa_testdb}"
DB=postgres

if ! "$RT" ps --format '{{.Names}}' | grep -qx "$NAME"; then
  "$RT" rm -f "$NAME" >/dev/null 2>&1 || true
  "$RT" run -d --name "$NAME" -e POSTGRES_PASSWORD="${DB_PASSWORD:-postgres}" "$IMG" >/dev/null
fi

# الصور الأحدث تطلب كلمة المرور حتى عبر المقبس المحلي (supabase_admin بـ scram)
psql_() { "$RT" exec -i -e PGPASSWORD="${DB_PASSWORD:-postgres}" "$NAME" psql -U postgres -v ON_ERROR_STOP=1 -q "$@"; }

# الإقلاع الأول يعيد تشغيل Postgres داخلياً: ننتظر ثلاث إجابات متتالية ناجحة
ok=0
for _ in $(seq 1 90); do
  if psql_ -d "$DB" -Atc 'select 1' >/dev/null 2>&1; then ok=$((ok + 1)); else ok=0; fi
  [ "$ok" -ge 3 ] && break
  sleep 1
done
[ "$ok" -ge 3 ] || { echo "قاعدة البيانات لم تجهز"; exit 2; }

# تصفير مخططاتي قبل كل تشغيل (الخدمات الخلفية تمنع نسخ القاعدة كقالب)
psql_ -d "$DB" <<'SQL'
drop schema if exists private cascade;
drop schema if exists audit cascade;
drop schema if exists ref cascade;
drop schema if exists public cascade;
create schema public;
grant usage on schema public to anon, authenticated, service_role;
grant all on schema public to postgres;
SQL

"$RT" exec -i -e PGPASSWORD="${DB_PASSWORD:-postgres}" "$NAME" psql -U supabase_admin -v ON_ERROR_STOP=1 -q -d "$DB" < scripts/db-test-harness.sql

# جلسة واحدة لكل الهجرات كما يفعل supabase CLI في CI: الدالة المؤقتة المكررة (pg_temp) تفشل هنا أيضاً
for f in supabase/migrations/*.sql; do
  printf '\\echo migration: %s\n' "$f"
  cat "$f"
  echo
done | psql_ -d "$DB"

fail=0
for t in supabase/tests/database/*.test.sql; do
  if out=$(psql_ -d "$DB" -At < "$t" 2>&1); then
    echo "$out"
    if echo "$out" | grep -E '^not ok|^# Looks like' | grep -vq '# TODO'; then fail=1; echo "FAIL: $t"; else echo "PASS: $t"; fi
  else
    echo "$out"; fail=1; echo "FAIL (sql error): $t"
  fi
done
# التزامن الحقيقي (جلستان): ما لا يُختبر داخل معاملة pgTAP واحدة
if ! RT="$RT" NAME="$NAME" DB="$DB" bash scripts/db-concurrency.sh; then fail=1; fi
exit $fail
