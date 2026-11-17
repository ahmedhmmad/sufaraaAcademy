-- D119 (تصحيح المالك 2026-11-18): المبلغ بالشيكل **مقطوع ثابت** لا ناتج سعر صرف. القيمة الأصلية للبند بالدولار
-- (مثل مكافأة الدورة 100 $)، ويعادلها مبلغ بالشيكل يُكتب كما هو (350 ₪). الصرف في فلسطين بالمبلغ المقطوع، والعودة
-- إلى الدولار تصرف قيمة الدولار المحفوظة نفسها، والرجوع للشيكل يعيد المبلغ المقطوع؛ لا ضرب ولا قسمة في أي منهما.

alter table public.pay_lines
  add column usd_amount numeric(15, 3) check (usd_amount >= 0),      -- القيمة بالدولار (اختيارية)
  add column local_amount numeric(15, 3) check (local_amount >= 0),  -- المبلغ المقطوع بعملة البلد، محفوظ أثناء الصرف بالدولار
  add column local_currency text check (local_currency ~ '^[A-Z]{3}$');
alter table public.payroll_items add column usd_amount numeric(15, 3);

drop function public.set_pay_currency(text, text, numeric);
drop function private.set_pay_currency(text, text, numeric);
alter table public.pay_rates drop column usd_rate;
alter table public.pay_rates add column paying_usd boolean not null default false;

-- ---------------------------------------------------------------- حفظ بند: المبلغ المصروف + قيمته بالدولار
drop function public.save_pay_line(uuid, uuid, uuid, text, text, text, numeric, text, text, int, date, boolean, text);
drop function private.save_pay_line(uuid, uuid, uuid, text, text, text, numeric, text, text, int, date, boolean, text) cascade;
create function private.save_pay_line(
  p_id uuid, p_center uuid, p_user uuid, p_payee_name text, p_section text, p_job text, p_amount numeric, p_currency text,
  p_frequency text, p_every int, p_start date, p_active boolean, p_note text, p_usd_amount numeric
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare l public.pay_lines; v_name text; v_cur text;
begin
  if not private.has_permission('payroll.prepare', null) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'payroll.prepare')); end if;
  if not exists (select 1 from public.centers where id = p_center) then perform private.raise_error('not_found'); end if;
  v_name := coalesce((select full_name from public.profiles where id = p_user), nullif(btrim(p_payee_name), ''));
  v_cur := coalesce(nullif(upper(btrim(p_currency)), ''), (select currency from public.centers where id = p_center));
  begin
    if p_id is null then
      insert into public.pay_lines (center_id, user_id, payee_name, section, job, amount, currency, frequency, every_months, start_month, active, note, created_by,
                                    usd_amount, local_amount, local_currency)
      values (p_center, p_user, v_name, p_section, nullif(btrim(p_job), ''), p_amount, v_cur,
              p_frequency, case when p_frequency = 'every_n' then coalesce(p_every, 3) end,
              date_trunc('month', coalesce(p_start, current_date))::date, coalesce(p_active, true), nullif(btrim(p_note), ''), (select auth.uid()),
              case when v_cur = 'USD' then p_amount else p_usd_amount end,
              case when v_cur = 'USD' then null else p_amount end, case when v_cur = 'USD' then null else v_cur end)
      returning * into l;
    else
      update public.pay_lines set center_id = p_center, user_id = p_user, payee_name = v_name, section = p_section, job = nullif(btrim(p_job), ''),
        amount = p_amount, currency = v_cur, frequency = p_frequency,
        every_months = case when p_frequency = 'every_n' then coalesce(p_every, 3) end,
        start_month = date_trunc('month', coalesce(p_start, start_month))::date, active = coalesce(p_active, active),
        note = nullif(btrim(p_note), ''), updated_at = now(),
        usd_amount = case when v_cur = 'USD' then p_amount else p_usd_amount end,
        local_amount = case when v_cur = 'USD' then local_amount else p_amount end,
        local_currency = case when v_cur = 'USD' then local_currency else v_cur end
       where id = p_id returning * into l;
      if not found then perform private.raise_error('not_found'); end if;
    end if;
  exception when check_violation or not_null_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('pay_line')));
  end;
  return to_jsonb(l);
end
$$;
create function public.save_pay_line(
  p_id uuid, p_center uuid, p_user uuid, p_payee_name text, p_section text, p_job text, p_amount numeric, p_currency text,
  p_frequency text, p_every int, p_start date, p_active boolean, p_note text, p_usd_amount numeric
) returns jsonb
language sql volatile security invoker set search_path = ''
as $$ select private.save_pay_line(p_id, p_center, p_user, p_payee_name, p_section, p_job, p_amount, p_currency, p_frequency, p_every, p_start, p_active, p_note, p_usd_amount) $$;
revoke all on function private.save_pay_line(uuid, uuid, uuid, text, text, text, numeric, text, text, int, date, boolean, text, numeric),
  public.save_pay_line(uuid, uuid, uuid, text, text, text, numeric, text, text, int, date, boolean, text, numeric) from public, anon;
