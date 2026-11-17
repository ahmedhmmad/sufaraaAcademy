-- D117: مدة الدورة ومكافأتها في الكتالوج (بطلب المالك 2026-11-17)، والتاريخ المتوقع للانتهاء يُحسب تلقائياً من
-- البداية + مدة الدورة، ويبقى قابلاً للتعديل (يُحسب فقط حين يكون فارغاً، أو حين تتغير البداية ولم يُعدَّل يدوياً).
-- المكافأة لحساب رواتب المعلمين لاحقاً: مبلغ إجمالي، وقد تُدفع على دفعات (كل N أشهر) بحد أقصى من الأشهر.
alter table public.programs
  add column duration_months int check (duration_months between 1 and 60),
  add column weekly_hours numeric(4, 1) check (weekly_hours > 0 and weekly_hours <= 60),
  add column total_hours numeric(6, 1) check (total_hours > 0 and total_hours <= 2000),
  add column reward_amount numeric(10, 2) check (reward_amount >= 0),
  add column reward_currency text not null default 'USD' check (reward_currency ~ '^[A-Z]{3}$'),
  add column reward_installment numeric(10, 2) check (reward_installment >= 0),
  add column reward_every_months int check (reward_every_months between 1 and 24),
  add column reward_max_months int check (reward_max_months between 1 and 60),
  add column terms_note text check (char_length(terms_note) <= 500);

-- الكتالوج كما أعطاه المالك (C01: «3 لقاءات بمعدل ساعة = 12 ساعة» تُفهم 3 ساعات أسبوعياً لشهر؛ C08 بلا شروط بعد)
update public.programs set duration_months = 1, weekly_hours = 3, total_hours = 12, reward_amount = 100, reward_every_months = null, reward_max_months = null,
  terms_note = '3 لقاءات بمعدل ساعة لكل لقاء (12 ساعة). المكافأة عند انتهاء الدورة.' where code = 'C01';
update public.programs set duration_months = 3, weekly_hours = 3, total_hours = 36, reward_amount = 100,
  terms_note = 'المواعيد الأسبوعية متاحة طوال الأسبوع بما فيها الجمعة والسبت، مع مراعاة فارق التوقيت في الدورات الإلكترونية. المكافأة عند انتهاء الدورة.' where code = 'C02';
update public.programs set duration_months = 3, weekly_hours = 3, total_hours = 36, reward_amount = 100, terms_note = 'المكافأة عند انتهاء الدورة.' where code = 'C03';
update public.programs set duration_months = 4, weekly_hours = 3, total_hours = 48, reward_amount = 200, reward_installment = 100, reward_every_months = 3, reward_max_months = 6,
  terms_note = '100$ كل 3 أشهر بحد أقصى 6 أشهر مدة الدورة.' where code = 'C04';
update public.programs set duration_months = 6, weekly_hours = 3, total_hours = 60, reward_amount = 300, reward_installment = 100, reward_every_months = 3, reward_max_months = 9,
  terms_note = '100$ كل 3 أشهر بحد أقصى 9 أشهر مدة الدورة.' where code = 'C05';
update public.programs set duration_months = 6, weekly_hours = 3, total_hours = 60, reward_amount = 300, reward_installment = 100, reward_every_months = 3, reward_max_months = 9,
  terms_note = '100$ كل 3 أشهر بحد أقصى 9 أشهر.' where code = 'C06';
update public.programs set duration_months = null, reward_amount = 100, terms_note = 'المدة مفتوحة غالباً. يحصل الطالب على 100$ عند الانتهاء.' where code = 'C07';

-- ---------------------------------------------------------------- التاريخ المتوقع للانتهاء
create function private.course_expected_end(p_program uuid, p_start date) returns date
language sql stable security definer set search_path = ''
as $$
  select case when p_start is null then null else (p_start + make_interval(months => p.duration_months))::date end
  from public.programs p where p.id = p_program and p.duration_months is not null
$$;

