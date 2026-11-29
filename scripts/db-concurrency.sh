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

# race <الاسم> <المستخدم> <SQL العملية> <نمط متوقع في مخرجات ب> [<SQL تحقق بعد الانتهاء> <القيمة المتوقعة>] [<مستخدم الجلسة ب>]
race() {
  local name="$1" user="$2" sql="$3" expect="$4" check="${5:-}" want="${6:-}" user_b="${7:-$2}"
  local out_a out_b
  out_a=$(mktemp) out_b=$(mktemp)
  { as_user "$user" "$sql"; printf "select pg_sleep(2);\ncommit;\n"; } | psql_c >"$out_a" 2>&1 &
  local pid_a=$!
  sleep 0.7
  { as_user "$user_b" "$sql"; printf "commit;\n"; } | psql_c >"$out_b" 2>&1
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

# ---------------------------------------------------------------- AC-5.2: اعتمادان متزامنان للخطوة نفسها من شخصين مخوَّلين
psql_c <<'SQL'
insert into public.profiles (id, full_name, username, account_kind) values
  ('ac000000-0000-0000-0000-000000000002', 'مشرف التزامن 1', 'conc.sup1', 'staff'),
  ('ac000000-0000-0000-0000-000000000004', 'مشرف التزامن 2', 'conc.sup2', 'staff');
insert into public.center_memberships (user_id, center_id, role) values
  ('ac000000-0000-0000-0000-000000000002', 'cc000000-0000-0000-0000-00000000000a', 'center_supervisor');
-- D101: لمركز مشرف واحد، فالمعتمِد الثاني المخوَّل للخطوة نفسها سكرتير (D87: الصلاحيات نفسها)
insert into public.user_global_roles (user_id, role) values ('ac000000-0000-0000-0000-000000000004', 'secretary');
insert into public.workflow_definitions (id, entity_type, name, priority) values ('cc800000-0000-0000-0000-000000000001', 'certificate', 'تزامن', 1000);
insert into public.workflow_steps (definition_id, step_no, name, approver_permissions, scope) values
  ('cc800000-0000-0000-0000-000000000001', 1, 'المركز', '{requests.approve:center}', 'entity_center'),
  ('cc800000-0000-0000-0000-000000000001', 2, 'الإدارة', '{requests.approve:general}', 'academy');
insert into public.workflow_instances (id, entity_type, entity_id, center_id, requester_id, definition_id, definition_snapshot)
select 'cc810000-0000-0000-0000-000000000001', 'certificate', gen_random_uuid(), 'cc000000-0000-0000-0000-00000000000a',
       'ac000000-0000-0000-0000-000000000003', 'cc800000-0000-0000-0000-000000000001',
       '{"steps":[{"step_no":1,"name":"المركز","approver_permissions":["requests.approve:center"],"scope":"entity_center"},{"step_no":2,"name":"الإدارة","approver_permissions":["requests.approve:general"],"scope":"academy"}]}';
SQL
race "AC-5.2 اعتمادان متزامنان للخطوة نفسها من مشرفين" ac000000-0000-0000-0000-000000000002 \
  "select public.act_on_approval('cc810000-0000-0000-0000-000000000001', 1, 1, 'approve', null) ->> 'current_step';" \
  "stale_version|invalid_state" \
  "select count(*) from public.workflow_actions where instance_id = 'cc810000-0000-0000-0000-000000000001';" "1" \
  ac000000-0000-0000-0000-000000000004

# Finance vouchers compete for one receipt; both operators previewed the same balance.
psql_c <<'SQL'
select set_config('request.jwt.claims','{"sub":"ac000000-0000-0000-0000-000000000001","aal":"aal2","role":"authenticated"}',false);
select public.set_finance_center_disbursement('cc000000-0000-0000-0000-00000000000a',true);
select public.record_finance_receipt(p_center := 'cc000000-0000-0000-0000-00000000000a',
  p_operation := gen_random_uuid(),p_on := current_date,p_amount := 100,p_currency := 'EGP',p_method := 'cash');
insert into public.finance_vouchers (id,center_id,title,kind,status,amounts,created_by) values
  ('cc910000-0000-0000-0000-000000000001','cc000000-0000-0000-0000-00000000000a','مصروف التزامن الأول',
    'expense','approved','{"EGP":"80"}', 'ac000000-0000-0000-0000-000000000001'),
  ('cc910000-0000-0000-0000-000000000002','cc000000-0000-0000-0000-00000000000a','مصروف التزامن الثاني',
    'expense','approved','{"EGP":"80"}', 'ac000000-0000-0000-0000-000000000004');
SQL
plan=$(printf "%s\n" "select set_config('request.jwt.claims','{\"sub\":\"ac000000-0000-0000-0000-000000000001\",\"aal\":\"aal2\"}',false);
  select public.pay_finance_voucher('cc910000-0000-0000-0000-000000000001');" | psql_c | tail -n 1)
race "سندا صرف يتنافسان على الرصيد نفسه" ac000000-0000-0000-0000-000000000001 \
  "select public.pay_finance_voucher(case when auth.uid() = 'ac000000-0000-0000-0000-000000000001'
    then 'cc910000-0000-0000-0000-000000000001'::uuid else 'cc910000-0000-0000-0000-000000000002'::uuid end,
    '$plan'::jsonb,array['cash']) ->> 'status';" \
  "insufficient_balance" \
  "select remaining from public.finance_receipts where center_id = 'cc000000-0000-0000-0000-00000000000a';" "20.00" \
  ac000000-0000-0000-0000-000000000004

# Two session operators try to initialize the same already-booked center cashbox.
psql_c <<'SQL'
insert into public.centers (id,name,code,country_code,currency,timezone) values
  ('cc000000-0000-0000-0000-00000000000b','مركز الأرصدة الافتتاحية','CONCB','EG','EGP','UTC');
insert into public.accounts(id,code,name,type,subtype,currency,center_id) values
  ('cc920000-0000-0000-0000-000000000001','CONC-BOX','صندوق الأرصدة الافتتاحية','asset','treasury','EGP','cc000000-0000-0000-0000-00000000000b'),
  ('cc920000-0000-0000-0000-000000000002','CONC-EQUITY','رصيد سابق','equity','general','EGP',null);
select set_config('request.jwt.claims','{"sub":"ac000000-0000-0000-0000-000000000001","aal":"aal2","role":"authenticated"}',false);
select private.insert_journal_entry(current_date,'EGP','رصيد سابق لصندوق المركز',
  '[{"account_id":"cc920000-0000-0000-0000-000000000001","debit":100},{"account_id":"cc920000-0000-0000-0000-000000000002","credit":100}]',
  null,null,'manual',null);
SQL
race "جلستان تسجّلان الرصيد الافتتاحي لصندوق المركز" ac000000-0000-0000-0000-000000000001 \
  "select public.record_finance_opening('cc000000-0000-0000-0000-00000000000b'::uuid,
    'cc920000-0000-0000-0000-000000000001','EGP',70,current_date,'existing','محضر رصيد الصندوق',gen_random_uuid());" \
  "finance_opening_duplicate" \
  "select sum(remaining) from public.finance_receipts where account_id = 'cc920000-0000-0000-0000-000000000001';" "70.00" \
  ac000000-0000-0000-0000-000000000004

