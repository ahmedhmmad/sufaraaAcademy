-- المرحلة 9-3 (spec/27، BR-5.2): المصروف: طلب، ثم موافقة واحد من الإدارة، ثم صرف من خزينة بقيد تلقائي. والطلبية المعتمدة تُنشئ مصروفاً واحداً.

create table public.expenses (
  id uuid primary key default gen_random_uuid(),
  center_id uuid not null references public.centers (id),
  title text not null check (char_length(btrim(title)) between 2 and 200),
  amount numeric(15, 3) not null check (amount > 0),
  currency text not null check (currency ~ '^[A-Z]{3}$'),
  account_id uuid not null references public.accounts (id),
  request_id uuid unique references public.requests (id),
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected', 'paid')),
  requested_by uuid not null,
  decided_by uuid,
  decided_at timestamptz,
  decision_note text,
  entry_id uuid references public.journal_entries (id),
  created_at timestamptz not null default now()
);
create index expenses_status_idx on public.expenses (status, center_id);
create trigger trg_audit after insert or update or delete on public.expenses for each row execute function private.audit_row();
alter table public.expenses enable row level security;
alter table public.expenses force row level security;
revoke all on public.expenses from anon, authenticated;

create function private.create_expense(p_center uuid, p_title text, p_amount numeric, p_account uuid, p_request uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  r public.requests;
  a public.accounts;
  x public.expenses;
  v_center uuid := p_center;
  v_title text := p_title;
  v_amount numeric := p_amount;
  v_cur text;
begin
  if p_request is not null then
    select * into r from public.requests where id = p_request;
    if not found then perform private.raise_error('not_found'); end if;
    if r.status <> 'approved' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'request_not_approved')); end if;
    v_center := r.center_id;
    v_title := coalesce(nullif(btrim(p_title), ''), r.title);
    v_amount := coalesce(p_amount, r.approved_total);
  end if;
  if not private.has_permission('expenses.create', v_center) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'expenses.create')); end if;
  select currency into v_cur from public.centers where id = v_center;
  if not found then perform private.raise_error('not_found'); end if;
  select * into a from public.accounts where id = p_account and active and type = 'expense';
  if not found or a.currency <> v_cur then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'journal_mixed_currency')); end if;
  begin
    insert into public.expenses (center_id, title, amount, currency, account_id, request_id, requested_by)
    values (v_center, btrim(v_title), v_amount, v_cur, a.id, p_request, (select auth.uid())) returning * into x;
  exception when unique_violation then
    perform private.raise_error('duplicate', jsonb_build_object('reason', 'expense_exists'));
  when check_violation or not_null_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('title', 'amount')));
  end;
  return to_jsonb(x);
end
$$;

create function private.decide_expense(p_expense uuid, p_approve boolean, p_note text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare x public.expenses;
begin
  if not private.has_permission('expenses.approve', null) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'expenses.approve')); end if;
  select * into x from public.expenses where id = p_expense for update;
  if not found then perform private.raise_error('not_found'); end if;
  if x.status <> 'pending' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'expense_not_pending')); end if;
  update public.expenses set status = case when p_approve then 'approved' else 'rejected' end, decided_by = (select auth.uid()), decided_at = now(),
         decision_note = nullif(btrim(p_note), '') where id = x.id returning * into x;
  return to_jsonb(x);
end
$$;

-- الصرف مرة واحدة (القفل والحالة، AC-9.3)
create function private.pay_expense(p_expense uuid, p_treasury uuid, p_date date) returns jsonb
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
  e := private.insert_journal_entry(coalesce(p_date, current_date), x.currency, 'مصروف: ' || x.title,
    jsonb_build_array(jsonb_build_object('account_id', x.account_id, 'debit', x.amount), jsonb_build_object('account_id', t.id, 'credit', x.amount)),
    null, null, 'expense', x.id);
  update public.expenses set status = 'paid', entry_id = e.id where id = x.id returning * into x;
  return to_jsonb(x);
end
$$;

-- قائمة المصروفات، والطلبيات المعتمدة ذات القيمة بلا مصروف
create function private.expenses_data() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'expenses', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'title', x.title, 'amount', x.amount, 'currency', x.currency, 'status', x.status,
                  'center', c.name, 'requested_by', p.full_name, 'decided_by', d.full_name, 'from_request', x.request_id is not null) order by x.created_at desc)
        from public.expenses x join public.centers c on c.id = x.center_id left join public.profiles p on p.id = x.requested_by left join public.profiles d on d.id = x.decided_by
       where private.has_permission('finance.read', x.center_id)), '[]'::jsonb),
    'requests', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'title', r.title, 'number', r.number, 'amount', r.approved_total, 'center', c.name, 'center_id', c.id, 'currency', c.currency) order by r.decided_at desc)
        from public.requests r join public.centers c on c.id = r.center_id
       where r.status = 'approved' and r.approved_total > 0 and not exists (select 1 from public.expenses x where x.request_id = r.id)
         and private.has_permission('expenses.create', r.center_id)), '[]'::jsonb),
    'can_decide', private.has_permission('expenses.approve', null),
    'can_pay', private.has_permission('finance.pay', null))
$$;

revoke all on function private.create_expense(uuid, text, numeric, uuid, uuid), private.decide_expense(uuid, boolean, text), private.pay_expense(uuid, uuid, date), private.expenses_data() from public, anon;
grant execute on function private.create_expense(uuid, text, numeric, uuid, uuid), private.decide_expense(uuid, boolean, text), private.pay_expense(uuid, uuid, date), private.expenses_data() to authenticated;
grant execute on function private.insert_journal_entry(date, text, text, jsonb, uuid, uuid, text, uuid) to authenticated;
create function public.create_expense(p_center uuid, p_title text, p_amount numeric, p_account uuid, p_request uuid default null) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.create_expense(p_center, p_title, p_amount, p_account, p_request) $$;
create function public.decide_expense(p_expense uuid, p_approve boolean, p_note text default null) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.decide_expense(p_expense, p_approve, p_note) $$;
create function public.pay_expense(p_expense uuid, p_treasury uuid, p_date date default null) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.pay_expense(p_expense, p_treasury, p_date) $$;
create function public.expenses_data() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.expenses_data() $$;
revoke all on function public.create_expense(uuid, text, numeric, uuid, uuid), public.decide_expense(uuid, boolean, text), public.pay_expense(uuid, uuid, date), public.expenses_data() from public, anon;
grant execute on function public.create_expense(uuid, text, numeric, uuid, uuid), public.decide_expense(uuid, boolean, text), public.pay_expense(uuid, uuid, date), public.expenses_data() to authenticated;
-- النواة داخلية: لا تُستدعى إلا من دوال definer
revoke execute on function private.insert_journal_entry(date, text, text, jsonb, uuid, uuid, text, uuid) from authenticated;
