begin;
select no_plan();

create temp table results(key text primary key,value jsonb);
grant all on results to authenticated;
create function pg_temp.f(p_key text) returns jsonb language sql as $$ select value from results where key=p_key $$;
create function pg_temp.id(p_key text) returns uuid language sql as $$ select (pg_temp.f(p_key)->>'id')::uuid $$;
create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims',jsonb_build_object('sub',p,'aal','aal2','role','authenticated')::text,true)
$$;
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
declare v_detail text;
begin
  execute p_sql;
  return 'no_error';
exception when others then
  get stacked diagnostics v_detail=pg_exception_detail;
  return sqlerrm || coalesce('|' || (case when v_detail like '{%' then v_detail::jsonb->>'reason' end),'');
end
$$;
create function pg_temp.opening(p_box uuid,p_currency text,p_amount numeric,p_mode text,
  p_operation uuid default gen_random_uuid(),p_center uuid default null) returns jsonb language sql as $$
  select public.record_finance_opening(p_center,p_box,p_currency,p_amount,'2025-05-01',p_mode,
    'كشف الجرد 110',p_operation)
$$;

insert into public.centers(id,name,code,country_code,currency,timezone) values
  ('ca000000-0000-0000-0000-000000000001','مركز الجرد','OAC','EG','EGP','UTC');
insert into public.profiles(id,full_name,username,account_kind) values
  ('aa000000-0000-0000-0000-000000000001','محاسب الأكاديمية','academy.opening.admin','staff'),
  ('aa000000-0000-0000-0000-000000000002','محاسب مركز','academy.opening.center','staff');
insert into public.user_global_roles(user_id,role) values ('aa000000-0000-0000-0000-000000000001','admin');
insert into public.user_permission_grants(user_id,permission,center_id,granted_by,reason) values
  ('aa000000-0000-0000-0000-000000000002','finance.post_entry','ca000000-0000-0000-0000-000000000001',
    'aa000000-0000-0000-0000-000000000001','Treasury test');
insert into public.accounts(id,code,name,type,subtype,currency,center_id) values
  ('da000000-0000-0000-0000-000000000001','AOP-EGP','بنك الأكاديمية','asset','bank','EGP',null),
  ('da000000-0000-0000-0000-000000000002','AOP-USD','صندوق الأكاديمية','asset','treasury','USD',null),
  ('da000000-0000-0000-0000-000000000003','AOP-USD-2','صندوق الأكاديمية الثاني','asset','treasury','USD',null),
  ('da000000-0000-0000-0000-000000000004','COP-EGP','صندوق المركز','asset','treasury','EGP','ca000000-0000-0000-0000-000000000001'),
  ('da000000-0000-0000-0000-000000000005','AOP-EQUITY','رصيد سابق','equity','general','EGP',null);
insert into public.finance_fx_quotes(id,rate_date,rates,observations) values
  ('ea000000-0000-0000-0000-000000000001','2025-05-01','{"USD":1,"ILS":3,"EGP":50,"GBP":0.8,"EUR":0.9}','[]'),
  ('ea000000-0000-0000-0000-000000000002','2025-05-02','{"USD":1,"ILS":3,"EGP":51,"GBP":0.8,"EUR":0.9}','[]');

select pg_temp.login('aa000000-0000-0000-0000-000000000001');
select private.insert_journal_entry('2025-05-01','EGP','رصيد البنك المثبت سابقًا',
  '[{"account_id":"da000000-0000-0000-0000-000000000001","debit":200},{"account_id":"da000000-0000-0000-0000-000000000005","credit":200}]',
  null,null,'manual',null);
select private.insert_journal_entry('2025-05-02','EGP','دفعة لاحقة',
  '[{"account_id":"da000000-0000-0000-0000-000000000001","debit":50},{"account_id":"da000000-0000-0000-0000-000000000005","credit":50}]',
  null,null,'manual',null);
-- Keep a historical center reservation on that same bank account out of available academy funds.
insert into public.finance_receipts(operation,center_id,received_on,amount,remaining,currency,method,account_id,entered_by)
values (gen_random_uuid(),'ca000000-0000-0000-0000-000000000001','2025-05-01',50,50,'EGP','cash',
  'da000000-0000-0000-0000-000000000001','aa000000-0000-0000-0000-000000000001');

set local role authenticated;
select is(pg_temp.err($$ select pg_temp.opening('da000000-0000-0000-0000-000000000001','EGP',200,'existing') $$),
  'invalid_state|finance_opening_unavailable','opening excludes later deposits and historic center reserves');
insert into results values
  ('existing',pg_temp.opening('da000000-0000-0000-0000-000000000001','EGP',150,'existing')),
  ('equity',pg_temp.opening('da000000-0000-0000-0000-000000000002','USD',10,'equity',
    'fa000000-0000-0000-0000-000000000001')),
  ('center',pg_temp.opening('da000000-0000-0000-0000-000000000004','EGP',1000,'equity',gen_random_uuid(),
    'ca000000-0000-0000-0000-000000000001'));
select is(pg_temp.f('existing')->>'entry_id',null,'existing academy balance needs no new journal entry');
select is((select (a->>'amount')::numeric from jsonb_array_elements(
    public.finance_workflows('academy-revenue')->'academy_cashboxes') a
    where a->>'id'='da000000-0000-0000-0000-000000000001'),200::numeric,
  'the displayed bank balance excludes the historic center reserve and does not double count the opening');
