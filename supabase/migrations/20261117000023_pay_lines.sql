-- D119: كشف الرواتب حسب المراكز (spec/39، بطلب المالك 2026-11-17 وملف «مراكز الدرداء.xlsx»).
-- بند راتب لكل (شخص، مركز، قسم): العمل، والمبلغ والعملة، والدورية (شهري / كل N أشهر / لكل تخريج).
-- الشخص قد يكون بلا حساب في النظام (مراسلة، مساعدة، آذنة): يُذكر باسمه فقط.
-- الصرف في فلسطين بالشيكل (350 ₪ = 100 $)، مع إمكان العودة للدولار بتحويل البنود بالسعر المسجَّل.

-- ---------------------------------------------------------------- عملة الصرف لكل بلد وسعرها مقابل الدولار
create table public.pay_rates (
  country_code text primary key check (country_code ~ '^[A-Z]{2}$'),
  pay_currency text not null check (pay_currency ~ '^[A-Z]{3}$'),
  usd_rate numeric(12, 4) not null check (usd_rate > 0),  -- كم من عملة الصرف يعادل دولاراً واحداً
  updated_at timestamptz not null default now(),
  updated_by uuid
);
alter table public.pay_rates enable row level security;
alter table public.pay_rates force row level security;
revoke all on public.pay_rates from anon, authenticated;
create trigger trg_audit after insert or update or delete on public.pay_rates for each row execute function private.audit_row();
insert into public.pay_rates (country_code, pay_currency, usd_rate) values ('PS', 'ILS', 3.5);

-- ---------------------------------------------------------------- بنود الرواتب
create table public.pay_lines (
  id uuid primary key default gen_random_uuid(),
  center_id uuid not null references public.centers (id),
  user_id uuid references public.profiles (id),
  payee_name text not null check (char_length(btrim(payee_name)) between 2 and 120),
  section text not null check (section in ('hifz', 'course')),
  job text check (char_length(job) <= 60),
  amount numeric(15, 3) not null check (amount >= 0),
  currency text not null check (currency ~ '^[A-Z]{3}$'),
  frequency text not null check (frequency in ('monthly', 'every_n', 'per_graduate')),
  every_months smallint check (every_months between 2 and 12),
  start_month date not null default date_trunc('month', current_date)::date check (extract(day from start_month) = 1),
  active boolean not null default true,
  note text check (char_length(note) <= 200),
  created_at timestamptz not null default now(),
  created_by uuid,
  updated_at timestamptz not null default now(),
  check ((frequency = 'every_n') = (every_months is not null))
);
create index pay_lines_center_idx on public.pay_lines (center_id) where active;
alter table public.pay_lines enable row level security;
alter table public.pay_lines force row level security;
revoke all on public.pay_lines from anon, authenticated;
create trigger trg_audit after insert or update or delete on public.pay_lines for each row execute function private.audit_row();

-- ---------------------------------------------------------------- سطور الكشف تحمل البند ومركزه
alter table public.payroll_items
  alter column user_id drop not null,
  add column line_id uuid references public.pay_lines (id),
  add column center_id uuid references public.centers (id),
  add column payee_name text,
  add column job text,
  add column section text,
  add column frequency text,
  add column qty numeric(8, 2) not null default 1 check (qty >= 0),
  add column rate numeric(15, 3);
alter table public.payroll_items drop constraint payroll_items_run_id_user_id_key;
create unique index payroll_items_run_line_key on public.payroll_items (run_id, line_id) where line_id is not null;
create unique index payroll_items_run_user_key on public.payroll_items (run_id, user_id) where line_id is null;
alter table public.payroll_items add check (user_id is not null or payee_name is not null);

-- هل يستحق البند في شهر الكشف؟ الشهري دائماً، وكل N أشهر بعد مضي N من بدايته، ولكل تخريج دائماً (بعدد صفر يُعدَّل)
create function private.pay_line_due(p_freq text, p_every int, p_start date, p_year int, p_month int) returns boolean
language sql immutable set search_path = ''
as $$
  select make_date(p_year, p_month, 1) >= p_start and (p_freq <> 'every_n' or (
    (p_year * 12 + p_month) - (extract(year from p_start)::int * 12 + extract(month from p_start)::int) > 0
    and ((p_year * 12 + p_month) - (extract(year from p_start)::int * 12 + extract(month from p_start)::int)) % p_every = 0))
