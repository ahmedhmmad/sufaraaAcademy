-- إصلاح عيوب المالية القائمة (spec/63 §3، قرار المالك 2026-11-23: «أصلح الأخطاء فقط ولا تبنِ شيئاً جديداً»).
-- لا شاشة ولا صلاحية ولا مسار جديد. ما ينتظر قرار المالك لم يُمسّ: فصل المهام (ع-08، ع-10، ع-19، ع-20)، وإعادة فتح الشهر (ع-12)،
-- ووصول مشرف المركز (ع-17)، وموافقة القيد اليدوي (الجزء الثاني من ع-02).

-- ---------------------------------------------------------------- تاريخ اليوم بتوقيت مركز الحساب (ع-25)
-- الخزينة المركزية بلا مركز: توقيت أول مركز نشط بعملتها، وإلا UTC
create function private.finance_today(p_account uuid) returns date
language sql stable security definer set search_path = ''
as $$
  select coalesce((select private.center_today(coalesce(a.center_id,
            (select c.id from public.centers c where c.currency = a.currency and c.active order by c.code limit 1)))
     from public.accounts a where a.id = p_account), current_date)
$$;
revoke all on function private.finance_today(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------- دقة المبالغ عند الإدخال لا عند الصرف (ع-14)
-- not valid: لا يُرفض ما سُجّل سابقاً، ويُفحص كل جديد أو معدَّل
alter table public.expenses add constraint expenses_amount_precision
  check (amount = round(amount, private.currency_decimals(currency))) not valid;
alter table public.student_rewards add constraint student_rewards_amount_precision
  check (amount = round(amount, private.currency_decimals(currency))) not valid;
alter table public.employee_advances add constraint employee_advances_amount_precision
  check (amount = round(amount, private.currency_decimals(currency))) not valid;
alter table public.donations add constraint donations_amount_precision
  check (amount = round(amount, private.currency_decimals(currency))
     and estimated_value = round(estimated_value, private.currency_decimals(currency))) not valid;
alter table public.pay_lines add constraint pay_lines_amount_precision
  check (amount = round(amount, private.currency_decimals(currency))
     and usd_amount = round(usd_amount, private.currency_decimals('USD'))
     and local_amount = round(local_amount, private.currency_decimals(coalesce(local_currency, currency)))) not valid;
alter table public.employee_compensation add constraint employee_compensation_amount_precision
  check (base = round(base, private.currency_decimals(currency)) and allowances = round(allowances, private.currency_decimals(currency))) not valid;

-- ---------------------------------------------------------------- السلفة الملغاة (ع-03)
alter table public.employee_advances drop constraint employee_advances_status_check;
alter table public.employee_advances add constraint employee_advances_status_check check (status in ('active', 'settled', 'cancelled'));

-- ما خُصم من كل سلفة في كل كشف، ليُعاد بدقة إن أُلغي قيد الكشف (ع-04)
create table public.payroll_advance_settlements (
  id uuid primary key default gen_random_uuid(),
  run_id uuid not null references public.payroll_runs (id),
  advance_id uuid not null references public.employee_advances (id),
  amount numeric(15, 3) not null check (amount > 0),
  created_at timestamptz not null default now(),
  reversed_at timestamptz
);
create index payroll_advance_settlements_run_idx on public.payroll_advance_settlements (run_id);
create trigger trg_audit after insert or update or delete on public.payroll_advance_settlements for each row execute function private.audit_row();
alter table public.payroll_advance_settlements enable row level security;
alter table public.payroll_advance_settlements force row level security;
revoke all on public.payroll_advance_settlements from anon, authenticated;

-- ---------------------------------------------------------------- التبرع لا يتكرر بإعادة الإرسال (ع-11)
alter table public.donations add column client_op_id uuid;
create unique index donations_op on public.donations (recorded_by, client_op_id) where client_op_id is not null;

-- ---------------------------------------------------------------- القيود في سجل العمليات، ولا مسح جماعي (ع-15)
create trigger trg_audit after insert on public.journal_entries for each row execute function private.audit_row();
create trigger trg_audit after insert on public.journal_lines for each row execute function private.audit_row();

create function private.journal_no_truncate() returns trigger
language plpgsql set search_path = ''
as $$
begin
  perform private.raise_error('invalid_state', jsonb_build_object('reason', 'journal_immutable'));
  return null;
end
$$;
revoke all on function private.journal_no_truncate() from public, anon, authenticated;
create trigger trg_journal_no_truncate before truncate on public.journal_entries for each statement execute function private.journal_no_truncate();
create trigger trg_journal_no_truncate before truncate on public.journal_lines for each statement execute function private.journal_no_truncate();

-- ---------------------------------------------------------------- نواة القيد
-- ع-18: فحص التوازن يعود مؤجَّلاً بعد كل قيد، فيمكن أكثر من قيد في المعاملة الواحدة.
-- ع-02 (جزء BR-8.4): لا تنزل خزينة أو حساب بنكي يُصرف منه تحت الصفر؛ والحساب يُقفل أثناء القيد.
create or replace function private.insert_journal_entry(p_date date, p_currency text, p_description text, p_lines jsonb, p_op uuid, p_reverses uuid, p_source_type text, p_source_id uuid)
returns public.journal_entries
language plpgsql security definer set search_path = ''
as $$
declare
  e public.journal_entries;
  it jsonb;
  v_dec int := private.currency_decimals(p_currency);
  v_d numeric;
  v_c numeric;
begin
  if p_date is null or p_lines is null or jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) < 2 or jsonb_array_length(p_lines) > 200 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('date', 'lines')));
  end if;
  if exists (select 1 from jsonb_array_elements(p_lines) x
               join public.accounts a on a.id = (x ->> 'account_id')::uuid
               join public.centers c on c.id = a.center_id
               join public.fiscal_periods f on f.country_code = c.country_code
              where f.status = 'closed' and f.year = extract(year from p_date) and f.month = extract(month from p_date)) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'period_closed'));
  end if;
  begin
    perform 1 from public.accounts a
     where a.subtype in ('treasury', 'bank')
       and a.id in (select (x ->> 'account_id')::uuid from jsonb_array_elements(p_lines) x)
     order by a.id for update;
    insert into public.journal_entries (entry_date, currency, description, posted_by, client_op_id, reverses_id, source_type, source_id)
    values (p_date, upper(p_currency), btrim(p_description), (select auth.uid()), p_op, p_reverses, p_source_type, p_source_id) returning * into e;
    for it in select * from jsonb_array_elements(p_lines) loop
      v_d := coalesce(nullif(it ->> 'debit', '')::numeric, 0);
      v_c := coalesce(nullif(it ->> 'credit', '')::numeric, 0);
      if round(v_d, v_dec) <> v_d or round(v_c, v_dec) <> v_c then
        perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('amount'), 'reason', 'amount_precision'));
      end if;
      if not exists (select 1 from public.accounts a where a.id = (it ->> 'account_id')::uuid and a.active) then
        perform private.raise_error('not_found');
      end if;
      insert into public.journal_lines (entry_id, account_id, debit, credit, memo)
      values (e.id, (it ->> 'account_id')::uuid, v_d, v_c, nullif(btrim(it ->> 'memo'), ''));
    end loop;
  exception when check_violation or invalid_text_representation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('description', 'currency', 'lines')));
  end;
  set constraints public.trg_journal_balanced immediate;
  set constraints public.trg_journal_balanced deferred;
  if exists (select 1 from public.accounts a
              where a.subtype in ('treasury', 'bank')
                and a.id in (select l.account_id from public.journal_lines l where l.entry_id = e.id and l.credit > 0)
                and (select coalesce(sum(l.debit - l.credit), 0) from public.journal_lines l where l.account_id = a.id) < 0) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'insufficient_balance'));
  end if;
  return e;