grant execute on function private.save_pay_line(uuid, uuid, uuid, text, text, text, numeric, text, text, int, date, boolean, text, numeric),
  public.save_pay_line(uuid, uuid, uuid, text, text, text, numeric, text, text, int, date, boolean, text, numeric) to authenticated;

-- الاستيراد: عمود اختياري «المبلغ بالدولار»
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
    if v_user is not null and v_n = 1 then
      v_status := 'match';
    else
      v_user := null;
      select string_agg(distinct c.name, '، ') into v_other
        from public.center_memberships m join public.profiles p on p.id = m.user_id join public.centers c on c.id = m.center_id
       where m.active and p.account_kind = 'staff' and private.norm_ar_name(p.full_name) = private.norm_ar_name(x ->> 'name');
      v_status := case when v_other is not null then 'other_center' else 'not_found' end;
      if v_other is not null then
        select p.id into v_user from public.profiles p where p.account_kind = 'staff' and private.norm_ar_name(p.full_name) = private.norm_ar_name(x ->> 'name') limit 1;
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

-- ---------------------------------------------------------------- عملة الصرف لبلد: تبديل بين المبلغ المقطوع وقيمة الدولار
create function private.set_pay_currency(p_country text, p_currency text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare v_country text := upper(btrim(p_country)); v_new text := upper(btrim(p_currency)); v_n int; v_skip int;
begin
  if not private.has_permission('payroll.prepare', null) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'payroll.prepare')); end if;
  if not exists (select 1 from public.pay_rates where country_code = v_country) then perform private.raise_error('not_found'); end if;
  if v_new !~ '^[A-Z]{3}$' then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('currency'))); end if;
  if v_new = 'USD' then
    -- يُحفظ المبلغ المقطوع، ويُصرف بالدولار ما له قيمة دولار
    update public.pay_lines l set local_amount = l.amount, local_currency = l.currency, amount = l.usd_amount, currency = 'USD', updated_at = now()
      from public.centers c
     where c.id = l.center_id and c.country_code = v_country and l.active and l.currency <> 'USD' and l.usd_amount is not null;
    get diagnostics v_n = row_count;
    select count(*) into v_skip from public.pay_lines l join public.centers c on c.id = l.center_id
     where c.country_code = v_country and l.active and l.currency <> 'USD' and l.usd_amount is null;
    update public.pay_rates set paying_usd = true, updated_at = now(), updated_by = (select auth.uid()) where country_code = v_country;
  else
    update public.pay_lines l set amount = l.local_amount, currency = l.local_currency, updated_at = now()
      from public.centers c
     where c.id = l.center_id and c.country_code = v_country and l.active and l.currency = 'USD' and l.local_amount is not null and l.local_currency = v_new;
    get diagnostics v_n = row_count;
    v_skip := 0;
    update public.pay_rates set pay_currency = v_new, paying_usd = false, updated_at = now(), updated_by = (select auth.uid()) where country_code = v_country;
  end if;
  return jsonb_build_object('country', v_country, 'currency', v_new, 'converted', v_n, 'without_usd', v_skip);
end
$$;
create function public.set_pay_currency(p_country text, p_currency text) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.set_pay_currency(p_country, p_currency) $$;
revoke all on function private.set_pay_currency(text, text), public.set_pay_currency(text, text) from public, anon;
grant execute on function private.set_pay_currency(text, text), public.set_pay_currency(text, text) to authenticated;

-- ---------------------------------------------------------------- قيمة الدولار في الكشف والشاشة والمتوقع
create or replace function private.prepare_payroll(p_year int, p_month int, p_currency text) returns jsonb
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
  insert into public.payroll_items (run_id, user_id, base, allowances, advance_installment, payee_name)
  select r.id, c.user_id, c.base, c.allowances,
         least(c.base + c.allowances, coalesce((select sum(least(a.remaining, round(a.amount / a.installments, private.currency_decimals(a.currency))))
            from public.employee_advances a where a.user_id = c.user_id and a.status = 'active' and a.currency = c.currency), 0)), p.full_name
    from public.employee_compensation c join public.profiles p on p.id = c.user_id and p.active
   where c.currency = r.currency and c.base + c.allowances > 0;

  insert into public.payroll_items (run_id, user_id, line_id, center_id, payee_name, job, section, frequency, qty, rate, base, usd_amount)
  select r.id, l.user_id, l.id, l.center_id, l.payee_name, l.job, l.section, l.frequency,
         case when l.frequency = 'per_graduate' then 0 else 1 end, l.amount,
         case when l.frequency = 'per_graduate' then 0 else l.amount end, case when l.currency = 'USD' then null else l.usd_amount end
    from public.pay_lines l
   where l.active and l.currency = r.currency and private.pay_line_due(l.frequency, l.every_months, l.start_month, r.year, r.month)
     and private.pay_line_block(l.section, l.frequency, l.user_id, l.center_id, r.year, r.month) is null;

  -- قسط السلفة لمن ليس له سطر قديم: يُخصم من أكبر سطوره
  update public.payroll_items i set advance_installment = least(i.base, s.inst)
    from (select a.user_id, sum(least(a.remaining, round(a.amount / a.installments, private.currency_decimals(a.currency)))) inst
            from public.employee_advances a where a.status = 'active' and a.currency = r.currency group by a.user_id) s
   where i.run_id = r.id and i.user_id = s.user_id and i.line_id is not null
     and not exists (select 1 from public.payroll_items o where o.run_id = r.id and o.user_id = s.user_id and o.line_id is null)
     and i.id = (select o.id from public.payroll_items o where o.run_id = r.id and o.user_id = s.user_id order by o.base desc, o.id limit 1);
  return to_jsonb(r);