-- ملف الحلقة: يُحسب حين تكون النهاية فارغة، أو حين تتغير البداية وكانت النهاية هي المحسوبة من البداية القديمة
create function private.circle_auto_end() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare v_old date;
begin
  if new.type <> 'course' or new.program_id is null or new.start_date is null then return new; end if;
  if tg_op = 'UPDATE' then v_old := private.course_expected_end(old.program_id, old.start_date); end if;
  if new.plan_end_date is null or (tg_op = 'UPDATE' and new.start_date is distinct from old.start_date and old.plan_end_date is not distinct from v_old) then
    new.plan_end_date := private.course_expected_end(new.program_id, new.start_date);
  end if;
  return new;
end
$$;
create trigger trg_circle_auto_end before insert or update of start_date, program_id, plan_end_date on public.circles
  for each row execute function private.circle_auto_end();

create function private.course_auto_end() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_program uuid := (select program_id from public.circles where id = new.circle_id);
  v_old date;
begin
  if new.start_date is null or v_program is null then return new; end if;
  if tg_op = 'UPDATE' then v_old := private.course_expected_end(v_program, old.start_date); end if;
  if new.end_date is null or (tg_op = 'UPDATE' and new.start_date is distinct from old.start_date and old.end_date is not distinct from v_old) then
    new.end_date := private.course_expected_end(v_program, new.start_date);
  end if;
  return new;
end
$$;
create trigger trg_course_auto_end before insert or update of start_date, end_date on public.courses
  for each row execute function private.course_auto_end();
revoke all on function private.circle_auto_end(), private.course_auto_end() from public, anon, authenticated;
revoke all on function private.course_expected_end(uuid, date) from public, anon;
grant execute on function private.course_expected_end(uuid, date) to authenticated;

-- الدورات القائمة: تُحسب النهاية الفارغة من البداية المسجَّلة
update public.circles c set plan_end_date = private.course_expected_end(c.program_id, c.start_date)
 where c.type = 'course' and c.plan_end_date is null and c.start_date is not null;
update public.courses k set end_date = private.course_expected_end(c.program_id, k.start_date)
  from public.circles c where c.id = k.circle_id and k.end_date is null and k.start_date is not null;

-- ---------------------------------------------------------------- تعديل شروط الدورة من الكتالوج
create function private.set_program_terms(
  p_id uuid, p_duration_months int, p_weekly_hours numeric, p_total_hours numeric, p_reward_amount numeric,
  p_reward_currency text, p_reward_installment numeric, p_reward_every_months int, p_reward_max_months int, p_terms_note text
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare g public.programs;
begin
  select * into g from public.programs where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.has_permission('circles.manage', null, g.type) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'circles.manage'));
  end if;
  begin
    update public.programs set duration_months = p_duration_months, weekly_hours = p_weekly_hours, total_hours = p_total_hours,
      reward_amount = p_reward_amount, reward_currency = coalesce(nullif(upper(btrim(p_reward_currency)), ''), 'USD'), reward_installment = p_reward_installment,
      reward_every_months = p_reward_every_months, reward_max_months = p_reward_max_months, terms_note = nullif(btrim(p_terms_note), '')
     where id = p_id returning * into g;
  exception when check_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('terms')));
  end;
  return to_jsonb(g);
end
$$;
create function public.set_program_terms(
  p_id uuid, p_duration_months int, p_weekly_hours numeric, p_total_hours numeric, p_reward_amount numeric,
  p_reward_currency text, p_reward_installment numeric, p_reward_every_months int, p_reward_max_months int, p_terms_note text
) returns jsonb
language sql volatile security invoker set search_path = ''
as $$ select private.set_program_terms(p_id, p_duration_months, p_weekly_hours, p_total_hours, p_reward_amount, p_reward_currency, p_reward_installment, p_reward_every_months, p_reward_max_months, p_terms_note) $$;
revoke all on function private.set_program_terms(uuid, int, numeric, numeric, numeric, text, numeric, int, int, text),
  public.set_program_terms(uuid, int, numeric, numeric, numeric, text, numeric, int, int, text) from public, anon;
grant execute on function private.set_program_terms(uuid, int, numeric, numeric, numeric, text, numeric, int, int, text),
  public.set_program_terms(uuid, int, numeric, numeric, numeric, text, numeric, int, int, text) to authenticated;