end
$$;

-- ---------------------------------------------------------------- إلغاء القيد يُرجع أصل العملية (ع-03، ع-04، ع-05)
create or replace function private.reverse_journal_entry(p_entry uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  o public.journal_entries;
  v_lines jsonb;
  v_any uuid;
  x public.expenses;
  w public.student_rewards;
  a public.employee_advances;
  r public.payroll_runs;
begin
  if not private.has_permission('finance.reverse', null) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'finance.reverse')); end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('reason'))); end if;
  select * into o from public.journal_entries where id = p_entry;
  if not found then perform private.raise_error('not_found'); end if;
  if o.reverses_id is not null or exists (select 1 from public.journal_entries j where j.reverses_id = o.id) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'entry_already_reversed'));
  end if;

  if o.source_type = 'expense' then
    -- المصروف يعود معتمداً بانتظار الصرف (EX-7.6)
    select * into x from public.expenses where id = o.source_id for update;
    if found and x.entry_id = o.id then update public.expenses set status = 'approved', entry_id = null where id = x.id; end if;
  elsif o.source_type = 'student_reward' then
    select * into w from public.student_rewards where id = o.source_id for update;
    if found and w.entry_id = o.id then update public.student_rewards set status = 'approved', entry_id = null where id = w.id; end if;
  elsif o.source_type = 'employee_advance' then
    -- السلفة تُلغى ما لم يُخصم منها شيء؛ وإلا يُلغى خصمها من الكشف أولاً
    select * into a from public.employee_advances where id = o.source_id for update;
    if found and a.entry_id = o.id then
      if a.remaining < a.amount then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'advance_partly_repaid')); end if;
      update public.employee_advances set status = 'cancelled' where id = a.id;
    end if;
  elsif o.source_type = 'payroll_run' then
    select * into r from public.payroll_runs where id = o.source_id for update;
    if found and r.payment_entry_id = o.id then
      -- إلغاء الصرف: الكشف يعود معتمداً بانتظار الصرف
      update public.payroll_runs set status = 'approved', payment_entry_id = null where id = r.id;
    elsif found and r.accrual_entry_id = o.id then
      -- إلغاء الاستحقاق: يُلغى الصرف أولاً، ثم تُعاد أقساط السلف ويعود الكشف مسودة
      if r.status = 'paid' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'payroll_paid_reverse_payment_first')); end if;
      update public.employee_advances v set remaining = v.remaining + s.amount, status = 'active'
        from (select advance_id, sum(amount) amount from public.payroll_advance_settlements
               where run_id = r.id and reversed_at is null group by advance_id) s
       where v.id = s.advance_id;
      update public.payroll_advance_settlements set reversed_at = now() where run_id = r.id and reversed_at is null;
      update public.payroll_runs set status = 'draft', approved_by = null, accrual_entry_id = null where id = r.id;
    end if;
  end if;

  select jsonb_agg(jsonb_build_object('account_id', l.account_id, 'debit', l.credit, 'credit', l.debit)), min(l.account_id::text)::uuid
    into v_lines, v_any from public.journal_lines l where l.entry_id = o.id;
  begin
    return to_jsonb(private.insert_journal_entry(private.finance_today(v_any), o.currency, 'عكس القيد ' || o.number || ': ' || btrim(p_reason), v_lines, null, o.id, 'reversal', o.id));
  exception when unique_violation then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'entry_already_reversed'));
  end;
