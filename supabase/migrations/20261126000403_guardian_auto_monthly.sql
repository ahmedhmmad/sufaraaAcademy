-- D185 (4) (بطلب المالك 2026-11-26):
-- (أ) ملخص الشهر لولي الأمر يُرسل تلقائياً: في الأيام الثلاثة الأولى من الشهر (بيوم مركز الطالب) يُدرج لكل طالب نشط له رقم
--     ولم يسحب موافقته، وله حضور أو عمل في الشهر الماضي، ملخصُ الشهر الماضي مرة واحدة (work_date = آخر يوم فيه)، عبر طابور D146/D157
--     ومؤقّته وSendWhats. بمفتاح «guardian_monthly_auto» في الإعدادات، مفعّل افتراضياً. وزر D157 باقٍ للإرسال اليدوي.
-- (ب) الرسالة اليومية تحمل «لم يحفظ / لم يراجع» (missed، 20261126000402)، فلا تُلغى رسالة الحاضر الذي لم يحفظ.

insert into public.app_settings (key, value) values ('guardian_monthly_auto', '{"enabled": true}') on conflict (key) do nothing;

-- الإدراج التلقائي بلا مستخدم: المعلم في الرسالة هو المعلم الرئيسي للحلقة إن وُجد
alter table public.guardian_wa_queue alter column requested_by drop not null;

create function private.guardian_monthly_auto_enabled() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select (value ->> 'enabled')::boolean from public.app_settings where key = 'guardian_monthly_auto'), true)
$$;

create function private.guardian_monthly_auto_settings() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('enabled', private.guardian_monthly_auto_enabled())
$$;

create function private.set_guardian_monthly_auto(p_enabled boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if not private.has_permission('settings.manage', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'settings.manage'));
  end if;
  if p_enabled is null then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('enabled')));
  end if;
  insert into public.app_settings (key, value, updated_at, updated_by)
  values ('guardian_monthly_auto', jsonb_build_object('enabled', p_enabled), now(), (select auth.uid()))
  on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = (select auth.uid());
  return private.guardian_monthly_auto_settings();
end
$$;

-- يُستدعى من الحجز في كل دورة للمؤقّت؛ لا يعمل إلا في الأيام 1–3 من الشهر، ولا يكرر طالباً لشهر واحد
create function private.guardian_monthly_auto_enqueue() returns int
language plpgsql security definer set search_path = '' as $$
declare
  v_n int;
begin
  if not private.guardian_monthly_auto_enabled() then return 0; end if;
  with e as (
    select distinct on (en.student_id) en.student_id, en.circle_id, c.center_id,
           (date_trunc('month', private.center_today(c.center_id)) - interval '1 day')::date as month_end,
           extract(day from private.center_today(c.center_id))::int as dom
      from public.enrollments en
      join public.circles c on c.id = en.circle_id and c.active
      join public.students s on s.id = en.student_id and s.status = 'active'
     where en.status = 'active'
     order by en.student_id, en.start_date
  )
  insert into public.guardian_wa_queue (student_id, circle_id, center_id, work_date, due_at, requested_by, kind)
  select e.student_id, e.circle_id, e.center_id, e.month_end, now(),
         (select ct.user_id from public.circle_teachers ct where ct.circle_id = e.circle_id and ct.valid_to is null
           order by (ct.kind = 'main') desc, ct.valid_from limit 1),
         'monthly'
    from e
   where e.dom <= 3
     and private.guardian_wa_phone(e.student_id) is not null
     and not private.guardian_wa_opted_out(e.student_id)
     and (exists (select 1 from public.student_attendance a where a.student_id = e.student_id
                    and a.work_date between date_trunc('month', e.month_end)::date and e.month_end)
          or exists (select 1 from public.student_work w where w.student_id = e.student_id and w.voided_at is null
                       and w.work_date between date_trunc('month', e.month_end)::date and e.month_end))
     and not exists (select 1 from public.guardian_wa_queue g where g.student_id = e.student_id and g.kind = 'monthly'
                       and (g.work_date = e.month_end or g.status in ('pending', 'sending')));
  get diagnostics v_n = row_count;
  return v_n;
end
$$;

revoke all on function private.guardian_monthly_auto_enabled(), private.guardian_monthly_auto_settings(),
  private.set_guardian_monthly_auto(boolean), private.guardian_monthly_auto_enqueue() from public, anon;
grant execute on function private.guardian_monthly_auto_enabled(), private.guardian_monthly_auto_settings(),
  private.set_guardian_monthly_auto(boolean) to authenticated;
grant execute on function private.guardian_monthly_auto_enqueue() to service_role;

create function public.guardian_monthly_auto_settings() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.guardian_monthly_auto_settings() $$;
create function public.set_guardian_monthly_auto(p_enabled boolean) returns jsonb
language sql security invoker set search_path = '' as $$ select private.set_guardian_monthly_auto(p_enabled) $$;
revoke all on function public.guardian_monthly_auto_settings(), public.set_guardian_monthly_auto(boolean) from public, anon;
grant execute on function public.guardian_monthly_auto_settings(), public.set_guardian_monthly_auto(boolean) to authenticated;

do $patch$
declare
  f record;
  r record;
  v_def text;
  v_n int;
begin
  create temp table d185g_patches (ord int, schema_name text, fn text, pat text, rep text, expected int) on commit drop;
  insert into d185g_patches values
    -- الحجز يدرج الشهري التلقائي أولاً (والإرسال كله يتبع مفتاح guardian_wa العام كما كان)
    (1, 'private', 'guardian_wa_claim',
        '  -- ما بقي «قيد الإرسال» أكثر من 10 دقائق',
        '  perform private.guardian_monthly_auto_enqueue();' || chr(10) || '  -- ما بقي «قيد الإرسال» أكثر من 10 دقائق', 1),
    -- الحاضر الذي «لم يحفظ» له رسالة: لا تُلغى إلا إن غاب، أو لا عمل ولا حضور له
    (2, 'private', 'guardian_wa_payload',
        '''attendance_note'', (select a.note from public.student_attendance a',
        '''missed'', coalesce((select to_jsonb(a.missed) from public.student_attendance a where a.student_id = q.student_id and a.circle_id = q.circle_id and a.work_date = q.work_date limit 1), ''[]''::jsonb),' || chr(10)
        || '    ''attendance_note'', (select a.note from public.student_attendance a', 1);

  for f in select distinct schema_name, fn from d185g_patches loop
    select pg_get_functiondef(p.oid) into v_def
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where p.proname = f.fn and n.nspname = f.schema_name;
    if v_def is null then raise exception 'D185: الدالة %.% غير موجودة', f.schema_name, f.fn; end if;
    for r in select * from d185g_patches where schema_name = f.schema_name and fn = f.fn order by ord loop
      v_n := (length(v_def) - length(replace(v_def, r.pat, ''))) / length(r.pat);
      if v_n <> r.expected then
        raise exception 'D185: %.% فيها % موضعاً للنمط % والمتوقع %', f.schema_name, f.fn, v_n, r.ord, r.expected;
      end if;
      v_def := replace(v_def, r.pat, r.rep);
    end loop;
    execute v_def;
  end loop;
end
$patch$;