end
$$;

create or replace function private.payroll_data() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select case when private.has_permission('payroll.read', null) then jsonb_build_object(
    'runs', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'year', r.year, 'month', r.month, 'currency', r.currency, 'status', r.status,
        'prepared_by', r.prepared_by,
        'total', (select coalesce(sum(i.net), 0) from public.payroll_items i where i.run_id = r.id),
        'items', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'name', coalesce(i.payee_name, p.full_name), 'has_account', i.user_id is not null,
            'center_id', i.center_id, 'center', ce.name, 'section', i.section, 'job', i.job, 'frequency', i.frequency, 'qty', i.qty, 'rate', i.rate,
            'base', i.base, 'allowances', i.allowances, 'bonuses', i.bonuses, 'usd_amount', i.usd_amount,
            'deductions', i.deductions, 'advance', i.advance_installment, 'net', i.net)
            order by ce.name nulls first, i.section desc nulls first, coalesce(i.payee_name, p.full_name))
          from public.payroll_items i left join public.profiles p on p.id = i.user_id left join public.centers ce on ce.id = i.center_id
          where i.run_id = r.id), '[]'::jsonb)) order by r.year desc, r.month desc)
      from public.payroll_runs r), '[]'::jsonb),
    'lines', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'center_id', l.center_id, 'center', c.name, 'user_id', l.user_id, 'name', l.payee_name,
        'section', l.section, 'job', l.job, 'amount', l.amount, 'currency', l.currency, 'frequency', l.frequency, 'every_months', l.every_months,
        'start_month', l.start_month, 'active', l.active, 'note', l.note, 'usd_amount', l.usd_amount, 'local_amount', l.local_amount, 'local_currency', l.local_currency) order by c.name, l.section desc, l.payee_name)
      from public.pay_lines l join public.centers c on c.id = l.center_id), '[]'::jsonb),
    'centers', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'currency', c.currency, 'country', c.country_code) order by c.name)
      from public.centers c where c.active), '[]'::jsonb),
    'rates', coalesce((select jsonb_agg(to_jsonb(x) order by x.country_code) from public.pay_rates x), '[]'::jsonb),
    'staff', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.full_name, 'base', c.base, 'allowances', c.allowances, 'currency', c.currency,
        'centers', (select coalesce(jsonb_agg(distinct m.center_id), '[]'::jsonb) from public.center_memberships m where m.user_id = p.id and m.active)) order by p.full_name)
      from public.profiles p left join public.employee_compensation c on c.user_id = p.id where p.account_kind = 'staff' and p.active), '[]'::jsonb),
    'can_prepare', private.has_permission('payroll.prepare', null), 'can_approve', private.has_permission('payroll.approve', null), 'can_pay', private.has_permission('finance.pay', null))
  end
$$;

create or replace function private.payroll_forecast(p_year int, p_month int) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select case when private.has_permission('payroll.read', null) then coalesce(jsonb_agg(jsonb_build_object(
      'id', l.id, 'center_id', l.center_id, 'center', c.name, 'name', l.payee_name, 'section', l.section, 'job', l.job,
      'amount', l.amount, 'currency', l.currency, 'usd_amount', case when l.currency = 'USD' then null else l.usd_amount end, 'frequency', l.frequency, 'every_months', l.every_months,
      'status', case when not private.pay_line_due(l.frequency, l.every_months, l.start_month, p_year, p_month) then 'not_due'
                     else coalesce(private.pay_line_block(l.section, l.frequency, l.user_id, l.center_id, p_year, p_month), 'due') end)
      order by c.name, l.section desc, l.payee_name), '[]'::jsonb) end
  from public.pay_lines l join public.centers c on c.id = l.center_id
  where l.active
$$;
