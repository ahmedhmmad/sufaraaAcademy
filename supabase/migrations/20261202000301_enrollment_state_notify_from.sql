-- D243 (قرار المالك 2026-12-02): لا إشعارات لتغيّر حالة التسجيل هذا الشهر؛ تبدأ من الشهر القادم (2027-01-01).
-- تغيير الحالة يدوياً وتلقائياً يعمل الآن كما هو، ويُسجَّل في السجل. وما تغيّر قبل البدء لا يُرسَل لاحقاً
-- (يُعلَّم «مُبلَّغاً» بلا إشعار) حتى لا يصل سيل من إشعارات ديسمبر في أول يناير.

create table private.enrollment_state_settings (
  id boolean primary key default true check (id),
  notify_from date not null
);
insert into private.enrollment_state_settings (notify_from) values ('2027-01-01');
revoke all on private.enrollment_state_settings from public, anon, authenticated;

create function private.enrollment_state_notify_on(p_center uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select coalesce((select private.center_today(p_center) >= s.notify_from from private.enrollment_state_settings s), true)
$$;
revoke all on function private.enrollment_state_notify_on(uuid) from public, anon, authenticated;

-- التغيير اليدوي: يُبلَّغ فوراً من تاريخ البدء فقط
do $patch$
declare
  v_def text;
  v_old text := 'if p_source = ''manual'' then' || E'\n' || '    select p.full_name';
begin
  v_def := pg_get_functiondef('private.apply_enrollment_state(uuid, text, text, date, text, text, jsonb)'::regprocedure);
  if (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 then
    raise exception 'D243: موضع إشعار التغيير اليدوي غير متوقع';
  end if;
  execute replace(v_def, v_old,
    'if p_source = ''manual'' and private.enrollment_state_notify_on(e.center_id) then' || E'\n' || '    select p.full_name');
end
$patch$;

-- الإشعار اليومي: قبل تاريخ البدء يُعلَّم المُعلَّق «مُبلَّغاً» دون إشعار
create or replace function private.enrollment_state_digest() returns int
language plpgsql security definer set search_path = ''
as $$
declare
  r record;
  v_user uuid;
  n int := 0;
begin
  for r in
    select l.circle_id, c.name as circle_name, c.center_id, count(*)::int as cnt,
           string_agg(p.full_name || ': ' || l.from_state || ' ← ' || l.to_state, E'\n' order by l.changed_at, l.id) as body,
           array_agg(l.id) as ids
      from public.enrollment_state_log l
      join public.circles c on c.id = l.circle_id
      join public.students s on s.id = l.student_id
      join public.profiles p on p.id = s.profile_id
     where l.notified_at is null
     group by l.circle_id, c.name, c.center_id
  loop
    if private.enrollment_state_notify_on(r.center_id) then
      for v_user in select private.enrollment_state_recipients(r.circle_id, true) loop
        perform private.notify(v_user, 'enrollment_state',
          'حالات التسجيل في ' || r.circle_name || ' (' || r.cnt || ')', left(r.body, 2000),
          '/circles/' || r.circle_id, 'circle', r.circle_id);
      end loop;
      n := n + 1;
    end if;
    update public.enrollment_state_log set notified_at = now() where id = any (r.ids);
  end loop;
  return n;
end
$$;
revoke all on function private.enrollment_state_digest() from public, anon, authenticated;