# Retrying a reversal concurrently must return the same correction.
race "عكس سند الصرف نفسه من جلستين" ac000000-0000-0000-0000-000000000001 \
  "select public.reverse_finance_voucher('cc910000-0000-0000-0000-000000000001',1,'تصحيح سند التزامن')->>'reason';" \
  "^تصحيح سند التزامن$" \
  "select count(*) || ':' || (select remaining from public.finance_receipts where center_id = 'cc000000-0000-0000-0000-00000000000a' and method='cash')
     from public.finance_voucher_reversals where voucher_id = 'cc910000-0000-0000-0000-000000000001';" "1:100.00"

# Vouchers from different centers share the academy balance while their treasuries are paused.
psql_c <<'SQL'
select set_config('request.jwt.claims','{"sub":"ac000000-0000-0000-0000-000000000001","aal":"aal2","role":"authenticated"}',false);
select public.set_finance_center_disbursement('cc000000-0000-0000-0000-00000000000a',false);
select public.record_finance_receipt(p_center := null,p_operation := gen_random_uuid(),
  p_on := current_date,p_amount := 100,p_currency := 'GBP',p_method := 'cash');
insert into public.finance_vouchers (id,center_id,title,kind,status,amounts,created_by) values
  ('cc910000-0000-0000-0000-000000000003','cc000000-0000-0000-0000-00000000000a','صرف مركزي أ',
    'expense','approved','{"GBP":"80"}', 'ac000000-0000-0000-0000-000000000001'),
  ('cc910000-0000-0000-0000-000000000004','cc000000-0000-0000-0000-00000000000b','صرف مركزي ب',
    'expense','approved','{"GBP":"80"}', 'ac000000-0000-0000-0000-000000000004');