end
$$;

-- ---------------------------------------------------------------- أقساط السلف في الكشف (ع-07، ع-13، ع-16)
-- القسط = المبلغ ÷ عدد الأقساط، والأخير يأخذ المتبقي كله (فلا يبقى كسر لشهر زائد).
-- يوزَّع على سطور الشخص في الكشف (السطر القديم أولاً ثم الأكبر) بقدر ما يتسع كل سطر.
-- p_grow: في المسودة يُحسب المستحق كاملاً؛ وعند الاعتماد لا يزيد عمّا في الكشف ولا عن المتبقي فعلاً من السلف.
create function private.payroll_fit_advances(p_run uuid, p_user uuid, p_grow boolean) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  r public.payroll_runs;
  v_dec int;
  v_due numeric;
  v_cur numeric;
  v_left numeric;
  v_take numeric;
  it record;
begin
  select * into r from public.payroll_runs where id = p_run;
  v_dec := private.currency_decimals(r.currency);
  select coalesce(sum(case when q.inst <= 0 or a.remaining - q.inst < q.inst / 2 then a.remaining else least(a.remaining, q.inst) end), 0) into v_due
    from public.employee_advances a cross join lateral (select round(a.amount / a.installments, v_dec) inst) q
   where a.user_id = p_user and a.status = 'active' and a.currency = r.currency;
  select coalesce(sum(advance_installment), 0) into v_cur from public.payroll_items where run_id = p_run and user_id = p_user;
  v_left := case when p_grow then v_due else least(v_cur, v_due) end;
  update public.payroll_items set advance_installment = 0 where run_id = p_run and user_id = p_user and advance_installment <> 0;
  for it in select id, base + allowances + bonuses - deductions cap from public.payroll_items
             where run_id = p_run and user_id = p_user order by (line_id is null) desc, base desc, id loop
    exit when v_left <= 0;
    v_take := least(v_left, greatest(it.cap, 0));
    if v_take > 0 then
      update public.payroll_items set advance_installment = v_take where id = it.id;
      v_left := v_left - v_take;
    end if;
  end loop;
end
$$;
revoke all on function private.payroll_fit_advances(uuid, uuid, boolean) from public, anon, authenticated;