$$;

-- بند الدورة يُصرف فقط ما دامت للمعلم دورة قائمة في المركز (بطلب المالك): بدأت قبل نهاية الشهر، ولم تنتهِ قبل بدايته.
-- «كل N أشهر» تُصرف آخر دفعة في الشهر الذي يلي نهاية الدورة أيضاً (الصرف بعد مضي المدة). و«لكل تخريج» لا يُقيَّد (التخريج آخر الدورة).
-- يرجع null إن كان البند مستحقاً، وإلا سبب الاستبعاد.
create function private.pay_line_block(p_section text, p_freq text, p_user uuid, p_center uuid, p_year int, p_month int) returns text
language sql stable security definer set search_path = ''
as $$
  select case
    when p_section <> 'course' or p_freq = 'per_graduate' then null
    when p_user is null then null
    when not exists (
      select 1 from public.circles c join public.circle_teachers t on t.circle_id = c.id
       where t.user_id = p_user and c.center_id = p_center and c.type = 'course' and c.active
         and (t.valid_to is null or t.valid_to >= make_date(p_year, p_month, 1)))
      then 'no_course'
    when not exists (
      select 1 from public.circles c join public.circle_teachers t on t.circle_id = c.id
       where t.user_id = p_user and c.center_id = p_center and c.type = 'course' and c.active
         and (t.valid_to is null or t.valid_to >= make_date(p_year, p_month, 1))
         and (c.start_date is null or c.start_date <= (make_date(p_year, p_month, 1) + interval '1 month - 1 day')::date)
         and (c.plan_end_date is null or c.plan_end_date >= case when p_freq = 'every_n'
                then (make_date(p_year, p_month, 1) - interval '1 month')::date else make_date(p_year, p_month, 1) end))
      then 'course_ended'
    else null end
$$;
revoke all on function private.pay_line_block(text, text, uuid, uuid, int, int) from public, anon;
grant execute on function private.pay_line_block(text, text, uuid, uuid, int, int) to authenticated;

-- الراتب المتوقع لشهر (قبل إعداد كشفه): كل بند نشط، وهل يستحق، ولماذا لا
create function private.payroll_forecast(p_year int, p_month int) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select case when private.has_permission('payroll.read', null) then coalesce(jsonb_agg(jsonb_build_object(
      'id', l.id, 'center_id', l.center_id, 'center', c.name, 'name', l.payee_name, 'section', l.section, 'job', l.job,
      'amount', l.amount, 'currency', l.currency, 'frequency', l.frequency, 'every_months', l.every_months,
      'status', case when not private.pay_line_due(l.frequency, l.every_months, l.start_month, p_year, p_month) then 'not_due'
                     else coalesce(private.pay_line_block(l.section, l.frequency, l.user_id, l.center_id, p_year, p_month), 'due') end)
      order by c.name, l.section desc, l.payee_name), '[]'::jsonb) end
  from public.pay_lines l join public.centers c on c.id = l.center_id
  where l.active
$$;
create function public.payroll_forecast(p_year int, p_month int) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.payroll_forecast(p_year, p_month) $$;
revoke all on function private.payroll_forecast(int, int), public.payroll_forecast(int, int) from public, anon;
grant execute on function private.payroll_forecast(int, int), public.payroll_forecast(int, int) to authenticated;