SQL
plan=$(printf "%s\n" "select set_config('request.jwt.claims','{\"sub\":\"ac000000-0000-0000-0000-000000000001\",\"aal\":\"aal2\"}',false);
  select public.pay_finance_voucher('cc910000-0000-0000-0000-000000000003');" | psql_c | tail -n 1)
race "سندا مركزين يتنافسان على رصيد الأكاديمية" ac000000-0000-0000-0000-000000000001 \
  "select public.pay_finance_voucher(case when auth.uid() = 'ac000000-0000-0000-0000-000000000001'
    then 'cc910000-0000-0000-0000-000000000003'::uuid else 'cc910000-0000-0000-0000-000000000004'::uuid end,
    '$plan'::jsonb,array['cash']) ->> 'status';" \
  "insufficient_balance" \
  "select remaining from public.finance_receipts where center_id is null and currency='GBP';" "20.00" \
  ac000000-0000-0000-0000-000000000004

# Academy openings have a null owner; concurrent attempts must still create a single lot.
psql_c <<'SQL'
insert into public.accounts(id,code,name,type,subtype,currency) values
  ('cc920000-0000-0000-0000-000000000003','CONC-ACADEMY-OPEN','صندوق افتتاح الأكاديمية','asset','treasury','EUR');
SQL
race "جلستان تسجّلان افتتاح صندوق الأكاديمية" ac000000-0000-0000-0000-000000000001 \
  "select public.record_finance_opening(null,'cc920000-0000-0000-0000-000000000003','EUR',70,current_date,
    'equity','محضر جرد الأكاديمية',gen_random_uuid());" \
  "finance_opening_duplicate" \
  "select count(*) || ':' || sum(remaining) from public.finance_receipts where account_id='cc920000-0000-0000-0000-000000000003';" "1:70.00" \
  ac000000-0000-0000-0000-000000000004

# Two transfers compete for the same academy source, even with different destination accounts.
psql_c <<'SQL'
insert into public.accounts(id,code,name,type,subtype,currency) values
  ('cc930000-0000-0000-0000-000000000001','CONC-SRC','مصدر تحويل التزامن','asset','treasury','USD'),
  ('cc930000-0000-0000-0000-000000000002','CONC-DEST-A','وجهة التزامن أ','asset','treasury','USD'),
  ('cc930000-0000-0000-0000-000000000003','CONC-DEST-B','وجهة التزامن ب','asset','treasury','USD');
select set_config('request.jwt.claims','{"sub":"ac000000-0000-0000-0000-000000000001","aal":"aal2","role":"authenticated"}',false);
select public.record_finance_opening(null,'cc930000-0000-0000-0000-000000000001','USD',100,current_date,
  'equity','رصيد صندوق التحويل',gen_random_uuid());
