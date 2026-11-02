-- المرحلة 9-6 (spec/27، D9، D94، EX-7.3–7.5): الرواتب بلا ضرائب أو تأمينات. إعداد الكشف ← اعتماده بقيد استحقاق (من أعدّه لا يعتمده، SoD-3) ← صرفه من خزينة. والموظف يرى كشفه فقط (AC-9.8).

create table public.employee_compensation (
  user_id uuid primary key references public.profiles (id),
  base numeric(15, 3) not null default 0 check (base >= 0),
  allowances numeric(15, 3) not null default 0 check (allowances >= 0),
  currency text not null check (currency ~ '^[A-Z]{3}$'),
  updated_at timestamptz not null default now()
);
create trigger trg_audit after insert or update or delete on public.employee_compensation for each row execute function private.audit_row();

create table public.payroll_runs (
  id uuid primary key default gen_random_uuid(),
  year smallint not null,
  month smallint not null check (month between 1 and 12),
  currency text not null,
  status text not null default 'draft' check (status in ('draft', 'approved', 'paid')),
  prepared_by uuid not null,
  approved_by uuid,
  accrual_entry_id uuid references public.journal_entries (id),
  payment_entry_id uuid references public.journal_entries (id),
  created_at timestamptz not null default now(),
  unique (year, month, currency)
);
create trigger trg_audit after insert or update or delete on public.payroll_runs for each row execute function private.audit_row();

create table public.payroll_items (
  id uuid primary key default gen_random_uuid(),
  run_id uuid not null references public.payroll_runs (id),
  user_id uuid not null references public.profiles (id),
  base numeric(15, 3) not null,
  allowances numeric(15, 3) not null default 0,
  bonuses numeric(15, 3) not null default 0 check (bonuses >= 0),
  deductions numeric(15, 3) not null default 0 check (deductions >= 0),
  advance_installment numeric(15, 3) not null default 0 check (advance_installment >= 0),
  net numeric(15, 3) generated always as (base + allowances + bonuses - deductions - advance_installment) stored,
  unique (run_id, user_id),
  check (base + allowances + bonuses - deductions - advance_installment >= 0)
);
create trigger trg_audit after insert or update or delete on public.payroll_items for each row execute function private.audit_row();

alter table public.employee_compensation enable row level security;
alter table public.employee_compensation force row level security;
alter table public.payroll_runs enable row level security;
alter table public.payroll_runs force row level security;
alter table public.payroll_items enable row level security;
alter table public.payroll_items force row level security;
revoke all on public.employee_compensation, public.payroll_runs, public.payroll_items from anon, authenticated;

create function private.set_compensation(p_user uuid, p_base numeric, p_allowances numeric, p_currency text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare c public.employee_compensation;
begin
  if not private.has_permission('payroll.prepare', null) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'payroll.prepare')); end if;
  begin
    insert into public.employee_compensation (user_id, base, allowances, currency) values (p_user, coalesce(p_base, 0), coalesce(p_allowances, 0), upper(p_currency))
    on conflict (user_id) do update set base = excluded.base, allowances = excluded.allowances, currency = excluded.currency, updated_at = now()
    returning * into c;
  exception when check_violation or not_null_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('base', 'allowances', 'currency')));
  end;
  return to_jsonb(c);
end
$$;

create function private.prepare_payroll(p_year int, p_month int, p_currency text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare r public.payroll_runs;
begin
  if not private.has_permission('payroll.prepare', null) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'payroll.prepare')); end if;
  begin
    insert into public.payroll_runs (year, month, currency, prepared_by) values (p_year, p_month, upper(p_currency), (select auth.uid())) returning * into r;
  exception when unique_violation then
    perform private.raise_error('duplicate', jsonb_build_object('reason', 'payroll_exists'));
  when check_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('period')));
  end;
  insert into public.payroll_items (run_id, user_id, base, allowances, advance_installment)
  select r.id, c.user_id, c.base, c.allowances,
         least(c.base + c.allowances, coalesce((select sum(least(a.remaining, round(a.amount / a.installments, private.currency_decimals(a.currency))))
            from public.employee_advances a where a.user_id = c.user_id and a.status = 'active' and a.currency = c.currency), 0))
    from public.employee_compensation c join public.profiles p on p.id = c.user_id and p.active
   where c.currency = r.currency and c.base + c.allowances > 0;
  return to_jsonb(r);