select is(pg_temp.f('equity')->>'center_id',null,'academy opening belongs to the academy scope');
select is(pg_temp.f('equity')->>'method','opening','academy opening is classified separately from income');
select is(pg_temp.f('equity')->>'opening_reference','كشف الجرد 110','the inventory reference is saved');
select is(pg_temp.opening('da000000-0000-0000-0000-000000000002','USD',10,'equity',
    'fa000000-0000-0000-0000-000000000001')->>'id',pg_temp.id('equity')::text,'a retry returns the same opening');
select is(pg_temp.err($$ select pg_temp.opening('da000000-0000-0000-0000-000000000002','USD',11,'equity',
    'fa000000-0000-0000-0000-000000000001') $$),'idempotency_key_reused','the retry key cannot change the amount');
select is(pg_temp.err($$ select pg_temp.opening('da000000-0000-0000-0000-000000000004','EGP',1000,'equity',
    'fa000000-0000-0000-0000-000000000001','ca000000-0000-0000-0000-000000000001') $$),
  'idempotency_key_reused','the retry key cannot switch owners');
select is(pg_temp.err($$ select pg_temp.opening('da000000-0000-0000-0000-000000000002','USD',10,'equity') $$),
  'duplicate|finance_opening_duplicate','one opening per academy cashbox');
select is(pg_temp.err($$ select pg_temp.opening('da000000-0000-0000-0000-000000000004','EGP',1,'equity') $$),
  'validation_failed|finance_opening_account','academy opening cannot use a center cashbox');
select is(pg_temp.err($$ select pg_temp.opening('da000000-0000-0000-0000-000000000003','EGP',1,'equity') $$),
  'validation_failed|finance_opening_account','opening currency must match the cashbox');
select ok(public.create_finance_cashbox(null,'EUR') is not null,'an authorized accountant can prepare a missing academy cashbox');

insert into results values ('voucher',public.save_finance_expense('ca000000-0000-0000-0000-000000000001',
  'مصروف من الأرصدة الافتتاحية',300,'EGP',gen_random_uuid())),
  ('native',public.save_finance_expense(null,'مصروف بعملة الدفعة',1,'USD',gen_random_uuid()));
select public.decide_finance_expense(pg_temp.id('voucher'),true);
select public.decide_finance_expense(pg_temp.id('native'),true);
select is(public.pay_finance_voucher(pg_temp.id('native'))->>'sufficient','true','pending quote allows spending in the lot currency');
select is(public.pay_finance_voucher(pg_temp.id('voucher'))->>'sufficient','false',
  'pending quote prohibits conversion and paused center cash is unavailable');
select is(pg_temp.err($$ select public.record_finance_receipt(p_center:=null,p_id:=pg_temp.id('equity'),
  p_quote:='ea000000-0000-0000-0000-000000000002') $$),'validation_failed|finance_rate_date',
  'the dated quote must match the opening date');
select is(public.record_finance_receipt(p_center:=null,p_id:=pg_temp.id('equity'),
  p_quote:='ea000000-0000-0000-0000-000000000001') #>> '{rates,EGP}','50','the academy opening quote can be fixed later');
insert into results values ('other',pg_temp.opening('da000000-0000-0000-0000-000000000003','USD',2,'equity'));
select is(pg_temp.f('other')->>'method','opening','a separate cashbox can have its own opening in the same currency');
insert into results values ('plan',public.pay_finance_voucher(pg_temp.id('voucher')));
select is(pg_temp.f('plan')->>'funding_scope','academy','center voucher draws centrally while local spending is paused');
select is(array(select x->>'receipt_id' from jsonb_array_elements(pg_temp.f('plan')->'rows') x),
  array[pg_temp.id('existing')::text,pg_temp.id('equity')::text],'the central plan uses the two academy openings');
select is((pg_temp.f('plan') #>> '{rows,1,amount}')::numeric,3::numeric,'the calculation uses the opening date exchange rate');
select is(public.pay_finance_voucher(pg_temp.id('voucher'),pg_temp.f('plan'),array['cash'])->>'status','paid',
  'central payment commits from the openings');
reset role;

select is((select l.credit from public.journal_lines l join public.accounts a on a.id=l.account_id
  where l.entry_id=(pg_temp.f('equity')->>'entry_id')::uuid and a.code='3000-USD'),10::numeric,
  'the unbooked opening credits equity');
select is((select count(*)::int from public.journal_lines l join public.accounts a on a.id=l.account_id
  join public.journal_entries e on e.id=l.entry_id where e.source_type='finance_opening' and a.type='income'),0,
  'opening balances create no income posting');
select is((select count(*)::int from public.finance_receipts where center_id is null and method <> 'opening'
  and entered_by='aa000000-0000-0000-0000-000000000001'),
  0,'no academy receipt was created as new revenue');
select is((select remaining from public.finance_receipts where id=pg_temp.id('center')),1000::numeric,'paused center opening is untouched');
select is((select remaining from public.finance_receipts where id=pg_temp.id('equity')),7::numeric,'converted amount debits the selected USD box');
set local role authenticated;
select is(public.reverse_finance_voucher(pg_temp.id('voucher'),1,'تصحيح المصروف المركزي')->>'paid_from_academy','true',
  'central reversal identifies academy as the original source');
reset role;
select is((select remaining from public.finance_receipts where id=pg_temp.id('equity')),10::numeric,'USD returns to the opening lot');
select is((select remaining from public.finance_receipts where id=pg_temp.id('existing')),150::numeric,'EGP returns to its original opening lot');

select pg_temp.login('aa000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.err($$ select pg_temp.opening('da000000-0000-0000-0000-000000000003','USD',1,'equity') $$),'forbidden',
  'a scoped center cashier cannot record academy openings');
select is(pg_temp.err($$ select public.create_finance_cashbox(null,'GBP') $$),'forbidden',
  'a scoped center cashier cannot prepare an academy treasury');
reset role;
select * from finish();
rollback;
