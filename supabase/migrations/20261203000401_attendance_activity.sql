-- D246 (spec/102، قرارات المالك 2026-12-03): «نشاط» خيار ثالث في الحضور.
-- النشاط حضور (status = present) مع نصه في student_attendance.activity، فيدخل نسب الحضور دون تعديل الاستعلامات (ق-1)
-- ولا يُحتسب في الصفحات المتوقَّعة لمؤشر الإنجاز (ق-2). ونشاط الحلقة في circle_day_activities (منفصل عن فعاليات D141):
-- المختارون حاضرون بنشاط، والباقون غائبون (ق-3)، والمتوقف إجازةً والمنقطع يُتخطَّيان (D244).
-- الدوال تُعدَّل من تعريفها الحالي بعدد مواضع متحقَّق منه (نمط D171/D185).

alter table public.student_attendance
  add column activity text check (activity is null or char_length(btrim(activity)) between 1 and 500),
  add constraint student_attendance_activity_present check (activity is null or status = 'present');

-- النشاط يُسقط «لم يحفظ/لم يراجع» (لا حفظ فيه أصلاً)، وغير الحاضر لا نشاط له
create function private.student_attendance_activity_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.status <> 'present' then
    new.activity := null;
  elsif new.activity is not null then
    new.activity := btrim(new.activity);
    new.missed := '{}';
  end if;
  return new;
end
$$;
create trigger student_attendance_activity_guard
  before insert or update on public.student_attendance
  for each row execute function private.student_attendance_activity_guard();
revoke all on function private.student_attendance_activity_guard() from public, anon, authenticated;

-- ---------------------------------------------------------------- نشاط الحلقة لليوم
create table public.circle_day_activities (
  id uuid primary key default gen_random_uuid(),
  circle_id uuid not null references public.circles (id) on delete cascade,
  center_id uuid not null references public.centers (id),
  work_date date not null,
  text text not null check (char_length(btrim(text)) between 1 and 500),
  created_at timestamptz not null default now(),
  created_by uuid,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  version int not null default 1,
  unique (circle_id, work_date)
);
create trigger trg_stamp before insert or update on public.circle_day_activities for each row execute function private.stamp();
create trigger trg_audit after insert or update or delete on public.circle_day_activities for each row execute function private.audit_row();
alter table public.circle_day_activities enable row level security;
alter table public.circle_day_activities force row level security;
create policy circle_day_activities_select on public.circle_day_activities for select to authenticated
  using (private.has_circle_perm('circles.read', circle_id));
grant select on public.circle_day_activities to authenticated;

-- المختارون حاضرون بنشاط، والباقون من المسجّلين في التاريخ غائبون؛ والتحقق كله (الصلاحية، الجدول، اليوم المغلق،
-- حضور المعلم) في record_student_attendance نفسها. وp_students فارغة تعني «لا أحد شهده» فيُرفض.
create function private.record_circle_activity(p_circle uuid, p_work_date date, p_text text, p_students uuid[], p_client_op_id uuid default null)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
  v_date date;
  v_items jsonb;
  v_res jsonb;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_circle_perm('attendance.write', p_circle);
  if nullif(btrim(coalesce(p_text, '')), '') is null or char_length(btrim(p_text)) > 500 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('text')));
  end if;
  if p_students is null or cardinality(p_students) = 0 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('students')));
  end if;
  v_date := coalesce(p_work_date, private.center_today(c.center_id));

  select jsonb_agg(case when e.student_id = any(p_students)
                        then jsonb_build_object('student_id', e.student_id, 'status', 'present', 'activity', btrim(p_text))
                        else jsonb_build_object('student_id', e.student_id, 'status', 'absent') end)
    into v_items
    from public.enrollments e
   where e.circle_id = p_circle and e.start_date <= v_date and (e.end_date is null or e.end_date >= v_date)
     and not coalesce(e.status = 'active' and (e.attendance_state = 'lapsed' or e.pause_reason is not distinct from 'temporary')
              and v_date >= coalesce(e.state_since, e.start_date), false);
  if v_items is null then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('students')));
  end if;

  v_res := private.record_student_attendance(p_circle, v_date, v_items, p_client_op_id);

  insert into public.circle_day_activities (circle_id, center_id, work_date, text)
  values (p_circle, c.center_id, v_date, btrim(p_text))
  on conflict (circle_id, work_date) do update set text = excluded.text;
  return jsonb_build_object('attendance', v_res, 'text', btrim(p_text));
end
$$;

-- حذف نشاط الحلقة: يُحذف من رأس اليوم، ومن كان نشاطه هو يبقى حاضراً بلا نشاط
create function private.delete_circle_activity(p_circle uuid, p_work_date date) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  a public.circle_day_activities;
begin
  perform private.require_circle_perm('attendance.write', p_circle);
  delete from public.circle_day_activities where circle_id = p_circle and work_date = p_work_date returning * into a;
  if not found then perform private.raise_error('not_found'); end if;
  update public.student_attendance set activity = null
   where circle_id = p_circle and work_date = p_work_date and activity = a.text;
  return jsonb_build_object('deleted', true);
end
$$;