end
$$;

create function private.set_payroll_item(p_item uuid, p_bonuses numeric, p_deductions numeric) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare i public.payroll_items;
begin
  if not private.has_permission('payroll.prepare', null) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'payroll.prepare')); end if;
  if not exists (select 1 from public.payroll_items x join public.payroll_runs r on r.id = x.run_id where x.id = p_item and r.status = 'draft') then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'payroll_not_draft'));
  end if;
  begin
    update public.payroll_items set bonuses = coalesce(p_bonuses, 0), deductions = coalesce(p_deductions, 0) where id = p_item returning * into i;
  exception when check_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('bonuses', 'deductions')));
  end;
  return to_jsonb(i);
end
$$;

-- الاعتماد: قيد الاستحقاق، وخصم الأقساط من السلف
create function private.approve_payroll(p_run uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  r public.payroll_runs;
  v_gross numeric; v_net numeric; v_adv numeric;
  v_exp uuid; v_pay uuid; v_advacc uuid;
  v_lines jsonb;
  e public.journal_entries;
  i record; a record;
  v_left numeric; v_take numeric;
begin
  if not private.has_permission('payroll.approve', null) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'payroll.approve')); end if;
  select * into r from public.payroll_runs where id = p_run for update;
  if not found then perform private.raise_error('not_found'); end if;
  if r.status <> 'draft' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'payroll_not_draft')); end if;
  if r.prepared_by = (select auth.uid()) then perform private.raise_error('forbidden', jsonb_build_object('reason', 'sod_preparer_cannot_approve')); end if;
  select coalesce(sum(net + advance_installment), 0), coalesce(sum(net), 0), coalesce(sum(advance_installment), 0) into v_gross, v_net, v_adv from public.payroll_items where run_id = r.id;
  if v_gross <= 0 then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'payroll_empty')); end if;
  select id into v_exp from public.accounts where code = '5100-' || r.currency and active;
  select id into v_pay from public.accounts where code = '2100-' || r.currency and active;
  select id into v_advacc from public.accounts where code = '1200-' || r.currency and active;
  if v_exp is null or v_pay is null or v_advacc is null then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'donation_account_missing')); end if;
  v_lines := jsonb_build_array(jsonb_build_object('account_id', v_exp, 'debit', v_gross));
  if v_net > 0 then v_lines := v_lines || jsonb_build_array(jsonb_build_object('account_id', v_pay, 'credit', v_net)); end if;
  if v_adv > 0 then v_lines := v_lines || jsonb_build_array(jsonb_build_object('account_id', v_advacc, 'credit', v_adv)); end if;
  e := private.insert_journal_entry(make_date(r.year, r.month, 1) + interval '1 month' - interval '1 day', r.currency, 'استحقاق رواتب ' || r.year || '-' || r.month, v_lines, null, null, 'payroll_run', r.id);
  for i in select user_id, advance_installment from public.payroll_items where run_id = r.id and advance_installment > 0 loop
    v_left := i.advance_installment;
    for a in select id, remaining from public.employee_advances where user_id = i.user_id and status = 'active' and currency = r.currency order by created_at for update loop
      exit when v_left <= 0;
      v_take := least(v_left, a.remaining);
      update public.employee_advances set remaining = remaining - v_take, status = case when remaining - v_take = 0 then 'settled' else status end where id = a.id;
      v_left := v_left - v_take;
    end loop;
  end loop;
  update public.payroll_runs set status = 'approved', approved_by = (select auth.uid()), accrual_entry_id = e.id where id = r.id returning * into r;
  return to_jsonb(r);
end
$$;