-- ---------------------------------------------------------------- إعداد الكشف
-- ع-06: البند لا يدخل كشفاً ثانياً للشهر نفسه بأي عملة. ع-24: نموذج الراتب القديم لا يتكرر مع بنود الشخص بالعملة نفسها.
create or replace function private.prepare_payroll(p_year int, p_month int, p_currency text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare r public.payroll_runs; u uuid;
begin
  if not private.has_permission('payroll.prepare', null) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'payroll.prepare')); end if;
  begin
    insert into public.payroll_runs (year, month, currency, prepared_by) values (p_year, p_month, upper(p_currency), (select auth.uid())) returning * into r;
  exception when unique_violation then
    perform private.raise_error('duplicate', jsonb_build_object('reason', 'payroll_exists'));
  when check_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('period')));
  end;
  insert into public.payroll_items (run_id, user_id, base, allowances, advance_installment, payee_name)
  select r.id, c.user_id, c.base, c.allowances, 0, p.full_name
    from public.employee_compensation c join public.profiles p on p.id = c.user_id and p.active
   where c.currency = r.currency and c.base + c.allowances > 0
     and not exists (select 1 from public.pay_lines l where l.user_id = c.user_id and l.active and l.currency = r.currency);

  insert into public.payroll_items (run_id, user_id, line_id, center_id, payee_name, job, section, frequency, qty, rate, base, usd_amount)
  select r.id, l.user_id, l.id, l.center_id, l.payee_name, l.job, l.section, l.frequency,
         case when l.frequency = 'per_graduate' then 0 else 1 end, l.amount,
         case when l.frequency = 'per_graduate' then 0 else l.amount end, case when l.currency = 'USD' then null else l.usd_amount end
    from public.pay_lines l
   where l.active and l.currency = r.currency and private.pay_line_due(l.frequency, l.every_months, l.start_month, r.year, r.month)
     and private.pay_line_block(l.section, l.frequency, l.user_id, l.center_id, r.year, r.month) is null
     and not exists (select 1 from public.payroll_items o join public.payroll_runs x on x.id = o.run_id
                      where o.line_id = l.id and x.year = r.year and x.month = r.month and x.id <> r.id);

  for u in select distinct i.user_id from public.payroll_items i
            where i.run_id = r.id and i.user_id is not null
              and exists (select 1 from public.employee_advances a where a.user_id = i.user_id and a.status = 'active' and a.currency = r.currency) loop
    perform private.payroll_fit_advances(r.id, u, true);
  end loop;
  return to_jsonb(r);
end
$$;

create or replace function private.set_payroll_item(p_item uuid, p_bonuses numeric, p_deductions numeric) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare i public.payroll_items; v_dec int;
begin
  if not private.has_permission('payroll.prepare', null) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'payroll.prepare')); end if;
  select private.currency_decimals(r.currency) into v_dec
    from public.payroll_items x join public.payroll_runs r on r.id = x.run_id where x.id = p_item and r.status = 'draft';
  if not found then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'payroll_not_draft')); end if;
  if round(coalesce(p_bonuses, 0), v_dec) <> coalesce(p_bonuses, 0) or round(coalesce(p_deductions, 0), v_dec) <> coalesce(p_deductions, 0) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('amount'), 'reason', 'amount_precision'));
  end if;
  begin
    update public.payroll_items set bonuses = coalesce(p_bonuses, 0), deductions = coalesce(p_deductions, 0), advance_installment = 0
     where id = p_item returning * into i;
  exception when check_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('bonuses', 'deductions')));
  end;
  if i.user_id is not null then perform private.payroll_fit_advances(i.run_id, i.user_id, true); end if;
  select * into i from public.payroll_items where id = p_item;
  return to_jsonb(i);
end
$$;

create or replace function private.set_payroll_item_qty(p_item uuid, p_qty numeric) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare i public.payroll_items; v_dec int;
begin
  if not private.has_permission('payroll.prepare', null) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'payroll.prepare')); end if;
  select private.currency_decimals(r.currency) into v_dec
    from public.payroll_items x join public.payroll_runs r on r.id = x.run_id where x.id = p_item and r.status = 'draft' and x.line_id is not null;
  if not found then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'payroll_not_draft')); end if;
  begin
    update public.payroll_items set qty = p_qty, base = round(rate * p_qty, v_dec), advance_installment = 0
     where id = p_item returning * into i;
  exception when check_violation or not_null_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('qty')));
  end;
  if i.user_id is not null then perform private.payroll_fit_advances(i.run_id, i.user_id, true); end if;
  select * into i from public.payroll_items where id = p_item;
  return to_jsonb(i);
end
$$;

