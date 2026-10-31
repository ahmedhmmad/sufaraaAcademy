#!/usr/bin/env bash
# اختبارات التزامن الحقيقي (جلستان منفصلتان) لما لا يُختبر داخل معاملة pgTAP واحدة.
# يستدعيه scripts/db-test.sh بعد pgTAP، على القاعدة نفسها (المخططات تُصفَّر في كل تشغيل، فالتجهيزات هنا تُثبَّت).
# كل حالة: الجلسة أ تنفّذ العملية وتُبقي معاملتها مفتوحة ثانيتين، والجلسة ب تنفّذ العملية نفسها في أثنائها؛
# المتوقع أن تنتظر ب ثم تحصل على خطأ صريح (لا تكرار ولا 500).
set -uo pipefail

RT="${RT:?}"
NAME="${NAME:?}"
DB="${DB:-postgres}"
psql_c() { "$RT" exec -i -e PGPASSWORD="${DB_PASSWORD:-postgres}" "$NAME" psql -U postgres -v ON_ERROR_STOP=1 -q -At -d "$DB" "$@"; }

fail=0
as_user() { # $1 = معرّف المستخدم، $2 = SQL
  printf "begin;\nselect set_config('request.jwt.claims', '{\"sub\": \"%s\", \"aal\": \"aal1\", \"role\": \"authenticated\"}', true);\nset local role authenticated;\n%s\n" "$1" "$2"
}

# race <الاسم> <المستخدم> <SQL العملية> <نمط متوقع في مخرجات ب> [<SQL تحقق بعد الانتهاء> <القيمة المتوقعة>]
race() {
  local name="$1" user="$2" sql="$3" expect="$4" check="${5:-}" want="${6:-}"
  local out_a out_b
  out_a=$(mktemp) out_b=$(mktemp)
  { as_user "$user" "$sql"; printf "select pg_sleep(2);\ncommit;\n"; } | psql_c >"$out_a" 2>&1 &
  local pid_a=$!
  sleep 0.7
  { as_user "$user" "$sql"; printf "commit;\n"; } | psql_c >"$out_b" 2>&1
  wait "$pid_a"
  local ok=1
  grep -q "ERROR" "$out_a" && ok=0
  grep -Eq "$expect" "$out_b" || ok=0
  if [ -n "$check" ]; then
    local got
    got=$(printf "%s\n" "$check" | psql_c 2>&1)
    [ "$got" = "$want" ] || { ok=0; echo "  تحقق: المتوقع $want، الفعلي $got"; }
  fi
  if [ "$ok" = 1 ]; then echo "PASS: concurrency $name"; else
    echo "FAIL: concurrency $name"; echo "  أ: $(tr '\n' ' ' <"$out_a")"; echo "  ب: $(tr '\n' ' ' <"$out_b")"; fail=1
  fi
  rm -f "$out_a" "$out_b"
}

# ---------------------------------------------------------------- تجهيزات مثبَّتة
psql_c <<'SQL'
insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('cc000000-0000-0000-0000-00000000000a', 'مركز التزامن', 'CONC', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('ac000000-0000-0000-0000-000000000001', 'مدير التزامن', 'conc.admin', 'staff'),
  ('ac000000-0000-0000-0000-000000000003', 'معلم التزامن', 'conc.teacher', 'staff'),
  ('ac000000-0000-0000-0000-000000000011', 'طالب التزامن', 'conc.student', 'student');
insert into public.user_global_roles (user_id, role) values ('ac000000-0000-0000-0000-000000000001', 'admin');
insert into public.center_memberships (user_id, center_id, role) values
  ('ac000000-0000-0000-0000-000000000003', 'cc000000-0000-0000-0000-00000000000a', 'teacher');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('5c000000-0000-0000-0000-000000000001', 'ac000000-0000-0000-0000-000000000011', 'cc000000-0000-0000-0000-00000000000a', current_date - 30);
insert into public.circles (id, center_id, name, type) values
  ('cc100000-0000-0000-0000-00000000000a', 'cc000000-0000-0000-0000-00000000000a', 'حلقة التزامن', 'hifz');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('cc100000-0000-0000-0000-00000000000a', 'ac000000-0000-0000-0000-000000000003', 'main', current_date - 30);
insert into public.enrollments (student_id, circle_id, start_date) values
  ('5c000000-0000-0000-0000-000000000001', 'cc100000-0000-0000-0000-00000000000a', current_date - 30);
insert into public.circle_schedule_slots (circle_id, weekday, valid_from)
  select 'cc100000-0000-0000-0000-00000000000a', d, current_date - 30 from generate_series(1, 7) d;
SQL

# ---------------------------------------------------------------- D69: سجل واحد من النوع في اليوم
race "D69 حفظ جديد متزامن بمعرّفي عملية مختلفين" ac000000-0000-0000-0000-000000000001 \
  "select public.create_work('5c000000-0000-0000-0000-000000000001', 'cc100000-0000-0000-0000-00000000000a', 'new_memorization', 4, p_client_op_id => gen_random_uuid());" \
  "work_already_recorded_today" \
  "select count(*) from public.student_work where student_id = '5c000000-0000-0000-0000-000000000001' and kind = 'new_memorization' and voided_at is null;" "1"

race "D69 إعادة إرسال متزامنة بالمعرّف نفسه ترجع السجل الأصلي" ac000000-0000-0000-0000-000000000001 \
  "select public.create_work('5c000000-0000-0000-0000-000000000001', 'cc100000-0000-0000-0000-00000000000a', 'review', 4, p_client_op_id => 'cc900000-0000-0000-0000-000000000001') ->> 'kind';" \
  "^review$" \
  "select count(*) from public.student_work where student_id = '5c000000-0000-0000-0000-000000000001' and kind = 'review' and voided_at is null;" "1"

# ---------------------------------------------------------------- التقرير الشهري: البناء الأول المتزامن
race "بناء التقرير الشهري لأول مرة من جلستين" ac000000-0000-0000-0000-000000000001 \
  "select public.build_monthly_report('cc100000-0000-0000-0000-00000000000a', current_date) -> 'report' ->> 'status';" \
  "^draft$" \
  "select count(*) from public.monthly_reports where circle_id = 'cc100000-0000-0000-0000-00000000000a';" "1"

# ---------------------------------------------------------------- Admin API: طلبان أولان متزامنان بمفتاح التكرار نفسه
race "تفويض Admin متزامن بالمفتاح نفسه يعيد النية نفسها" ac000000-0000-0000-0000-000000000001 \
  "select public.authorize_admin_action('users.disable', null, jsonb_build_object('user_id', 'ac000000-0000-0000-0000-000000000003', 'reason', 'اختبار التزامن'), 'cc900000-0000-0000-0000-0000000000a1') ->> 'status';" \
  "^authorized$" \
  "select count(*) from private.admin_intents where idempotency_key = 'cc900000-0000-0000-0000-0000000000a1';" "1"

exit $fail