-- ---------------------------------------------------------------- حفظ بند
create function private.save_pay_line(
  p_id uuid, p_center uuid, p_user uuid, p_payee_name text, p_section text, p_job text, p_amount numeric, p_currency text,
  p_frequency text, p_every int, p_start date, p_active boolean, p_note text
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare l public.pay_lines; v_name text;
begin
  if not private.has_permission('payroll.prepare', null) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'payroll.prepare')); end if;
  if not exists (select 1 from public.centers where id = p_center) then perform private.raise_error('not_found'); end if;
  v_name := coalesce((select full_name from public.profiles where id = p_user), nullif(btrim(p_payee_name), ''));
  begin
    if p_id is null then
      insert into public.pay_lines (center_id, user_id, payee_name, section, job, amount, currency, frequency, every_months, start_month, active, note, created_by)
      values (p_center, p_user, v_name, p_section, nullif(btrim(p_job), ''), p_amount,
              coalesce(nullif(upper(btrim(p_currency)), ''), (select currency from public.centers where id = p_center)),
              p_frequency, case when p_frequency = 'every_n' then coalesce(p_every, 3) end,
              date_trunc('month', coalesce(p_start, current_date))::date, coalesce(p_active, true), nullif(btrim(p_note), ''), (select auth.uid()))
      returning * into l;
    else
      update public.pay_lines set center_id = p_center, user_id = p_user, payee_name = v_name, section = p_section, job = nullif(btrim(p_job), ''),
        amount = p_amount, currency = coalesce(nullif(upper(btrim(p_currency)), ''), currency), frequency = p_frequency,
        every_months = case when p_frequency = 'every_n' then coalesce(p_every, 3) end,
        start_month = date_trunc('month', coalesce(p_start, start_month))::date, active = coalesce(p_active, active),
        note = nullif(btrim(p_note), ''), updated_at = now()
       where id = p_id returning * into l;
      if not found then perform private.raise_error('not_found'); end if;
    end if;
  exception when check_violation or not_null_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('pay_line')));
  end;
  return to_jsonb(l);
end
$$;

-- ---------------------------------------------------------------- استيراد ملف الرواتب (معاينة ثم حفظ)
-- p_rows: [{row, center_id, section, name, job, amount, currency, frequency, every_months}]
-- لكل سطر: من يطابقه في المركز (match)، أو في مركز آخر (other_center)، أو لا أحد (not_found، يُحفظ باسمه بلا حساب)،
-- وهل البند جديد أم تحديث. وmissing: طاقم المراكز المعنية (معلمون ومشرفون نشطون) ممن ليسوا في الملف.
create function private.import_pay_lines(p_rows jsonb, p_apply boolean) returns jsonb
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
        coalesce(v_start, (select start_month from public.pay_lines where id = v_line), current_date), true, null);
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

-- ---------------------------------------------------------------- العودة إلى الدولار (أو إلى عملة البلد) بالسعر المسجَّل
create function private.set_pay_currency(p_country text, p_currency text, p_usd_rate numeric) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare v_old public.pay_rates; v_new text := upper(btrim(p_currency)); v_rate numeric; v_n int;
begin
  if not private.has_permission('payroll.prepare', null) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'payroll.prepare')); end if;
  select * into v_old from public.pay_rates where country_code = upper(p_country) for update;
  if not found then perform private.raise_error('not_found'); end if;
  v_rate := coalesce(p_usd_rate, v_old.usd_rate);
  if v_new !~ '^[A-Z]{3}$' or v_rate <= 0 then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('currency'))); end if;
  -- تحويل البنود النشطة لمراكز البلد: من عملة البلد إلى الدولار بالقسمة، ومن الدولار إلى عملة البلد بالضرب
  update public.pay_lines l set
      amount = round(case when l.currency = 'USD' and v_new <> 'USD' then l.amount * v_rate
                          when l.currency <> 'USD' and v_new = 'USD' then l.amount / v_rate else l.amount end, 2),
      currency = v_new, updated_at = now()
    from public.centers c
   where c.id = l.center_id and c.country_code = v_old.country_code and l.active and l.currency <> v_new;
  get diagnostics v_n = row_count;
  update public.pay_rates set pay_currency = case when v_new = 'USD' then pay_currency else v_new end, usd_rate = v_rate,
         updated_at = now(), updated_by = (select auth.uid())
   where country_code = v_old.country_code;
  return jsonb_build_object('country', v_old.country_code, 'currency', v_new, 'converted', v_n, 'usd_rate', v_rate);
end
$$;