-- ---------------------------------------------------------------- اعتماد الكشف
-- ع-01: تاريخ قيد الاستحقاق date (كان timestamp فيفشل كل اعتماد). ع-06: لا يُعتمد بند اعتُمد في كشف آخر للشهر نفسه.
-- ع-07: القسط لا يتجاوز المتبقي فعلاً من السلفة عند الاعتماد، وما خُصم يُسجَّل لكل سلفة.
-- SoD-3 كما هو دون تغيير (ينتظر قرار المالك ق-1).
create or replace function private.approve_payroll(p_run uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  r public.payroll_runs;
  v_gross numeric; v_net numeric; v_adv numeric;
  v_exp uuid; v_pay uuid; v_advacc uuid;
  v_lines jsonb;
  e public.journal_entries;
  u uuid;
  i record; a record;
  v_left numeric; v_take numeric;
begin
  if not private.has_permission('payroll.approve', null) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'payroll.approve')); end if;
  select * into r from public.payroll_runs where id = p_run for update;
  if not found then perform private.raise_error('not_found'); end if;
  if r.status <> 'draft' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'payroll_not_draft')); end if;
  if r.prepared_by = (select auth.uid()) then perform private.raise_error('forbidden', jsonb_build_object('reason', 'sod_preparer_cannot_approve')); end if;
  perform pg_advisory_xact_lock(hashtext('payroll:' || r.year || '-' || r.month));
  if exists (select 1 from public.payroll_items mine join public.payroll_items o on o.line_id = mine.line_id
               join public.payroll_runs x on x.id = o.run_id
              where mine.run_id = r.id and mine.line_id is not null and x.id <> r.id
                and x.year = r.year and x.month = r.month and x.status in ('approved', 'paid')) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'payroll_line_in_other_run'));
  end if;
  for u in select distinct user_id from public.payroll_items where run_id = r.id and user_id is not null loop
    perform private.payroll_fit_advances(r.id, u, false);
  end loop;

  select coalesce(sum(net + advance_installment), 0), coalesce(sum(net), 0), coalesce(sum(advance_installment), 0) into v_gross, v_net, v_adv from public.payroll_items where run_id = r.id;
  if v_gross <= 0 then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'payroll_empty')); end if;
  select id into v_exp from public.accounts where code = '5100-' || r.currency and active;
  select id into v_pay from public.accounts where code = '2100-' || r.currency and active;
  select id into v_advacc from public.accounts where code = '1200-' || r.currency and active;
  if v_exp is null or v_pay is null or v_advacc is null then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'donation_account_missing')); end if;
  v_lines := jsonb_build_array(jsonb_build_object('account_id', v_exp, 'debit', v_gross));
  if v_net > 0 then v_lines := v_lines || jsonb_build_array(jsonb_build_object('account_id', v_pay, 'credit', v_net)); end if;
  if v_adv > 0 then v_lines := v_lines || jsonb_build_array(jsonb_build_object('account_id', v_advacc, 'credit', v_adv)); end if;
  e := private.insert_journal_entry((make_date(r.year, r.month, 1) + interval '1 month' - interval '1 day')::date, r.currency,
         'استحقاق رواتب ' || r.year || '-' || r.month, v_lines, null, null, 'payroll_run', r.id);

  for i in select user_id, sum(advance_installment) amt from public.payroll_items
            where run_id = r.id and advance_installment > 0 group by user_id loop
    v_left := i.amt;
    for a in select id, remaining from public.employee_advances where user_id = i.user_id and status = 'active' and currency = r.currency order by created_at for update loop
      exit when v_left <= 0;
      v_take := least(v_left, a.remaining);
      update public.employee_advances set remaining = remaining - v_take, status = case when remaining - v_take = 0 then 'settled' else status end where id = a.id;
      insert into public.payroll_advance_settlements (run_id, advance_id, amount) values (r.id, a.id, v_take);
      v_left := v_left - v_take;
    end loop;
  end loop;
  update public.payroll_runs set status = 'approved', approved_by = (select auth.uid()), accrual_entry_id = e.id where id = r.id returning * into r;
  return to_jsonb(r);
end
$$;

-- ---------------------------------------------------------------- تاريخ الصرف بتوقيت المركز (ع-25)؛ والمنطق كما هو
create or replace function private.pay_payroll(p_run uuid, p_treasury uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare r public.payroll_runs; t public.accounts; v_net numeric; v_pay uuid; v_bal numeric; e public.journal_entries;
begin
  if not private.has_permission('finance.pay', null) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'finance.pay')); end if;
  select * into r from public.payroll_runs where id = p_run for update;
  if not found then perform private.raise_error('not_found'); end if;
  if r.status <> 'approved' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'expense_not_approved')); end if;
  select * into t from public.accounts where id = p_treasury and active and subtype in ('treasury', 'bank') for update;
  if not found or t.currency <> r.currency then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'journal_mixed_currency')); end if;
  select coalesce(sum(net), 0) into v_net from public.payroll_items where run_id = r.id;
  select coalesce(sum(l.debit - l.credit), 0) into v_bal from public.journal_lines l where l.account_id = t.id;
  if v_bal < v_net then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'insufficient_balance')); end if;
  select id into v_pay from public.accounts where code = '2100-' || r.currency;
  if v_net > 0 then
    e := private.insert_journal_entry(private.finance_today(t.id), r.currency, 'صرف رواتب ' || r.year || '-' || r.month,
      jsonb_build_array(jsonb_build_object('account_id', v_pay, 'debit', v_net), jsonb_build_object('account_id', t.id, 'credit', v_net)), null, null, 'payroll_run', r.id);
  end if;
  update public.payroll_runs set status = 'paid', payment_entry_id = e.id where id = r.id returning * into r;
  return to_jsonb(r);
