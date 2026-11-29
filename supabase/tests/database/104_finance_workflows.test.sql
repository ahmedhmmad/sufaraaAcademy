begin;
select no_plan();

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub',p,'aal','aal2','role','authenticated')::text,true)
$$;
create function pg_temp.err(p_statement text) returns text language plpgsql as $$
declare v_detail text;
begin
  execute p_statement;
  return 'no_error';
exception when others then
  get stacked diagnostics v_detail = pg_exception_detail;
  return sqlerrm || coalesce('|' || (case when v_detail like '{%' then v_detail::jsonb ->> 'reason' end), '');
end
$$;

insert into public.centers (id,name,code,country_code,currency,timezone) values
  ('c0000000-0000-0000-0000-00000000000a','مركز المالية','CA','EG','EGP','Africa/Cairo'),
  ('c0000000-0000-0000-0000-00000000000b','مركز آخر','CB','EG','EGP','Africa/Cairo');
-- Exercise local funding after center disbursements have been enabled.
update public.centers set finance_disbursement_enabled=true where code in ('CA','CB');

insert into public.profiles (id,full_name,username,account_kind) values
  ('a0000000-0000-0000-0000-000000000001','مدير المالية','finance.admin','staff'),
  ('a0000000-0000-0000-0000-000000000002','مشرف المركز','finance.center','staff'),
  ('a0000000-0000-0000-0000-000000000003','المعلم الشهري','finance.teacher','staff'),
  ('a0000000-0000-0000-0000-000000000004','المشرف العام','finance.supervisor','staff'),
  ('a0000000-0000-0000-0000-000000000005','معلم ربع سنوي','finance.quarter','staff'),
  ('a0000000-0000-0000-0000-000000000006','منفذ الشراء','finance.buyer','staff');
insert into public.user_global_roles (user_id,role) values
  ('a0000000-0000-0000-0000-000000000001','admin'),
  ('a0000000-0000-0000-0000-000000000004','general_supervisor'),
  ('a0000000-0000-0000-0000-000000000006','secretary');
insert into public.center_memberships (user_id,center_id,role) values
  ('a0000000-0000-0000-0000-000000000002','c0000000-0000-0000-0000-00000000000a','center_supervisor'),
  ('a0000000-0000-0000-0000-000000000003','c0000000-0000-0000-0000-00000000000a','teacher'),
  ('a0000000-0000-0000-0000-000000000005','c0000000-0000-0000-0000-00000000000a','teacher');
insert into public.circles (id,center_id,name,type) values
  ('d0000000-0000-0000-0000-000000000001','c0000000-0000-0000-0000-00000000000a','حلقة اختبار','hifz');
insert into public.circle_teachers (circle_id,user_id,kind,valid_from) values
  ('d0000000-0000-0000-0000-000000000001','a0000000-0000-0000-0000-000000000003','main','2025-01-01');
insert into public.teacher_attendance (user_id,center_id,work_date,status,source,correction_reason) values
  ('a0000000-0000-0000-0000-000000000003','c0000000-0000-0000-0000-00000000000a','2025-04-03','present','self',null),
  ('a0000000-0000-0000-0000-000000000003','c0000000-0000-0000-0000-00000000000a','2025-04-04','absent','correction','تسجيل الغياب الفعلي');
insert into public.pay_lines (id,center_id,user_id,payee_name,section,amount,currency,frequency,every_months,start_month) values
  ('b0000000-0000-0000-0000-000000000001','c0000000-0000-0000-0000-00000000000a','a0000000-0000-0000-0000-000000000003','المعلم الشهري','hifz',100,'EGP','monthly',null,'2025-01-01'),
  ('b0000000-0000-0000-0000-000000000002','c0000000-0000-0000-0000-00000000000a','a0000000-0000-0000-0000-000000000005','معلم ربع سنوي','course',50,'USD','every_n',3,'2025-01-01');
insert into public.finance_fx_quotes (id,rate_date,rates,observations) values
  ('e0000000-0000-0000-0000-000000000001','2025-01-29','{"USD":1,"ILS":"5.12","EGP":"51.2","GBP":0.8,"EUR":0.9}','[]'),
  ('e0000000-0000-0000-0000-000000000002','2025-01-30','{"USD":1,"ILS":2,"EGP":100,"GBP":0.8,"EUR":0.9}','[]');