SQL
race "تحويلان يتنافسان على الرصيد المتاح في صندوق الأكاديمية" ac000000-0000-0000-0000-000000000001 \
  "select public.finance_academy_transfer('cc930000-0000-0000-0000-000000000001',
    case when auth.uid()='ac000000-0000-0000-0000-000000000001'
      then 'cc930000-0000-0000-0000-000000000002'::uuid else 'cc930000-0000-0000-0000-000000000003'::uuid end,
    current_date,80,'مرجع تحويل التزامن',gen_random_uuid(),80);" \
  "insufficient_balance" \
  "select remaining from public.finance_receipts where account_id='cc930000-0000-0000-0000-000000000001';" "20.00" \
  ac000000-0000-0000-0000-000000000004

# Repeating a transfer reversal concurrently returns the first financial correction.
transfer_id=$(psql_c -c "select id from public.finance_academy_transfers
  where source_account_id='cc930000-0000-0000-0000-000000000001' and destination_account_id='cc930000-0000-0000-0000-000000000002';")
race "عكس تحويل الخزينة نفسه من جلستين" ac000000-0000-0000-0000-000000000001 \
  "select public.reverse_finance_academy_transfer('$transfer_id','تصحيح التحويل المتزامن')->>'reason';" \
  "^تصحيح التحويل المتزامن$" \
  "select count(*) || ':' || (select remaining from public.finance_receipts where account_id='cc930000-0000-0000-0000-000000000001')
    from public.finance_academy_transfer_reversals where transfer_id='$transfer_id';" "1:100.00" \
  ac000000-0000-0000-0000-000000000004

# A receipt reversal may be retried by another authorized operator without a second withdrawal.
receipt_id=$(psql_c <<'SQL' | tail -n 1
select set_config('request.jwt.claims','{"sub":"ac000000-0000-0000-0000-000000000001","aal":"aal2","role":"authenticated"}',false);
select public.record_finance_receipt(p_center := null,p_operation := gen_random_uuid(),
  p_on := current_date,p_amount := 50,p_currency := 'USD',p_method := 'cash',
  p_account := 'cc930000-0000-0000-0000-000000000002')->>'id';
SQL
)
race "عكس إيراد الأكاديمية نفسه من جلستين" ac000000-0000-0000-0000-000000000001 \
  "select public.reverse_finance_academy_receipt('$receipt_id','تصحيح الإيراد المتزامن')->>'reason';" \
  "^تصحيح الإيراد المتزامن$" \
  "select count(*) || ':' || (select remaining from public.finance_receipts where id='$receipt_id')
    from public.finance_academy_receipt_reversals where receipt_id='$receipt_id';" "1:0.00" \
  ac000000-0000-0000-0000-000000000004

# Concurrent opening reversals keep a single correction and linked journal.
opening_id=$(psql_c <<'SQL' | tail -n 1
insert into public.accounts(id,code,name,type,subtype,currency) values
  ('cc940000-0000-0000-0000-000000000001','CONC-OPEN-REVERSE','صندوق افتتاح للعكس','asset','treasury','GBP');
select set_config('request.jwt.claims','{"sub":"ac000000-0000-0000-0000-000000000001","aal":"aal2","role":"authenticated"}',false);
select public.record_finance_opening(null,'cc940000-0000-0000-0000-000000000001','GBP',60,current_date,
  'equity','رصيد تجريبي للعكس',gen_random_uuid())->>'id';
SQL
)
race "عكس الرصيد الافتتاحي للأكاديمية من جلستين" ac000000-0000-0000-0000-000000000001 \
  "select public.reverse_finance_academy_opening('$opening_id','عكس افتتاح متزامن')->>'reason';" \
  "^عكس افتتاح متزامن$" \
  "select count(*) || ':' || (select remaining from public.finance_receipts where id='$opening_id')
    from public.finance_academy_receipt_reversals where receipt_id='$opening_id';" "1:0.00" \
  ac000000-0000-0000-0000-000000000004

exit $fail