end
$$;

create or replace function private.pay_expense(p_expense uuid, p_treasury uuid, p_date date) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare x public.expenses; t public.accounts; e public.journal_entries; v_bal numeric;
begin
  if not private.has_permission('finance.pay', null) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'finance.pay')); end if;
  select * into x from public.expenses where id = p_expense for update;
  if not found then perform private.raise_error('not_found'); end if;
  if x.status <> 'approved' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'expense_not_approved')); end if;
  select * into t from public.accounts where id = p_treasury and active and subtype in ('treasury', 'bank') for update;
  if not found or t.currency <> x.currency then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'journal_mixed_currency')); end if;
  select coalesce(sum(l.debit - l.credit), 0) into v_bal from public.journal_lines l where l.account_id = t.id;
  if v_bal < x.amount then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'insufficient_balance')); end if;
  e := private.insert_journal_entry(coalesce(p_date, private.finance_today(t.id)), x.currency, 'مصروف: ' || x.title,
    jsonb_build_array(jsonb_build_object('account_id', x.account_id, 'debit', x.amount), jsonb_build_object('account_id', t.id, 'credit', x.amount)),
    null, null, 'expense', x.id);
  update public.expenses set status = 'paid', entry_id = e.id where id = x.id returning * into x;
  return to_jsonb(x);
end
$$;

create or replace function private.pay_reward(p_reward uuid, p_treasury uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare r public.student_rewards; t public.accounts; v_exp uuid; v_bal numeric; e public.journal_entries;
begin
  if not private.has_permission('finance.pay', null) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'finance.pay')); end if;
  select * into r from public.student_rewards where id = p_reward for update;
  if not found then perform private.raise_error('not_found'); end if;
  if r.status <> 'approved' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'expense_not_approved')); end if;
  select * into t from public.accounts where id = p_treasury and active and subtype in ('treasury', 'bank') for update;
  if not found or t.currency <> r.currency then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'journal_mixed_currency')); end if;
  select id into v_exp from public.accounts where code = '5200-' || r.currency and active;
  if not found then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'donation_account_missing')); end if;
  select coalesce(sum(l.debit - l.credit), 0) into v_bal from public.journal_lines l where l.account_id = t.id;
  if v_bal < r.amount then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'insufficient_balance')); end if;
  e := private.insert_journal_entry(private.finance_today(t.id), r.currency, 'مكافأة طالب: ' || r.reason,
    jsonb_build_array(jsonb_build_object('account_id', v_exp, 'debit', r.amount), jsonb_build_object('account_id', t.id, 'credit', r.amount)), null, null, 'student_reward', r.id);
  update public.student_rewards set status = 'paid', entry_id = e.id where id = r.id returning * into r;
  return to_jsonb(r);
end
$$;

create or replace function private.give_advance(p_user uuid, p_amount numeric, p_installments int, p_treasury uuid, p_note text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare t public.accounts; a public.employee_advances; v_acc uuid; v_bal numeric; e public.journal_entries;
begin
  if not private.has_permission('finance.pay', null) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'finance.pay')); end if;
  if not exists (select 1 from public.profiles where id = p_user and account_kind = 'staff') then perform private.raise_error('not_found'); end if;
  select * into t from public.accounts where id = p_treasury and active and subtype in ('treasury', 'bank') for update;
  if not found then perform private.raise_error('not_found'); end if;
  select id into v_acc from public.accounts where code = '1200-' || t.currency and active;
  if not found then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'donation_account_missing')); end if;
  select coalesce(sum(l.debit - l.credit), 0) into v_bal from public.journal_lines l where l.account_id = t.id;
  if v_bal < p_amount then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'insufficient_balance')); end if;
  begin
    insert into public.employee_advances (user_id, amount, currency, installments, remaining, note, created_by)
    values (p_user, p_amount, t.currency, p_installments, p_amount, nullif(btrim(p_note), ''), (select auth.uid())) returning * into a;
  exception when check_violation or not_null_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('amount', 'installments')));
  end;
  e := private.insert_journal_entry(private.finance_today(t.id), t.currency, 'سلفة موظف',
    jsonb_build_array(jsonb_build_object('account_id', v_acc, 'debit', p_amount), jsonb_build_object('account_id', t.id, 'credit', p_amount)), null, null, 'employee_advance', a.id);
  update public.employee_advances set entry_id = e.id where id = a.id returning * into a;
  return to_jsonb(a);
end
$$;