-- ---------------------------------------------------------------- إعداد الكشف: البنود القديمة (employee_compensation) + بنود المراكز المستحقة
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

  insert into public.payroll_items (run_id, user_id, line_id, center_id, payee_name, job, section, frequency, qty, rate, base)
  select r.id, l.user_id, l.id, l.center_id, l.payee_name, l.job, l.section, l.frequency,
         case when l.frequency = 'per_graduate' then 0 else 1 end, l.amount,
         case when l.frequency = 'per_graduate' then 0 else l.amount end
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

-- عدد التخريجات (أو أي عدد) لسطر في كشف مسودة: المبلغ = السعر × العدد
create function private.set_payroll_item_qty(p_item uuid, p_qty numeric) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare i public.payroll_items;
begin
  if not private.has_permission('payroll.prepare', null) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'payroll.prepare')); end if;
  if not exists (select 1 from public.payroll_items x join public.payroll_runs r on r.id = x.run_id where x.id = p_item and r.status = 'draft' and x.line_id is not null) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'payroll_not_draft'));
  end if;
  begin
    update public.payroll_items set qty = p_qty, base = round(rate * p_qty, 3), advance_installment = least(advance_installment, round(rate * p_qty, 3))
     where id = p_item returning * into i;
  exception when check_violation or not_null_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('qty')));
  end;
  return to_jsonb(i);
end
$$;

-- حذف كشف مسودة لإعادة إعداده بعد تعديل البنود
create function private.delete_payroll_run(p_run uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
begin
  if not private.has_permission('payroll.prepare', null) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'payroll.prepare')); end if;
  if not exists (select 1 from public.payroll_runs where id = p_run and status = 'draft') then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'payroll_not_draft'));
  end if;
  delete from public.payroll_items where run_id = p_run;
  delete from public.payroll_runs where id = p_run;
  return jsonb_build_object('id', p_run, 'deleted', true);
end
$$;

-- ---------------------------------------------------------------- بيانات الشاشة
create or replace function private.payroll_data() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select case when private.has_permission('payroll.read', null) then jsonb_build_object(
    'runs', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'year', r.year, 'month', r.month, 'currency', r.currency, 'status', r.status,
        'prepared_by', r.prepared_by,
        'total', (select coalesce(sum(i.net), 0) from public.payroll_items i where i.run_id = r.id),
        'items', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'name', coalesce(i.payee_name, p.full_name), 'has_account', i.user_id is not null,
            'center_id', i.center_id, 'center', ce.name, 'section', i.section, 'job', i.job, 'frequency', i.frequency, 'qty', i.qty, 'rate', i.rate,
            'base', i.base, 'allowances', i.allowances, 'bonuses', i.bonuses,
            'deductions', i.deductions, 'advance', i.advance_installment, 'net', i.net)
            order by ce.name nulls first, i.section desc nulls first, coalesce(i.payee_name, p.full_name))
          from public.payroll_items i left join public.profiles p on p.id = i.user_id left join public.centers ce on ce.id = i.center_id
          where i.run_id = r.id), '[]'::jsonb)) order by r.year desc, r.month desc)
      from public.payroll_runs r), '[]'::jsonb),
    'lines', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'center_id', l.center_id, 'center', c.name, 'user_id', l.user_id, 'name', l.payee_name,
        'section', l.section, 'job', l.job, 'amount', l.amount, 'currency', l.currency, 'frequency', l.frequency, 'every_months', l.every_months,
        'start_month', l.start_month, 'active', l.active, 'note', l.note) order by c.name, l.section desc, l.payee_name)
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

-- كشف راتبي: مجموع سطور الشخص في الكشف (قد تكون له سطور في أكثر من مركز)
create or replace function private.my_payslips() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('year', s.year, 'month', s.month, 'currency', s.currency, 'status', s.status, 'base', s.base, 'allowances', s.allowances,
           'bonuses', s.bonuses, 'deductions', s.deductions, 'advance', s.advance, 'net', s.net) order by s.year desc, s.month desc), '[]'::jsonb)
    from (select r.year, r.month, r.currency, r.status, sum(i.base) base, sum(i.allowances) allowances, sum(i.bonuses) bonuses,
                 sum(i.deductions) deductions, sum(i.advance_installment) advance, sum(i.net) net
            from public.payroll_items i join public.payroll_runs r on r.id = i.run_id
           where i.user_id = (select auth.uid()) and r.status <> 'draft'
           group by r.id, r.year, r.month, r.currency, r.status) s
