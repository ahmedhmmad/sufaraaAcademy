-- المرحلة 9-5 (spec/27): مكافآت الطلاب (اقتراح ← موافقة ← صرف) وسلف الموظفين (صرف ورصيد متبقٍّ يُخصم في الرواتب 9-6). قواعد المكافأة الآلية مؤجلة.

create table public.student_rewards (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students (id),
  center_id uuid not null references public.centers (id),
  reason text not null check (char_length(btrim(reason)) between 3 and 300),
  amount numeric(15, 3) not null check (amount > 0),
  currency text not null,
  status text not null default 'proposed' check (status in ('proposed', 'approved', 'rejected', 'paid')),
  proposed_by uuid not null,
  decided_by uuid,
  decided_at timestamptz,
  entry_id uuid references public.journal_entries (id),
  created_at timestamptz not null default now()
);
create index student_rewards_student_idx on public.student_rewards (student_id);
create trigger trg_audit after insert or update or delete on public.student_rewards for each row execute function private.audit_row();

create table public.employee_advances (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id),
  amount numeric(15, 3) not null check (amount > 0),
  currency text not null,
  installments smallint not null check (installments between 1 and 60),
  remaining numeric(15, 3) not null check (remaining >= 0),
  status text not null default 'active' check (status in ('active', 'settled')),
  note text check (char_length(note) <= 300),
  entry_id uuid references public.journal_entries (id),
  created_by uuid not null,
  created_at timestamptz not null default now()
);
create index employee_advances_user_idx on public.employee_advances (user_id, status);
create trigger trg_audit after insert or update or delete on public.employee_advances for each row execute function private.audit_row();

alter table public.student_rewards enable row level security;
alter table public.student_rewards force row level security;
alter table public.employee_advances enable row level security;
alter table public.employee_advances force row level security;
revoke all on public.student_rewards, public.employee_advances from anon, authenticated;

create function private.propose_reward(p_student uuid, p_amount numeric, p_reason text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare s public.students; r public.student_rewards; v_cur text;
begin
  select * into s from public.students where id = p_student;
  if not found then perform private.raise_error('not_found'); end if;
  if not (private.has_permission('rewards.propose', s.home_center_id)
          or exists (select 1 from public.enrollments e where e.student_id = s.id and e.status = 'active' and private.teaches_circle_for((select auth.uid()), e.circle_id))) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'rewards.propose'));
  end if;
  select currency into v_cur from public.centers where id = s.home_center_id;
  begin
    insert into public.student_rewards (student_id, center_id, reason, amount, currency, proposed_by)
    values (s.id, s.home_center_id, btrim(p_reason), p_amount, v_cur, (select auth.uid())) returning * into r;
  exception when check_violation or not_null_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('amount', 'reason')));
  end;
  return to_jsonb(r);
end
$$;

create function private.decide_reward(p_reward uuid, p_approve boolean) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare r public.student_rewards;
begin
  if not private.has_permission('rewards.approve', null) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'rewards.approve')); end if;
  update public.student_rewards set status = case when p_approve then 'approved' else 'rejected' end, decided_by = (select auth.uid()), decided_at = now()
   where id = p_reward and status = 'proposed' returning * into r;
  if not found then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'expense_not_pending')); end if;
  return to_jsonb(r);
end
$$;

create function private.pay_reward(p_reward uuid, p_treasury uuid) returns jsonb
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
  e := private.insert_journal_entry(current_date, r.currency, 'مكافأة طالب: ' || r.reason,
    jsonb_build_array(jsonb_build_object('account_id', v_exp, 'debit', r.amount), jsonb_build_object('account_id', t.id, 'credit', r.amount)), null, null, 'student_reward', r.id);
  update public.student_rewards set status = 'paid', entry_id = e.id where id = r.id returning * into r;
  return to_jsonb(r);
end
$$;

create function private.give_advance(p_user uuid, p_amount numeric, p_installments int, p_treasury uuid, p_note text) returns jsonb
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
  e := private.insert_journal_entry(current_date, t.currency, 'سلفة موظف',
    jsonb_build_array(jsonb_build_object('account_id', v_acc, 'debit', p_amount), jsonb_build_object('account_id', t.id, 'credit', p_amount)), null, null, 'employee_advance', a.id);
  update public.employee_advances set entry_id = e.id where id = a.id returning * into a;
  return to_jsonb(a);
end
$$;

create function private.rewards_advances_data() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'rewards', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'student', p.full_name, 'center', c.name, 'reason', r.reason, 'amount', r.amount, 'currency', r.currency, 'status', r.status) order by r.created_at desc)
        from public.student_rewards r join public.students s on s.id = r.student_id join public.profiles p on p.id = s.profile_id join public.centers c on c.id = r.center_id
       where private.has_permission('rewards.read', r.center_id)), '[]'::jsonb),
    'advances', case when private.has_permission('finance.pay', null) then coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'name', p.full_name, 'amount', a.amount, 'remaining', a.remaining,
          'currency', a.currency, 'installments', a.installments, 'status', a.status) order by a.created_at desc)
        from public.employee_advances a join public.profiles p on p.id = a.user_id), '[]'::jsonb) else '[]'::jsonb end,
    'staff', case when private.has_permission('finance.pay', null) then coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.full_name) order by p.full_name)
        from public.profiles p where p.account_kind = 'staff' and p.active), '[]'::jsonb) else '[]'::jsonb end,
    'can_decide', private.has_permission('rewards.approve', null), 'can_pay', private.has_permission('finance.pay', null))
$$;

revoke all on function private.propose_reward(uuid, numeric, text), private.decide_reward(uuid, boolean), private.pay_reward(uuid, uuid), private.give_advance(uuid, numeric, int, uuid, text), private.rewards_advances_data() from public, anon;
grant execute on function private.propose_reward(uuid, numeric, text), private.decide_reward(uuid, boolean), private.pay_reward(uuid, uuid), private.give_advance(uuid, numeric, int, uuid, text), private.rewards_advances_data() to authenticated;
create function public.propose_reward(p_student uuid, p_amount numeric, p_reason text) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.propose_reward(p_student, p_amount, p_reason) $$;
create function public.decide_reward(p_reward uuid, p_approve boolean) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.decide_reward(p_reward, p_approve) $$;
create function public.pay_reward(p_reward uuid, p_treasury uuid) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.pay_reward(p_reward, p_treasury) $$;
create function public.give_advance(p_user uuid, p_amount numeric, p_installments int, p_treasury uuid, p_note text default null) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.give_advance(p_user, p_amount, p_installments, p_treasury, p_note) $$;
create function public.rewards_advances_data() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.rewards_advances_data() $$;
revoke all on function public.propose_reward(uuid, numeric, text), public.decide_reward(uuid, boolean), public.pay_reward(uuid, uuid), public.give_advance(uuid, numeric, int, uuid, text), public.rewards_advances_data() from public, anon;
grant execute on function public.propose_reward(uuid, numeric, text), public.decide_reward(uuid, boolean), public.pay_reward(uuid, uuid), public.give_advance(uuid, numeric, int, uuid, text), public.rewards_advances_data() to authenticated;