create temp table results (key text primary key,value jsonb);
grant all on results to authenticated, service_role;
create function pg_temp.f(p_key text) returns jsonb language sql as $$ select value from results where key = p_key $$;
create function pg_temp.id(p_key text) returns uuid language sql as $$ select (pg_temp.f(p_key) ->> 'id')::uuid $$;
create function pg_temp.receive(suffix text, p_amount numeric, p_currency text, p_on date default '2025-01-29',
  p_quote uuid default 'e0000000-0000-0000-0000-000000000001') returns jsonb language sql as $$
  select public.record_finance_receipt(p_center := ('c0000000-0000-0000-0000-00000000000' || suffix)::uuid,
    p_operation := gen_random_uuid(),p_on := p_on,p_amount := p_amount,p_currency := p_currency,p_method := 'cash',p_quote := p_quote)
$$;

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
insert into results values ('egp',pg_temp.receive('a',1000,'EGP')), ('ils',pg_temp.receive('a',500,'ILS')),
  ('usd',pg_temp.receive('a',10,'USD'));
select is(pg_temp.err($$ select pg_temp.receive('a',10,'USD','2025-01-30') $$),
  'validation_failed|finance_rate_date','a quote for another date is rejected');
insert into results values ('expense',public.save_finance_expense('c0000000-0000-0000-0000-00000000000a',
  'مصروف قبول',2000,'EGP',gen_random_uuid()));
select is(public.decide_finance_expense(pg_temp.id('expense'),true)->>'status','approved','ordinary expense is approved');
insert into results values ('plan',public.pay_finance_voucher(pg_temp.id('expense')));
select is(array(select x ->> 'currency' from jsonb_array_elements(pg_temp.f('plan')->'rows') x),
  array['EGP','USD','ILS'],'same currency first, then cross-currency lots by equivalent balance');