$$;

-- ---------------------------------------------------------------- دليل الشيكل (مراكز فلسطين) إن لم يكن
insert into public.accounts (code, name, type, subtype, currency)
select r.code || '-ILS', r.name, r.type, r.subtype, 'ILS' from (values
  ('1100-HQ', 'الخزينة المركزية', 'asset', 'treasury'),
  ('1200', 'سلف الموظفين', 'asset', 'advances'),
  ('1900', 'وسيط تحويل العملات', 'asset', 'fx_clearing'),
  ('2100', 'رواتب مستحقة', 'liability', 'payable_salaries'),
  ('2200', 'مكافآت مستحقة', 'liability', 'payable_rewards'),
  ('3000', 'رأس المال والأرصدة الافتتاحية', 'equity', 'general'),
  ('4100', 'التبرعات', 'income', 'general'),
  ('5100', 'الرواتب', 'expense', 'general'),
  ('5200', 'مكافآت الطلاب', 'expense', 'general'),
  ('5300', 'مصروفات تشغيلية', 'expense', 'general')
) r(code, name, type, subtype)
where exists (select 1 from public.centers where currency = 'ILS')
on conflict (code) do nothing;

-- ---------------------------------------------------------------- الصلاحيات والأغلفة
revoke all on function private.pay_line_due(text, int, date, int, int) from public, anon;
grant execute on function private.pay_line_due(text, int, date, int, int) to authenticated;
revoke all on function private.save_pay_line(uuid, uuid, uuid, text, text, text, numeric, text, text, int, date, boolean, text),
  private.import_pay_lines(jsonb, boolean), private.set_pay_currency(text, text, numeric),
  private.set_payroll_item_qty(uuid, numeric), private.delete_payroll_run(uuid) from public, anon;
grant execute on function private.save_pay_line(uuid, uuid, uuid, text, text, text, numeric, text, text, int, date, boolean, text),
  private.import_pay_lines(jsonb, boolean), private.set_pay_currency(text, text, numeric),
  private.set_payroll_item_qty(uuid, numeric), private.delete_payroll_run(uuid) to authenticated;

create function public.save_pay_line(
  p_id uuid, p_center uuid, p_user uuid, p_payee_name text, p_section text, p_job text, p_amount numeric, p_currency text,
  p_frequency text, p_every int, p_start date, p_active boolean, p_note text
) returns jsonb
language sql volatile security invoker set search_path = ''
as $$ select private.save_pay_line(p_id, p_center, p_user, p_payee_name, p_section, p_job, p_amount, p_currency, p_frequency, p_every, p_start, p_active, p_note) $$;
create function public.import_pay_lines(p_rows jsonb, p_apply boolean) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.import_pay_lines(p_rows, p_apply) $$;
create function public.set_pay_currency(p_country text, p_currency text, p_usd_rate numeric) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.set_pay_currency(p_country, p_currency, p_usd_rate) $$;
create function public.set_payroll_item_qty(p_item uuid, p_qty numeric) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.set_payroll_item_qty(p_item, p_qty) $$;
create function public.delete_payroll_run(p_run uuid) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.delete_payroll_run(p_run) $$;
revoke all on function public.save_pay_line(uuid, uuid, uuid, text, text, text, numeric, text, text, int, date, boolean, text),
  public.import_pay_lines(jsonb, boolean), public.set_pay_currency(text, text, numeric),
  public.set_payroll_item_qty(uuid, numeric), public.delete_payroll_run(uuid) from public, anon;
grant execute on function public.save_pay_line(uuid, uuid, uuid, text, text, text, numeric, text, text, int, date, boolean, text),
  public.import_pay_lines(jsonb, boolean), public.set_pay_currency(text, text, numeric),
  public.set_payroll_item_qty(uuid, numeric), public.delete_payroll_run(uuid) to authenticated;