-- ---------------------------------------------------------------- التبرع: إعادة الإرسال بالمفتاح نفسه ترجع التبرع نفسه (ع-11)
drop function public.record_donation(text, text, text, boolean, numeric, text, uuid, text, numeric, text, date);
drop function private.record_donation(text, text, text, boolean, numeric, text, uuid, text, numeric, text, date);
create function private.record_donation(p_kind text, p_donor text, p_phone text, p_anonymous boolean, p_amount numeric, p_currency text, p_treasury uuid,
  p_description text, p_estimated numeric, p_purpose text, p_date date, p_client_op_id uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  d public.donations;
  t public.accounts;
  v_income uuid;
  v_date date;
  v_year smallint;
  v_seq int;
  v_cur text := upper(coalesce(p_currency, ''));
  e public.journal_entries;
begin
  if not private.has_permission('donations.record', null) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'donations.record')); end if;
  if p_client_op_id is not null then
    select * into d from public.donations where recorded_by = (select auth.uid()) and client_op_id = p_client_op_id;
    if found then return to_jsonb(d); end if;
  end if;
  if p_kind = 'cash' then
    select * into t from public.accounts where id = p_treasury and active and subtype in ('treasury', 'bank');
    if not found then perform private.raise_error('not_found'); end if;
    v_cur := t.currency;
    select id into v_income from public.accounts where code = '4100-' || v_cur and active;
    if not found then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'donation_account_missing')); end if;
  end if;
  v_date := coalesce(p_date, private.finance_today(t.id));
  v_year := extract(year from v_date)::smallint;
  perform pg_advisory_xact_lock(hashtext('donations:' || v_year));
  select coalesce(max(receipt_seq), 0) + 1 into v_seq from public.donations where receipt_year = v_year;
  begin
    insert into public.donations (receipt_year, receipt_seq, receipt_no, donor_name, donor_phone, anonymous, kind, amount, currency, in_kind_description,
                                  estimated_value, purpose, center_id, treasury_id, donation_date, recorded_by, client_op_id)
    values (v_year, v_seq, 'DON-' || v_year || '-' || lpad(v_seq::text, 6, '0'), nullif(btrim(p_donor), ''), nullif(btrim(p_phone), ''), coalesce(p_anonymous, false),
            p_kind, case when p_kind = 'cash' then p_amount end, v_cur, nullif(btrim(p_description), ''), p_estimated, nullif(btrim(p_purpose), ''), t.center_id, t.id,
            v_date, (select auth.uid()), p_client_op_id)
    returning * into d;
  exception when check_violation or not_null_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('donor', 'amount', 'description', 'currency')));
  end;
  if p_kind = 'cash' then
    e := private.insert_journal_entry(v_date, v_cur, 'تبرع ' || d.receipt_no,
      jsonb_build_array(jsonb_build_object('account_id', t.id, 'debit', p_amount), jsonb_build_object('account_id', v_income, 'credit', p_amount)),
      null, null, 'donation', d.id);
    update public.donations set entry_id = e.id where id = d.id returning * into d;
  end if;
  return to_jsonb(d);
end
$$;
revoke all on function private.record_donation(text, text, text, boolean, numeric, text, uuid, text, numeric, text, date, uuid) from public, anon;
grant execute on function private.record_donation(text, text, text, boolean, numeric, text, uuid, text, numeric, text, date, uuid) to authenticated;
create function public.record_donation(p_kind text, p_donor text, p_phone text, p_anonymous boolean, p_amount numeric, p_currency text, p_treasury uuid,
  p_description text, p_estimated numeric, p_purpose text, p_date date, p_client_op_id uuid default null) returns jsonb
language sql volatile security invoker set search_path = ''
as $$ select private.record_donation(p_kind, p_donor, p_phone, p_anonymous, p_amount, p_currency, p_treasury, p_description, p_estimated, p_purpose, p_date, p_client_op_id) $$;
revoke all on function public.record_donation(text, text, text, boolean, numeric, text, uuid, text, numeric, text, date, uuid) from public, anon;
grant execute on function public.record_donation(text, text, text, boolean, numeric, text, uuid, text, numeric, text, date, uuid) to authenticated;

-- تقرير المتبرعين لا يعدّ تبرعاً نقدياً أُلغي قيده (ع-11)
create or replace function private.donors_report(p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not private.has_permission('donations.read', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'donations.read'));
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('donor', q.donor, 'currency', q.currency, 'count', q.n, 'cash', q.cash, 'in_kind', q.in_kind,
                                                       'purposes', q.purposes, 'last_date', q.last_date) order by q.currency, q.cash desc nulls last, q.donor)
    from (select case when d.anonymous then 'متبرع مجهول' else btrim(d.donor_name) end as donor, d.currency, count(*) as n,
                 coalesce(sum(d.amount) filter (where d.kind = 'cash'), 0) as cash,
                 coalesce(sum(d.estimated_value) filter (where d.kind = 'in_kind'), 0) as in_kind,
                 string_agg(distinct nullif(btrim(d.purpose), ''), '، ') as purposes, max(d.donation_date) as last_date
            from public.donations d
           where d.donation_date between p_from and p_to
             and not (d.entry_id is not null and exists (select 1 from public.journal_entries x where x.reverses_id = d.entry_id))
           group by 1, 2) q), '[]'::jsonb);