select is((pg_temp.f('plan') #>> '{rows,1,covered}')::numeric,512::numeric,'10 USD covers 512 EGP at the receipt rate');
select is((pg_temp.f('plan') #>> '{rows,2,covered}')::numeric,488::numeric,'remaining 488 is covered in ILS');
select is((pg_temp.f('plan') #>> '{rows,2,amount}')::numeric,48.8::numeric,'ILS source debit is exact');
select is(public.pay_finance_voucher(pg_temp.id('expense'),pg_temp.f('plan'),array['cash'])->>'status','paid','voucher and deductions commit together');
select is(public.pay_finance_voucher(pg_temp.id('expense'),pg_temp.f('plan'),array['cash'])->>'status','paid','repeat payment returns the original result');
reset role;
select is((select remaining from public.finance_receipts where id = pg_temp.id('ils')),451.20::numeric,'retry does not spend any additional ILS');
set local role service_role;
insert into results values ('expense-file',public.finance_voucher_store_file(pg_temp.id('expense'),
  'a0000000-0000-0000-0000-000000000001','aal2','88888888-8888-8888-8888-888888888888.pdf',
  'إيصال صرف.pdf','application/pdf',123));
reset role;
set local role authenticated;
select is(public.finance_voucher_file(pg_temp.id('expense-file'))->>'name','إيصال صرف.pdf',
  'finance reader can open the expense document');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select ok(public.finance_voucher_file(pg_temp.id('expense-file')) is null,'a teacher cannot open an expense document');
reset role;

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
insert into results values ('b-ils',pg_temp.receive('b',2,'ILS')),('b-usd-old',pg_temp.receive('b',10,'USD')),
  ('b-usd-new',pg_temp.receive('b',10,'USD','2025-01-30','e0000000-0000-0000-0000-000000000002'));
insert into results values ('expense2',public.save_finance_expense('c0000000-0000-0000-0000-00000000000b',
  'مصروف بأسعار متعددة',600.01,'EGP',gen_random_uuid()));
select public.decide_finance_expense(pg_temp.id('expense2'),true);
insert into results values ('plan2',public.pay_finance_voucher(pg_temp.id('expense2')));
select is(array(select x ->> 'currency' from jsonb_array_elements(pg_temp.f('plan2')->'rows') x),array['ILS','USD','USD'],
  'lower available ILS equivalent reverses the currency priority');
select is((pg_temp.f('plan2') #>> '{rows,1,rate}')::numeric,51.2::numeric,'old USD receipt retains its historic rate');
select is((pg_temp.f('plan2') #>> '{rows,2,rate}')::numeric,100::numeric,'new USD receipt uses its own rate');
select is((pg_temp.f('plan2') #>> '{rows,2,amount}')::numeric,0.69::numeric,'last native amount rounds up to a source cent');
select is((pg_temp.f('plan2') #>> '{rows,2,rounding}')::numeric,0.99::numeric,'rounding difference is disclosed');
insert into results values ('huge',public.save_finance_expense('c0000000-0000-0000-0000-00000000000b',
  'مصروف برصيد ناقص',9000,'EGP',gen_random_uuid()));
select public.decide_finance_expense(pg_temp.id('huge'),true);
select is(public.pay_finance_voucher(pg_temp.id('huge'))->>'sufficient','false','insufficient totals are detected before execution');
select is(pg_temp.err($$ select public.pay_finance_voucher(pg_temp.id('huge'),public.pay_finance_voucher(pg_temp.id('huge')),array['cash']) $$),
  'invalid_state|insufficient_balance','an insufficient voucher cannot deduct any lot');
reset role;
select is((select remaining from public.finance_receipts where id = pg_temp.id('b-ils')),2.00::numeric,'failed payment preserves its source');
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
insert into results values ('unpriced',pg_temp.receive('b',1,'GBP','2025-01-31',null));
select ok(pg_temp.f('unpriced')->>'rates' is null,'historic receipt remains completable when rates are unavailable');
select is(public.record_finance_receipt(p_center := 'c0000000-0000-0000-0000-00000000000b',
  p_id := pg_temp.id('unpriced'),p_rates := '{"USD":1,"EGP":51,"EUR":1,"GBP":0.8,"ILS":4}',
  p_source := 'كشف المصرف',p_reason := 'توقف المصدر في اليوم المحدد')->>'rate_source',
  'كشف المصرف','authorized manual completion records the supplied source');
reset role;
select is((select rate_by from public.finance_receipts where id = pg_temp.id('unpriced')),
  'a0000000-0000-0000-0000-000000000001'::uuid,'manual completion records the actor');

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
insert into results values ('request',public.create_request(
  p_center := 'c0000000-0000-0000-0000-00000000000a',p_title := 'شراء مصاحف',
  p_items := '[{"name":"مصحف","quantity":2,"unit_price":50}]',p_currency := 'EGP'));
select is(pg_temp.f('request')->>'status','in_review','purchase uses the existing request workflow');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select public.decide_request(pg_temp.id('request'),'approved');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is(public.decide_request(pg_temp.id('request'),'approved')->>'status','approved','request is fully approved before spending');
select is(pg_temp.err($$ select public.mark_request_fulfilled(pg_temp.id('request')) $$),
  'invalid_state|finance_invoice_required','purchase cannot finish before an invoice');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000006');
set local role authenticated;
select is(public.start_request_execution(pg_temp.id('request'))->>'status','in_execution','buyer starts purchase execution');
select ok(not public.finance_invoice_allowed(pg_temp.id('request')),'buyer cannot upload before disbursement');
reset role;
insert into results select 'purchase',to_jsonb(v) from public.finance_vouchers v where v.request_id = pg_temp.id('request');
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is(public.pay_finance_voucher(pg_temp.id('purchase'),public.pay_finance_voucher(pg_temp.id('purchase')),
  array['cash'])->>'status','awaiting_invoice','purchase is paid and waits for the invoice');
select ok(not public.finance_invoice_allowed(pg_temp.id('request')),'the payer is not the designated buyer');
select ok(not has_function_privilege('authenticated','public.store_finance_invoice(uuid,uuid,text,text,text,int,text)','EXECUTE'),
  'a browser cannot fabricate the invoice storage reference');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000006');
set local role authenticated;
select ok(public.finance_invoice_allowed(pg_temp.id('request')),'designated buyer can attach the invoice');
reset role;
set local role service_role;
select is(public.store_finance_invoice(pg_temp.id('request'),'a0000000-0000-0000-0000-000000000006','aal2',
  '33333333-3333-3333-3333-333333333333.pdf','فاتورة.pdf',123,'application/pdf')->>'file_name',
  'فاتورة.pdf','trusted upload links the original invoice');
reset role;
select is((select status from public.requests where id = pg_temp.id('request')),'done','invoice completes the request');
select is((select status from public.finance_vouchers where id = pg_temp.id('purchase')),'paid','invoice finalizes the voucher');
select is((select remaining from public.finance_receipts where id = pg_temp.id('ils')),441.2::numeric,'invoice does not debit the lot again');

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
insert into results values ('book',public.finance_payroll_action('c0000000-0000-0000-0000-00000000000a','2025-04-01','prepare'));
select is(jsonb_array_length(pg_temp.f('book')->'rows'),2,'monthly and quarterly staff appear on the center sheet');
update results set value = public.finance_payroll_action('c0000000-0000-0000-0000-00000000000a','2025-04-01','save',1,
  '{"b0000000-0000-0000-0000-000000000001":{"base":"120","bonus":"15","deduction":"5",
    "circle_id":"d0000000-0000-0000-0000-000000000001"}}') where key = 'book';
select is((select x ->> 'net' from jsonb_array_elements(pg_temp.f('book')->'rows') x where x ->> 'currency' = 'EGP'),
  '130','staff net reflects period-specific adjustments');
select is((select x ->> 'absent' from jsonb_array_elements(pg_temp.f('book')->'rows') x where x ->> 'currency' = 'EGP'),
  '1','attendance evidence is included without an automatic deduction');
select is((select x ->> 'from' from jsonb_array_elements(pg_temp.f('book')->'rows') x where x ->> 'currency' = 'USD'),
  '2025-02-01','quarterly accrual spans three months');
select is(public.finance_payroll_action('c0000000-0000-0000-0000-00000000000a','2025-04-01','submit',2)->>'status','submitted','draft is submitted');
select is(pg_temp.err($$ select public.finance_payroll_action('c0000000-0000-0000-0000-00000000000a','2025-04-01','approve',3) $$),
  'forbidden','generic finance administrator cannot approve in place of the general supervisor');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
set local role authenticated;
update results set value = public.finance_payroll_action('c0000000-0000-0000-0000-00000000000a','2025-04-01','approve',3) where key = 'book';
select is(pg_temp.f('book')->>'status','approved','general supervisor approves the snapshot');
insert into results values ('document', public.finance_payroll_document(pg_temp.id('book')));
select is((pg_temp.f('document') #>> '{totals,EGP}')::numeric,130::numeric,'attached payroll book preserves the EGP total');
select is((pg_temp.f('document') #>> '{totals,USD}')::numeric,50::numeric,'attached payroll book preserves the USD total');
reset role;
select is((select count(*)::int from public.finance_vouchers where kind = 'payroll'),1,'one payroll voucher for all currencies');
select is((select status from public.finance_vouchers where kind = 'payroll'),'approved','payroll voucher is ready for actual payment');

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
select is(jsonb_array_length(public.finance_my_payslips()),1,'employee sees their approved statement in their own list');
select is(jsonb_array_length(public.finance_payroll_document(pg_temp.id('book'),'b0000000-0000-0000-0000-000000000001')->'rows'),
  1,'individual statement contains only the employee rows');
select ok(public.finance_payroll_document(pg_temp.id('book'),'b0000000-0000-0000-0000-000000000002') is null,
  'employee cannot open a colleague’s statement');
select ok(public.finance_payroll_document(pg_temp.id('book')) is null,'employee cannot open the collective book');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
insert into results values ('next-book',public.finance_payroll_action('c0000000-0000-0000-0000-00000000000a','2025-05-01','prepare'));
select is((select x ->> 'base' from jsonb_array_elements(pg_temp.f('next-book')->'rows') x where x ->> 'currency' = 'EGP')::numeric,
  120::numeric,'next month inherits the last base configuration');
select is((select x ->> 'bonus' from jsonb_array_elements(pg_temp.f('next-book')->'rows') x where x ->> 'currency' = 'EGP'),
  '0','one-time bonus is reset next month');
select is((select x ->> 'due' from jsonb_array_elements(pg_temp.f('next-book')->'rows') x where x ->> 'currency' = 'USD'),
  'false','quarterly amount is not due the following month');
select public.finance_payroll_action('c0000000-0000-0000-0000-00000000000a','2025-05-01','save',1,
  '{"b0000000-0000-0000-0000-000000000001":{"base":"150"}}');
select is((public.finance_payroll_document(pg_temp.id('book')) #>> '{totals,EGP}')::numeric,130::numeric,
  'editing the next month does not change the approved book');
insert into results values ('payroll-plan',public.pay_finance_voucher((pg_temp.f('book')->>'voucher_id')::uuid));
select is(public.pay_finance_voucher((pg_temp.f('book')->>'voucher_id')::uuid,pg_temp.f('payroll-plan'),array['bank'])->>'status',
  'paid','single payroll voucher pays all currency targets and updates status');
reset role;
set constraints all immediate;
select * from finish();
rollback;