create function private.pay_payroll(p_run uuid, p_treasury uuid) returns jsonb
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
    e := private.insert_journal_entry(current_date, r.currency, 'صرف رواتب ' || r.year || '-' || r.month,
      jsonb_build_array(jsonb_build_object('account_id', v_pay, 'debit', v_net), jsonb_build_object('account_id', t.id, 'credit', v_net)), null, null, 'payroll_run', r.id);
  end if;
  update public.payroll_runs set status = 'paid', payment_entry_id = e.id where id = r.id returning * into r;
  return to_jsonb(r);
end
$$;

create function private.payroll_data() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select case when private.has_permission('payroll.read', null) then jsonb_build_object(
    'runs', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'year', r.year, 'month', r.month, 'currency', r.currency, 'status', r.status,
        'total', (select coalesce(sum(i.net), 0) from public.payroll_items i where i.run_id = r.id),
        'items', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'name', p.full_name, 'base', i.base, 'allowances', i.allowances, 'bonuses', i.bonuses,
            'deductions', i.deductions, 'advance', i.advance_installment, 'net', i.net) order by p.full_name)
          from public.payroll_items i join public.profiles p on p.id = i.user_id where i.run_id = r.id), '[]'::jsonb)) order by r.year desc, r.month desc)
      from public.payroll_runs r), '[]'::jsonb),
    'staff', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.full_name, 'base', c.base, 'allowances', c.allowances, 'currency', c.currency) order by p.full_name)
      from public.profiles p left join public.employee_compensation c on c.user_id = p.id where p.account_kind = 'staff' and p.active), '[]'::jsonb),
    'can_prepare', private.has_permission('payroll.prepare', null), 'can_approve', private.has_permission('payroll.approve', null), 'can_pay', private.has_permission('finance.pay', null))
  end
$$;

create function private.my_payslips() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('year', r.year, 'month', r.month, 'currency', r.currency, 'status', r.status, 'base', i.base, 'allowances', i.allowances,
           'bonuses', i.bonuses, 'deductions', i.deductions, 'advance', i.advance_installment, 'net', i.net) order by r.year desc, r.month desc), '[]'::jsonb)
    from public.payroll_items i join public.payroll_runs r on r.id = i.run_id
   where i.user_id = (select auth.uid()) and r.status <> 'draft'
$$;

revoke all on function private.set_compensation(uuid, numeric, numeric, text), private.prepare_payroll(int, int, text), private.set_payroll_item(uuid, numeric, numeric),
  private.approve_payroll(uuid), private.pay_payroll(uuid, uuid), private.payroll_data(), private.my_payslips() from public, anon;
grant execute on function private.set_compensation(uuid, numeric, numeric, text), private.prepare_payroll(int, int, text), private.set_payroll_item(uuid, numeric, numeric),
  private.approve_payroll(uuid), private.pay_payroll(uuid, uuid), private.payroll_data(), private.my_payslips() to authenticated;
create function public.set_compensation(p_user uuid, p_base numeric, p_allowances numeric, p_currency text) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.set_compensation(p_user, p_base, p_allowances, p_currency) $$;
create function public.prepare_payroll(p_year int, p_month int, p_currency text) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.prepare_payroll(p_year, p_month, p_currency) $$;
create function public.set_payroll_item(p_item uuid, p_bonuses numeric, p_deductions numeric) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.set_payroll_item(p_item, p_bonuses, p_deductions) $$;
create function public.approve_payroll(p_run uuid) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.approve_payroll(p_run) $$;
create function public.pay_payroll(p_run uuid, p_treasury uuid) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.pay_payroll(p_run, p_treasury) $$;
create function public.payroll_data() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.payroll_data() $$;
create function public.my_payslips() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.my_payslips() $$;
revoke all on function public.set_compensation(uuid, numeric, numeric, text), public.prepare_payroll(int, int, text), public.set_payroll_item(uuid, numeric, numeric),
  public.approve_payroll(uuid), public.pay_payroll(uuid, uuid), public.payroll_data(), public.my_payslips() from public, anon;
grant execute on function public.set_compensation(uuid, numeric, numeric, text), public.prepare_payroll(int, int, text), public.set_payroll_item(uuid, numeric, numeric),
  public.approve_payroll(uuid), public.pay_payroll(uuid, uuid), public.payroll_data(), public.my_payslips() to authenticated;