end
$$;

-- ---------------------------------------------------------------- الاستيراد: الاسم المكرر لا يُربط بأي حساب (ع-09)
-- «ambiguous»: أكثر من شخص بالاسم نفسه، فيُحفظ البند بالاسم وحده دون ربط، والربط من شاشة البنود.
create or replace function private.import_pay_lines(p_rows jsonb, p_apply boolean) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  x jsonb; v_out jsonb := '[]'; v_user uuid; v_status text; v_other text; v_line uuid; v_start date; v_n int;
  v_centers uuid[] := '{}'; v_names text[] := '{}';
begin
  if not private.has_permission('payroll.prepare', null) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'payroll.prepare')); end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 2000 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('rows')));
  end if;
  for x in select * from jsonb_array_elements(p_rows) loop
    v_user := null; v_other := null;
    -- في المركز نفسه (أي دور، نشطاً أو موقوفاً)
    select count(*), (min(n.id::text))::uuid into v_n, v_user from (
      select distinct p.id from public.center_memberships m join public.profiles p on p.id = m.user_id
       where m.center_id = (x ->> 'center_id')::uuid and p.account_kind = 'staff'
         and private.norm_ar_name(p.full_name) = private.norm_ar_name(x ->> 'name')) n;
    if v_n = 1 then
      v_status := 'match';
    elsif v_n > 1 then
      v_user := null;
      v_status := 'ambiguous';
    else
      v_user := null;
      select string_agg(distinct c.name, '، ') into v_other
        from public.center_memberships m join public.profiles p on p.id = m.user_id join public.centers c on c.id = m.center_id
       where m.active and p.account_kind = 'staff' and private.norm_ar_name(p.full_name) = private.norm_ar_name(x ->> 'name');
      if v_other is null then
        v_status := 'not_found';
      else
        select count(*), (min(p.id::text))::uuid into v_n, v_user from public.profiles p
         where p.account_kind = 'staff' and private.norm_ar_name(p.full_name) = private.norm_ar_name(x ->> 'name');
        if v_n = 1 then v_status := 'other_center'; else v_user := null; v_status := 'ambiguous'; end if;
      end if;
    end if;
    select l.id into v_line from public.pay_lines l
     where l.active and l.center_id = (x ->> 'center_id')::uuid and l.section = x ->> 'section'
       and ((v_user is not null and l.user_id = v_user) or private.norm_ar_name(l.payee_name) = private.norm_ar_name(x ->> 'name'))
     limit 1;
    v_centers := v_centers || (x ->> 'center_id')::uuid;
    if v_user is not null then v_names := v_names || v_user::text; end if;
    -- بداية دورية «كل N أشهر» لمعلم الدورة: أقدم بداية لدوراته النشطة في المركز
    v_start := null;
    if x ->> 'frequency' = 'every_n' and v_user is not null then
      select date_trunc('month', min(c.start_date))::date into v_start from public.circles c join public.circle_teachers t on t.circle_id = c.id
       where t.user_id = v_user and (t.valid_to is null or t.valid_to > now()) and c.active and c.center_id = (x ->> 'center_id')::uuid and c.type = 'course';
    end if;
    if p_apply then
      perform private.save_pay_line(v_line, (x ->> 'center_id')::uuid, v_user, x ->> 'name', x ->> 'section', x ->> 'job',
        (x ->> 'amount')::numeric, x ->> 'currency', x ->> 'frequency', nullif(x ->> 'every_months', '')::int,
        coalesce(v_start, (select start_month from public.pay_lines where id = v_line), current_date), true, null,
        coalesce(nullif(x ->> 'usd_amount', '')::numeric, (select usd_amount from public.pay_lines where id = v_line)));
    end if;
    v_out := v_out || jsonb_build_array(jsonb_build_object('row', x -> 'row', 'status', v_status, 'other_centers', v_other,
      'user_id', v_user, 'existing', v_line is not null, 'start_month', v_start));
  end loop;
  return jsonb_build_object('rows', v_out, 'missing', coalesce((
    select jsonb_agg(distinct jsonb_build_object('name', p.full_name, 'center', c.name))
      from public.center_memberships m join public.profiles p on p.id = m.user_id join public.centers c on c.id = m.center_id
     where m.active and p.active and p.account_kind = 'staff' and m.role in ('teacher', 'center_supervisor')
       and m.center_id = any (v_centers) and not (p.id::text = any (v_names))), '[]'::jsonb));
end
$$;