create function public.record_circle_activity(p_circle uuid, p_text text, p_students uuid[], p_work_date date default null, p_client_op_id uuid default null)
returns jsonb language sql security invoker set search_path = ''
as $$ select private.record_circle_activity(p_circle, p_work_date, p_text, p_students, p_client_op_id) $$;
create function public.delete_circle_activity(p_circle uuid, p_work_date date) returns jsonb
language sql security invoker set search_path = ''
as $$ select private.delete_circle_activity(p_circle, p_work_date) $$;
revoke all on function private.record_circle_activity(uuid, date, text, uuid[], uuid), private.delete_circle_activity(uuid, date),
  public.record_circle_activity(uuid, text, uuid[], date, uuid), public.delete_circle_activity(uuid, date) from public, anon;
grant execute on function private.record_circle_activity(uuid, date, text, uuid[], uuid), private.delete_circle_activity(uuid, date),
  public.record_circle_activity(uuid, text, uuid[], date, uuid), public.delete_circle_activity(uuid, date) to authenticated;

-- ---------------------------------------------------------------- تعديل الدوال القائمة
do $patch$
declare
  f record;
  r record;
  v_def text;
  v_n int;
begin
  create temp table d246_patches (ord int, schema_name text, fn text, pat text, rep text, expected int) on commit drop;
  insert into d246_patches values
    -- العنصر يقبل "activity" اختيارياً: بدونه يبقى المحفوظ (التطبيق القديم)، والحارس يُسقطه لغير الحاضر
    (1, 'private', 'record_student_attendance',
        'missed = case when it ? ''missed'' then private.missed_kinds(it -> ''missed'') else missed end,',
        'missed = case when it ? ''missed'' then private.missed_kinds(it -> ''missed'') else missed end, activity = case when it ? ''activity'' then nullif(btrim(it ->> ''activity''), '''') else activity end,', 1),
    (2, 'private', 'record_student_attendance',
        'work_date, status, note, missed, entered_by, client_op_id)',
        'work_date, status, note, missed, activity, entered_by, client_op_id)', 1),
    (3, 'private', 'record_student_attendance',
        'coalesce(private.missed_kinds(it -> ''missed''), ''{}''), v_actor, p_client_op_id)',
        'coalesce(private.missed_kinds(it -> ''missed''), ''{}''), nullif(btrim(it ->> ''activity''), ''''), v_actor, p_client_op_id)', 1),
    (4, 'private', 'record_student_attendance',
        '''version'', r.version, ''missed'', r.missed)',
        '''version'', r.version, ''missed'', r.missed, ''activity'', r.activity)', 1),
    (5, 'private', 'list_circle_day',
        '''version'', sa.version, ''missed'', sa.missed)',
        '''version'', sa.version, ''missed'', sa.missed, ''activity'', sa.activity)', 1),
    (6, 'private', 'teacher_offline_snapshot',
        '''version'', sa.version, ''missed'', sa.missed))',
        '''version'', sa.version, ''missed'', sa.missed, ''activity'', sa.activity))', 1),
    -- ق-2: يوم نشاط الطالب لا يُحتسب في الصفحات المتوقَّعة
    (7, 'private', 'circle_achievement',
        'v_expected := c.plan_pages_per_day * v_sessions * v_enrolled;',
        'v_expected := c.plan_pages_per_day * greatest(0, v_sessions * v_enrolled - (select count(*) from public.student_attendance xa where xa.circle_id = c.id and xa.activity is not null and xa.work_date between v_from and v_today));', 1),
    -- رسالة ولي الأمر اليومية: نص النشاط
    (10, 'private', 'guardian_wa_payload',
        '''missed'', coalesce((select to_jsonb(a.missed) from public.student_attendance a',
        '''activity'', (select a.activity from public.student_attendance a where a.student_id = q.student_id and a.circle_id = q.circle_id and a.work_date = q.work_date limit 1),' || E'\n'
        || '    ''missed'', coalesce((select to_jsonb(a.missed) from public.student_attendance a', 1),
    -- المزامنة دون اتصال: نوع عملية لنشاط الحلقة (تطبيق 1.4.2)
    (8, 'private', 'sync_dispatch',
        '    when ''enrollment_state.set'' then',
        '    when ''circle_activity.record'' then' || E'\n'
        || '      return private.record_circle_activity((p ->> ''p_circle'')::uuid, (p ->> ''p_work_date'')::date, p ->> ''p_text'','
        || ' array(select jsonb_array_elements_text(p -> ''p_students''))::uuid[], (p ->> ''p_client_op_id'')::uuid);' || E'\n'
        || '    when ''enrollment_state.set'' then', 1),
    (9, 'private', 'sync_op_scope',
        '    elsif p_type = ''enrollment_state.set'' then',
        '    elsif p_type = ''circle_activity.record'' then' || E'\n'
        || '      circle_id := (p ->> ''p_circle'')::uuid; work_date := (p ->> ''p_work_date'')::date;' || E'\n'
        || '    elsif p_type = ''enrollment_state.set'' then', 1);

  for f in select distinct schema_name, fn from d246_patches loop
    select pg_get_functiondef(p.oid) into v_def
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where p.proname = f.fn and n.nspname = f.schema_name;
    if v_def is null then raise exception 'D246: الدالة %.% غير موجودة', f.schema_name, f.fn; end if;
    for r in select * from d246_patches where schema_name = f.schema_name and fn = f.fn order by ord loop
      v_n := (length(v_def) - length(replace(v_def, r.pat, ''))) / length(r.pat);
      if v_n <> r.expected then
        raise exception 'D246: %.% فيها % موضعاً للنمط % والمتوقع %', f.schema_name, f.fn, v_n, r.ord, r.expected;
      end if;
      v_def := replace(v_def, r.pat, r.rep);
    end loop;
    execute v_def;
  end loop;
end
$patch$;
