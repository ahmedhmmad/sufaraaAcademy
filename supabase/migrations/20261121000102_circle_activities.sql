-- D141 (spec/55): أنشطة الحلقة وفعالياتها. المعلم يُعِدّ الفعالية (تكريم، مسابقة، رحلة…) ويرسلها، ومشرف المركز وحده يعتمدها
-- بعد إشعار، ثم بعد موعدها يقرّ المعلم بالتنفيذ ويؤكده المشرف، فتدخل قسم «الأنشطة والفعاليات» في تقرير الحلقة الشهري.
-- الصور والاحتياجات (التكلفة نصاً) وشهادة التكريم اختيارية. التقرير المعتمد يحفظ لقطة من فعاليات شهره فلا يتغير (D75).

create table public.circle_activities (
  id uuid primary key default gen_random_uuid(),
  circle_id uuid not null references public.circles (id),
  center_id uuid not null references public.centers (id),
  kind text not null check (kind in ('honor', 'competition', 'trip', 'lecture', 'open_day', 'other')),
  title text not null check (char_length(btrim(title)) between 2 and 120),
  details text check (char_length(details) <= 1000),
  date date not null,
  time_from time,
  time_to time,
  place text check (char_length(place) <= 120),
  needs text check (char_length(needs) <= 500),
  status text not null default 'draft'
    check (status in ('draft', 'submitted', 'approved', 'returned', 'rejected', 'done_teacher', 'done', 'not_done', 'cancelled')),
  submitted_at timestamptz,
  decided_by uuid references public.profiles (id),
  decided_at timestamptz,
  decision_note text check (char_length(decision_note) <= 500),
  teacher_done_by uuid references public.profiles (id),
  teacher_done_at timestamptz,
  teacher_report text check (char_length(teacher_report) <= 1000),
  attendees int check (attendees between 0 and 10000),
  supervisor_done_by uuid references public.profiles (id),
  supervisor_done_at timestamptz,
  close_reason text check (char_length(close_reason) <= 500),
  created_at timestamptz not null default now(),
  created_by uuid,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  version int not null default 1,
  check (time_to is null or time_from is null or time_to > time_from)
);
create index circle_activities_circle_idx on public.circle_activities (circle_id, date desc);
create index circle_activities_center_status_idx on public.circle_activities (center_id, status);
create trigger trg_stamp before insert or update on public.circle_activities for each row execute function private.stamp();
create trigger trg_audit after insert or update or delete on public.circle_activities for each row execute function private.audit_row();

create table public.activity_honorees (
  activity_id uuid not null references public.circle_activities (id) on delete cascade,
  student_id uuid not null references public.students (id),
  reason text not null check (char_length(btrim(reason)) between 2 and 200),
  primary key (activity_id, student_id)
);
create trigger trg_audit after insert or update or delete on public.activity_honorees for each row execute function private.audit_row();

create table public.activity_photos (
  id uuid primary key default gen_random_uuid(),
  activity_id uuid not null references public.circle_activities (id) on delete cascade,
  file_key text not null unique,
  file_name text not null check (char_length(file_name) between 1 and 200),
  file_size int not null check (file_size > 0),
  file_mime text not null check (file_mime in ('image/jpeg', 'image/png', 'image/webp')),
  uploaded_by uuid,
  created_at timestamptz not null default now()
);
create index activity_photos_idx on public.activity_photos (activity_id, created_at);
create trigger trg_audit after insert or update or delete on public.activity_photos for each row execute function private.audit_row();

-- لقطة فعاليات الشهر في التقرير المعتمد
alter table public.monthly_reports add column activities jsonb;

-- ---------------------------------------------------------------- الصلاحية
create function private.activity_can_read(a public.circle_activities) returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.has_circle_perm('activities.read', a.circle_id) or private.has_circle_perm('activities.propose', a.circle_id)
      or private.has_permission('activities.approve', a.center_id)
$$;

alter table public.circle_activities enable row level security;
alter table public.circle_activities force row level security;
create policy circle_activities_select on public.circle_activities for select to authenticated using (private.activity_can_read(circle_activities));
alter table public.activity_honorees enable row level security;
alter table public.activity_honorees force row level security;
create policy activity_honorees_select on public.activity_honorees for select to authenticated
  using (exists (select 1 from public.circle_activities a where a.id = activity_id));
alter table public.activity_photos enable row level security;
alter table public.activity_photos force row level security;
create policy activity_photos_select on public.activity_photos for select to authenticated
  using (exists (select 1 from public.circle_activities a where a.id = activity_id));
revoke all on public.circle_activities, public.activity_honorees, public.activity_photos from anon, authenticated;
grant select on public.circle_activities, public.activity_honorees, public.activity_photos to authenticated;

-- ---------------------------------------------------------------- العرض
create function private.activity_kind_ar(k text) returns text
language sql immutable set search_path = ''
as $$ select case k when 'honor' then 'حفل تكريم' when 'competition' then 'مسابقة' when 'trip' then 'رحلة' when 'lecture' then 'محاضرة أو درس'
                    when 'open_day' then 'يوم مفتوح' else 'نشاط' end $$;

create function private.activity_json(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  a public.circle_activities;
  v_propose boolean;
  v_approve boolean;
  v_today date;
begin
  select * into a from public.circle_activities where id = p_id;
  if not found or not private.activity_can_read(a) then perform private.raise_error('not_found'); end if;
  v_propose := private.has_circle_perm('activities.propose', a.circle_id);
  v_approve := private.has_permission('activities.approve', a.center_id);
  v_today := private.center_today(a.center_id);
  return to_jsonb(a) || jsonb_build_object(
    'kind_ar', private.activity_kind_ar(a.kind),
    'circle', (select jsonb_build_object('id', c.id, 'name', c.name, 'type', c.type) from public.circles c where c.id = a.circle_id),
    'center', (select ce.name from public.centers ce where ce.id = a.center_id),
    'created_by_name', (select full_name from public.profiles where id = a.created_by),
    'decided_by_name', (select full_name from public.profiles where id = a.decided_by),
    'teacher_done_by_name', (select full_name from public.profiles where id = a.teacher_done_by),
    'supervisor_done_by_name', (select full_name from public.profiles where id = a.supervisor_done_by),
    'honorees', coalesce((select jsonb_agg(jsonb_build_object('student_id', h.student_id, 'name', p.full_name, 'reason', h.reason,
                   'photo_consent', exists (select 1 from public.consents k where k.subject_id = p.id and k.type = 'photos' and k.withdrawn_at is null))
                   order by p.full_name)
                 from public.activity_honorees h join public.students s on s.id = h.student_id join public.profiles p on p.id = s.profile_id
                 where h.activity_id = a.id), '[]'),
    'photos', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'file_name', f.file_name) order by f.created_at)
                 from public.activity_photos f where f.activity_id = a.id), '[]'),
    'has_supervisor', exists (select 1 from public.center_memberships m join public.profiles p on p.id = m.user_id
                               where m.center_id = a.center_id and m.role = 'center_supervisor' and m.active and p.active),
    'can', jsonb_build_object(
      'edit', v_propose and a.status in ('draft', 'returned'),
      'submit', v_propose and a.status in ('draft', 'returned'),
      'decide', v_approve and a.status = 'submitted' and a.created_by is distinct from (select auth.uid()),
      'cancel', (v_propose or v_approve) and a.status in ('draft', 'submitted', 'approved', 'returned'),
      'report_done', v_propose and a.status = 'approved' and v_today >= a.date,
      'confirm_done', v_approve and a.status = 'done_teacher',
      'not_done', (v_propose or v_approve) and a.status in ('approved', 'done_teacher') and v_today >= a.date,
      'honorees', v_propose and a.status in ('draft', 'returned', 'approved', 'done_teacher'),
      'photos', (v_propose or v_approve) and a.status in ('approved', 'done_teacher', 'done')
    )
  );
end
$$;

create function private.get_activity(p_id uuid) returns jsonb
language sql stable security definer set search_path = '' as $$ select private.activity_json(p_id) $$;

-- قائمة فعاليات حلقة، أو ما ينتظر إجراء المستخدم (p_circle = null)
create function private.list_activities(p_circle uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'kind', a.kind, 'kind_ar', private.activity_kind_ar(a.kind), 'title', a.title,
           'date', a.date, 'time_from', a.time_from, 'status', a.status, 'circle', c.name, 'circle_id', c.id, 'center', ce.name,
           'honorees', (select count(*) from public.activity_honorees h where h.activity_id = a.id))
           order by a.date desc, a.created_at desc), '[]')
  from public.circle_activities a
  join public.circles c on c.id = a.circle_id
  join public.centers ce on ce.id = a.center_id
  where private.activity_can_read(a)
    and (case when p_circle is not null then a.circle_id = p_circle
              -- بانتظار إجرائي: المشرف يعتمد ما أعدّه غيره ويؤكد التنفيذ، والمعلم يعدّل المُعادة ويقرّ بما مرّ موعده
              else (private.has_permission('activities.approve', a.center_id)
                    and ((a.status = 'submitted' and a.created_by is distinct from (select auth.uid())) or a.status = 'done_teacher'))
                or (private.has_circle_perm('activities.propose', a.circle_id)
                    and (a.status = 'returned' or (a.status = 'approved' and private.center_today(a.center_id) >= a.date))) end)
$$;

-- ---------------------------------------------------------------- الكتابة
create function private.activity_lock(p_id uuid, p_expected int) returns public.circle_activities
language plpgsql security definer set search_path = ''
as $$
declare a public.circle_activities;
begin
  select * into a from public.circle_activities where id = p_id for update;
  if not found or not private.activity_can_read(a) then perform private.raise_error('not_found'); end if;
  perform private.check_version(p_expected, a.version);
  return a;
end
$$;

create function private.activity_bad_state(a public.circle_activities, p_allowed text[]) returns void
language plpgsql immutable set search_path = ''
as $$
begin
  if not (a.status = any (p_allowed)) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'activity_state', 'status', a.status));
  end if;
end
$$;

create function private.save_activity(p_id uuid, p_circle uuid, p_kind text, p_title text, p_details text, p_date date,
                                      p_time_from time, p_time_to time, p_place text, p_needs text, p_expected int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  a public.circle_activities;
  c public.circles;
begin
  if p_id is null then
    select * into c from public.circles where id = p_circle;
    if not found then perform private.raise_error('not_found'); end if;
    if not private.has_circle_perm('activities.propose', c.id) then
      perform private.raise_error('forbidden', jsonb_build_object('permission', 'activities.propose'));
    end if;
    if p_date < private.center_today(c.center_id) then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('date'), 'reason', 'activity_date_past'));
    end if;
    begin
      insert into public.circle_activities (circle_id, center_id, kind, title, details, date, time_from, time_to, place, needs)
      values (c.id, c.center_id, p_kind, btrim(p_title), nullif(btrim(p_details), ''), p_date, p_time_from, p_time_to,
              nullif(btrim(p_place), ''), nullif(btrim(p_needs), ''))
      returning * into a;
    exception when check_violation or not_null_violation then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('activity')));
    end;
  else
    a := private.activity_lock(p_id, p_expected);
    if not private.has_circle_perm('activities.propose', a.circle_id) then
      perform private.raise_error('forbidden', jsonb_build_object('permission', 'activities.propose'));
    end if;
    perform private.activity_bad_state(a, array['draft', 'returned']);
    if p_date < private.center_today(a.center_id) then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('date'), 'reason', 'activity_date_past'));
    end if;
    begin
      update public.circle_activities set kind = p_kind, title = btrim(p_title), details = nullif(btrim(p_details), ''), date = p_date,
             time_from = p_time_from, time_to = p_time_to, place = nullif(btrim(p_place), ''), needs = nullif(btrim(p_needs), '')
       where id = a.id;
    exception when check_violation or not_null_violation then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('activity')));
    end;
  end if;
  return private.activity_json(a.id);
end
$$;

create function private.set_activity_honorees(p_id uuid, p_honorees jsonb, p_expected int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  a public.circle_activities;
  h jsonb;
begin
  a := private.activity_lock(p_id, p_expected);
  if not private.has_circle_perm('activities.propose', a.circle_id) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'activities.propose'));
  end if;
  perform private.activity_bad_state(a, array['draft', 'returned', 'approved', 'done_teacher']);
  if jsonb_typeof(coalesce(p_honorees, '[]')) <> 'array' or jsonb_array_length(coalesce(p_honorees, '[]')) > 100 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('honorees')));
  end if;
  delete from public.activity_honorees where activity_id = a.id;
  for h in select * from jsonb_array_elements(coalesce(p_honorees, '[]')) loop
    if not exists (select 1 from public.enrollments e where e.circle_id = a.circle_id and e.student_id = (h ->> 'student_id')::uuid and e.status = 'active') then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('honorees'), 'reason', 'honoree_not_in_circle'));
    end if;
    begin
      insert into public.activity_honorees (activity_id, student_id, reason) values (a.id, (h ->> 'student_id')::uuid, btrim(h ->> 'reason'));
    exception when check_violation or not_null_violation or unique_violation then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('honorees')));
    end;
  end loop;
  update public.circle_activities set version = version where id = a.id; -- يرفع الإصدار (stamp)
  return private.activity_json(a.id);
end
$$;

create function private.submit_activity(p_id uuid, p_expected int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  a public.circle_activities;
  v_circle text;
begin
  a := private.activity_lock(p_id, p_expected);
  if not private.has_circle_perm('activities.propose', a.circle_id) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'activities.propose'));
  end if;
  perform private.activity_bad_state(a, array['draft', 'returned']);
  if a.date < private.center_today(a.center_id) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('date'), 'reason', 'activity_date_past'));
  end if;
  select name into v_circle from public.circles where id = a.circle_id;
  if private.has_permission('activities.approve', a.center_id) then
    -- أعدّها المشرف نفسه: تُعتمد عند الإرسال (لا يعتمد غيره ما أعدّه هو)، ويبقى أثرها في التدقيق
    update public.circle_activities set status = 'approved', submitted_at = now(), decided_by = (select auth.uid()), decided_at = now(),
           decision_note = 'اعتُمدت عند الإرسال (أعدّها مشرف المركز)' where id = a.id;
  else
    update public.circle_activities set status = 'submitted', submitted_at = now(), decided_by = null, decided_at = null where id = a.id;
    perform private.notify_permitted('activities.approve', a.center_id, null, 'activity_submitted',
      'فعالية بانتظار اعتمادك: ' || left(a.title, 120), private.activity_kind_ar(a.kind) || ' · ' || coalesce(v_circle, '') || ' · ' || to_char(a.date, 'YYYY/MM/DD'),
      '/activities/' || a.id, 'circle_activity', a.id);
  end if;
  return private.activity_json(a.id);
end
$$;

create function private.decide_activity(p_id uuid, p_decision text, p_note text, p_expected int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare a public.circle_activities;
begin
  a := private.activity_lock(p_id, p_expected);
  if not private.has_permission('activities.approve', a.center_id) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'activities.approve'));
  end if;
  if a.created_by = (select auth.uid()) then perform private.raise_error('forbidden', jsonb_build_object('reason', 'self_approval')); end if;
  perform private.activity_bad_state(a, array['submitted']);
  if p_decision not in ('approve', 'return', 'reject') or (p_decision <> 'approve' and nullif(btrim(p_note), '') is null) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('note'), 'reason', 'activity_note_required'));
  end if;
  update public.circle_activities
     set status = case p_decision when 'approve' then 'approved' when 'return' then 'returned' else 'rejected' end,
         decided_by = (select auth.uid()), decided_at = now(), decision_note = nullif(btrim(p_note), '')
   where id = a.id;
  if a.created_by is not null then
    perform private.notify(a.created_by, 'activity_decided',
      case p_decision when 'approve' then 'اعتُمدت الفعالية: ' when 'return' then 'أُعيدت الفعالية للتعديل: ' else 'رُفضت الفعالية: ' end || left(a.title, 120),
      nullif(btrim(p_note), ''), '/activities/' || a.id, 'circle_activity', a.id);
  end if;
  return private.activity_json(a.id);
end
$$;

create function private.cancel_activity(p_id uuid, p_reason text, p_expected int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare a public.circle_activities;
begin
  a := private.activity_lock(p_id, p_expected);
  if not (private.has_circle_perm('activities.propose', a.circle_id) or private.has_permission('activities.approve', a.center_id)) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'activities.propose'));
  end if;
  perform private.activity_bad_state(a, array['draft', 'submitted', 'approved', 'returned']);
  if a.status <> 'draft' and nullif(btrim(p_reason), '') is null then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('reason'), 'reason', 'activity_note_required'));
  end if;
  update public.circle_activities set status = 'cancelled', close_reason = nullif(btrim(p_reason), '') where id = a.id;
  return private.activity_json(a.id);
end
$$;

create function private.report_activity_done(p_id uuid, p_report text, p_attendees int, p_expected int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare a public.circle_activities;
begin
  a := private.activity_lock(p_id, p_expected);
  if not private.has_circle_perm('activities.propose', a.circle_id) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'activities.propose'));
  end if;
  perform private.activity_bad_state(a, array['approved']);
  if private.center_today(a.center_id) < a.date then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'activity_not_yet'));
  end if;
  begin
    update public.circle_activities set status = 'done_teacher', teacher_done_by = (select auth.uid()), teacher_done_at = now(),
           teacher_report = nullif(btrim(p_report), ''), attendees = p_attendees
     where id = a.id;
  exception when check_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('report')));
  end;
  perform private.notify_permitted('activities.approve', a.center_id, null, 'activity_done_reported',
    'أقرّ المعلم بتنفيذ الفعالية: ' || left(a.title, 120), 'أكّد التنفيذ لتدخل تقرير الحلقة', '/activities/' || a.id, 'circle_activity', a.id);
  return private.activity_json(a.id);
end
$$;

create function private.confirm_activity_done(p_id uuid, p_expected int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare a public.circle_activities;
begin
  a := private.activity_lock(p_id, p_expected);
  if not private.has_permission('activities.approve', a.center_id) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'activities.approve'));
  end if;
  perform private.activity_bad_state(a, array['done_teacher']);
  update public.circle_activities set status = 'done', supervisor_done_by = (select auth.uid()), supervisor_done_at = now() where id = a.id;
  if a.teacher_done_by is distinct from (select auth.uid()) and a.teacher_done_by is not null then
    perform private.notify(a.teacher_done_by, 'activity_done', 'أكّد المشرف تنفيذ الفعالية: ' || left(a.title, 120), null, '/activities/' || a.id, 'circle_activity', a.id);
  end if;
  return private.activity_json(a.id);
end
$$;

create function private.mark_activity_not_done(p_id uuid, p_reason text, p_expected int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare a public.circle_activities;
begin
  a := private.activity_lock(p_id, p_expected);
  if not (private.has_circle_perm('activities.propose', a.circle_id) or private.has_permission('activities.approve', a.center_id)) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'activities.propose'));
  end if;
  perform private.activity_bad_state(a, array['approved', 'done_teacher']);
  if private.center_today(a.center_id) < a.date then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'activity_not_yet'));
  end if;
  if nullif(btrim(p_reason), '') is null then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('reason'), 'reason', 'activity_note_required'));
  end if;
  update public.circle_activities set status = 'not_done', close_reason = btrim(p_reason) where id = a.id;
  return private.activity_json(a.id);
end
$$;

-- ---------------------------------------------------------------- الصور (اختيارية؛ الملف على قرص الخادم كالمرفقات)
create function private.can_attach_activity_photo(p_id uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from public.circle_activities a where a.id = p_id and a.status in ('approved', 'done_teacher', 'done')
                 and (private.has_circle_perm('activities.propose', a.circle_id) or private.has_permission('activities.approve', a.center_id)))
$$;

create function private.add_activity_photo(p_id uuid, p_file_key text, p_file_name text, p_file_size int, p_file_mime text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare f public.activity_photos;
begin
  perform 1 from public.circle_activities where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.can_attach_activity_photo(p_id) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'activities.propose')); end if;
  if (select count(*) from public.activity_photos where activity_id = p_id) >= 5 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('file'), 'reason', 'too_many_photos'));
  end if;
  begin
    insert into public.activity_photos (activity_id, file_key, file_name, file_size, file_mime, uploaded_by)
    values (p_id, p_file_key, p_file_name, p_file_size, p_file_mime, (select auth.uid())) returning * into f;
  exception when check_violation or not_null_violation or unique_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('file')));
  end;
  return jsonb_build_object('id', f.id, 'file_name', f.file_name);
end
$$;

create function private.delete_activity_photo(p_photo uuid) returns text
language plpgsql security definer set search_path = ''
as $$
declare f public.activity_photos;
begin
  select * into f from public.activity_photos where id = p_photo;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.can_attach_activity_photo(f.activity_id) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'activities.propose')); end if;
  delete from public.activity_photos where id = p_photo;
  return f.file_key;
end
$$;

-- ---------------------------------------------------------------- تقرير الحلقة الشهري
create function private.activities_of_month(p_circle uuid, p_period date) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'date', a.date, 'kind', a.kind, 'kind_ar', private.activity_kind_ar(a.kind),
           'title', a.title, 'status', a.status, 'attendees', a.attendees, 'teacher_report', a.teacher_report, 'reason', a.close_reason,
           'honorees', coalesce((select jsonb_agg(jsonb_build_object('name', p.full_name, 'reason', h.reason) order by p.full_name)
                                   from public.activity_honorees h join public.students s on s.id = h.student_id
                                   join public.profiles p on p.id = s.profile_id where h.activity_id = a.id), '[]'))
           order by a.date, a.created_at), '[]')
  from public.circle_activities a
  where a.circle_id = p_circle and a.status in ('done', 'not_done')
    and a.date >= date_trunc('month', p_period)::date and a.date < (date_trunc('month', p_period) + interval '1 month')::date
$$;

-- للمخرجات: لقطة التقرير المعتمد إن وُجد، وإلا فعاليات الشهر الآن. الصلاحية كقراءة الحلقة أو تصدير تقريرها
create function private.circle_month_activities(p_circle uuid, p_period date) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  c public.circles;
  v_snap jsonb;
begin
  select * into c from public.circles where id = p_circle;
  if not found then perform private.raise_error('not_found'); end if;
  if not (private.has_circle_perm('activities.read', c.id) or private.has_circle_perm('activities.propose', c.id)
          or private.has_permission('activities.approve', c.center_id) or private.has_circle_perm('reports.export', c.id)) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'activities.read'));
  end if;
  select r.activities into v_snap from public.monthly_reports r
   where r.circle_id = c.id and r.period = date_trunc('month', p_period)::date and r.status = 'approved';
  return coalesce(v_snap, private.activities_of_month(c.id, p_period));
end
$$;

create function private.monthly_report_snapshot_activities() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.status = 'approved' and old.status is distinct from 'approved' then
    new.activities := private.activities_of_month(new.circle_id, new.period);
  end if;
  return new;
end
$$;
create trigger trg_snapshot_activities before update of status on public.monthly_reports
  for each row execute function private.monthly_report_snapshot_activities();

-- ---------------------------------------------------------------- التذكير: يوم بعد الفعالية بلا إقرار
create function private.activity_reminder_tick() returns int
language plpgsql security definer set search_path = ''
as $$
declare
  a public.circle_activities;
  n int := 0;
  v_user uuid;
begin
  for a in select * from public.circle_activities x
            where x.status = 'approved' and x.date < private.center_today(x.center_id) loop
    for v_user in select ct.user_id from public.circle_teachers ct where ct.circle_id = a.circle_id and ct.valid_to is null loop
      if not exists (select 1 from public.notifications nn where nn.user_id = v_user and nn.kind = 'activity_reminder' and nn.entity_id = a.id) then
        perform private.notify(v_user, 'activity_reminder', 'أقِرّ بتنفيذ الفعالية: ' || left(a.title, 120),
          'مرّ موعدها في ' || to_char(a.date, 'YYYY/MM/DD') || '؛ أقِرّ بتنفيذها أو سجّل أنها لم تُنفَّذ', '/activities/' || a.id, 'circle_activity', a.id);
        n := n + 1;
      end if;
    end loop;
  end loop;
  return n;
end
$$;
revoke all on function private.activity_reminder_tick(), private.monthly_report_snapshot_activities() from public, anon, authenticated;
select cron.schedule('activity-done-reminders', '17 6 * * *', 'select private.activity_reminder_tick()');

-- ---------------------------------------------------------------- الصلاحيات والواجهات العامة
revoke all on function private.activity_can_read(public.circle_activities), private.activity_kind_ar(text), private.activity_json(uuid),
  private.get_activity(uuid), private.list_activities(uuid), private.activity_lock(uuid, int),
  private.activity_bad_state(public.circle_activities, text[]),
  private.save_activity(uuid, uuid, text, text, text, date, time, time, text, text, int), private.set_activity_honorees(uuid, jsonb, int),
  private.submit_activity(uuid, int), private.decide_activity(uuid, text, text, int), private.cancel_activity(uuid, text, int),
  private.report_activity_done(uuid, text, int, int), private.confirm_activity_done(uuid, int), private.mark_activity_not_done(uuid, text, int),
  private.can_attach_activity_photo(uuid), private.add_activity_photo(uuid, text, text, int, text), private.delete_activity_photo(uuid),
  private.activities_of_month(uuid, date), private.circle_month_activities(uuid, date) from public, anon;
grant execute on function private.activity_can_read(public.circle_activities), private.activity_kind_ar(text), private.activity_json(uuid),
  private.get_activity(uuid), private.list_activities(uuid), private.activity_lock(uuid, int),
  private.activity_bad_state(public.circle_activities, text[]),
  private.save_activity(uuid, uuid, text, text, text, date, time, time, text, text, int), private.set_activity_honorees(uuid, jsonb, int),
  private.submit_activity(uuid, int), private.decide_activity(uuid, text, text, int), private.cancel_activity(uuid, text, int),
  private.report_activity_done(uuid, text, int, int), private.confirm_activity_done(uuid, int), private.mark_activity_not_done(uuid, text, int),
  private.can_attach_activity_photo(uuid), private.add_activity_photo(uuid, text, text, int, text), private.delete_activity_photo(uuid),
  private.activities_of_month(uuid, date), private.circle_month_activities(uuid, date) to authenticated;

create function public.get_activity(p_id uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.get_activity(p_id) $$;
create function public.list_activities(p_circle uuid default null) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.list_activities(p_circle) $$;
create function public.save_activity(p_id uuid, p_circle uuid, p_kind text, p_title text, p_details text, p_date date,
                                     p_time_from time default null, p_time_to time default null, p_place text default null,
                                     p_needs text default null, p_expected int default null) returns jsonb
language sql volatile security invoker set search_path = ''
as $$ select private.save_activity(p_id, p_circle, p_kind, p_title, p_details, p_date, p_time_from, p_time_to, p_place, p_needs, p_expected) $$;
create function public.set_activity_honorees(p_id uuid, p_honorees jsonb, p_expected int) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.set_activity_honorees(p_id, p_honorees, p_expected) $$;
create function public.submit_activity(p_id uuid, p_expected int) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.submit_activity(p_id, p_expected) $$;
create function public.decide_activity(p_id uuid, p_decision text, p_note text, p_expected int) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.decide_activity(p_id, p_decision, p_note, p_expected) $$;
create function public.cancel_activity(p_id uuid, p_reason text, p_expected int) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.cancel_activity(p_id, p_reason, p_expected) $$;
create function public.report_activity_done(p_id uuid, p_report text, p_attendees int, p_expected int) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.report_activity_done(p_id, p_report, p_attendees, p_expected) $$;
create function public.confirm_activity_done(p_id uuid, p_expected int) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.confirm_activity_done(p_id, p_expected) $$;
create function public.mark_activity_not_done(p_id uuid, p_reason text, p_expected int) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.mark_activity_not_done(p_id, p_reason, p_expected) $$;
create function public.can_attach_activity_photo(p_id uuid) returns boolean
language sql stable security invoker set search_path = '' as $$ select private.can_attach_activity_photo(p_id) $$;
create function public.add_activity_photo(p_id uuid, p_file_key text, p_file_name text, p_file_size int, p_file_mime text) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.add_activity_photo(p_id, p_file_key, p_file_name, p_file_size, p_file_mime) $$;
create function public.delete_activity_photo(p_photo uuid) returns text
language sql volatile security invoker set search_path = '' as $$ select private.delete_activity_photo(p_photo) $$;
create function public.circle_month_activities(p_circle uuid, p_period date) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.circle_month_activities(p_circle, p_period) $$;

revoke all on function public.get_activity(uuid), public.list_activities(uuid),
  public.save_activity(uuid, uuid, text, text, text, date, time, time, text, text, int), public.set_activity_honorees(uuid, jsonb, int),
  public.submit_activity(uuid, int), public.decide_activity(uuid, text, text, int), public.cancel_activity(uuid, text, int),
  public.report_activity_done(uuid, text, int, int), public.confirm_activity_done(uuid, int), public.mark_activity_not_done(uuid, text, int),
  public.can_attach_activity_photo(uuid), public.add_activity_photo(uuid, text, text, int, text), public.delete_activity_photo(uuid),
  public.circle_month_activities(uuid, date) from public, anon;
grant execute on function public.get_activity(uuid), public.list_activities(uuid),
  public.save_activity(uuid, uuid, text, text, text, date, time, time, text, text, int), public.set_activity_honorees(uuid, jsonb, int),
  public.submit_activity(uuid, int), public.decide_activity(uuid, text, text, int), public.cancel_activity(uuid, text, int),
  public.report_activity_done(uuid, text, int, int), public.confirm_activity_done(uuid, int), public.mark_activity_not_done(uuid, text, int),
  public.can_attach_activity_photo(uuid), public.add_activity_photo(uuid, text, text, int, text), public.delete_activity_photo(uuid),
  public.circle_month_activities(uuid, date) to authenticated;

-- ---------------------------------------------------------------- «بانتظار إجرائي» (D98): يُضاف إليه ما ينتظر من الفعاليات
create or replace function private.my_pending_actions() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare v_actor uuid := (select auth.uid());
begin
  if not private.current_user_active() then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(x order by x ->> 'since') from (
    -- مسارات الاعتماد (الطلبيات، نتائج الدورات، ...)
    select jsonb_build_object('kind', 'approval', 'type', a ->> 'entity_type', 'title', coalesce(a -> 'entity' ->> 'kind', 'طلب') || ' ' || coalesce(a -> 'entity' ->> 'number', '') || ': ' || coalesce(a -> 'entity' ->> 'title', ''),
                              'detail', 'الخطوة: ' || coalesce(a ->> 'step_name', '') || coalesce(' · ' || (a -> 'entity' ->> 'center'), '') || case when (a ->> 'escalated')::boolean then ' · مُصعَّد' else '' end,
                              'link', coalesce(a -> 'entity' ->> 'link', '/requests'), 'since', a ->> 'since') as x
      from jsonb_array_elements(private.my_pending_approvals(null)) a
    union all
    -- اختبارات بانتظار اعتماد الإنشاء أو اعتماد النتائج
    select jsonb_build_object('kind', 'exam', 'type', e.status, 'title', e.title,
                              'detail', case e.status when 'pending_approval' then 'اختبار بانتظار اعتماد إنشائه' else 'نتائج مرصودة بانتظار الاعتماد' end || ' · ' || c.name,
                              'link', '/exams/' || e.id, 'since', e.updated_at)
      from public.exams e join public.centers c on c.id = e.center_id
     where e.status in ('pending_approval', 'scored') and private.has_permission('exams.approve', e.center_id, private.exam_qualifier(e.kind))
    union all
    -- طلبات الشهادات (D93)
    select jsonb_build_object('kind', 'certificate', 'type', 'certificate', 'title', coalesce(ce.template_snapshot ->> 'title', 'شهادة') || ' · ' || p.full_name,
                              'detail', 'طلب شهادة بانتظار الموافقة · ' || c.name, 'link', '/certificates', 'since', ce.created_at)
      from public.certificates ce join public.centers c on c.id = ce.center_id join public.students s on s.id = ce.student_id join public.profiles p on p.id = s.profile_id
     where ce.status = 'pending_signatures' and private.has_permission('certificates.approve', ce.center_id)
    union all
    -- المصروفات والمكافآت
    select jsonb_build_object('kind', 'expense', 'type', 'expense', 'title', x.title, 'detail', 'مصروف بانتظار الموافقة · ' || x.amount || ' ' || x.currency,
                              'link', '/finance', 'since', x.created_at)
      from public.expenses x where x.status = 'pending' and private.has_permission('expenses.approve', null)
    union all
    select jsonb_build_object('kind', 'reward', 'type', 'student_reward', 'title', r.reason, 'detail', 'مكافأة بانتظار الموافقة · ' || r.amount || ' ' || r.currency,
                              'link', '/finance', 'since', r.created_at)
      from public.student_rewards r where r.status = 'proposed' and private.has_permission('rewards.approve', null)
    union all
    -- التقارير الشهرية المسودة (اعتمادها لمن يدير حلقات المركز)
    select jsonb_build_object('kind', 'monthly_report', 'type', 'monthly_report', 'title', 'التقرير الشهري: ' || ci.name,
                              'detail', to_char(m.period, 'YYYY-MM') || ' · ' || c.name, 'link', '/reports/monthly/' || m.id, 'since', m.updated_at)
      from public.monthly_reports m join public.circles ci on ci.id = m.circle_id join public.centers c on c.id = m.center_id
     where m.status = 'draft' and m.teacher_id is distinct from v_actor and private.has_permission('circles.manage', m.center_id)
    union all
    -- طلبات نقل الطلاب من المعلمين (D130): لمشرف المركز ومن يملك إدارة التسجيل فيه
    select jsonb_build_object('kind', 'transfer', 'type', 'transfer', 'title', 'طلب نقل: ' || p.full_name,
                              'detail', fc.name || ' ← ' || tc.name || ' · ' || coalesce(rq.full_name, ''), 'link', '/students/' || t.student_id || '?tab=info', 'since', t.requested_at)
      from public.transfer_requests t join public.students s on s.id = t.student_id join public.profiles p on p.id = s.profile_id
      join public.circles fc on fc.id = t.from_circle_id join public.circles tc on tc.id = t.to_circle_id
      left join public.profiles rq on rq.id = t.requested_by
     where t.status = 'pending' and t.requested_by is distinct from v_actor and private.has_permission('enrollments.manage', t.center_id)
    union all
    -- فعاليات الحلقة (D141): المشرف يعتمد ما أعدّه غيره ويؤكد التنفيذ، والمعلم يعدّل المُعادة ويقرّ بما مرّ موعده
    select jsonb_build_object('kind', 'activity', 'type', a.status, 'title', private.activity_kind_ar(a.kind) || ': ' || a.title,
                              'detail', case a.status when 'submitted' then 'بانتظار اعتمادك' when 'done_teacher' then 'أقرّ المعلم بالتنفيذ، أكّده'
                                                      when 'returned' then 'أُعيدت للتعديل' else 'مرّ موعدها: أقِرّ بتنفيذها' end
                                        || ' · ' || ci.name || ' · ' || to_char(a.date, 'YYYY/MM/DD'),
                              'link', '/activities/' || a.id, 'since', a.updated_at)
      from public.circle_activities a join public.circles ci on ci.id = a.circle_id
     where (private.has_permission('activities.approve', a.center_id)
            and ((a.status = 'submitted' and a.created_by is distinct from v_actor) or a.status = 'done_teacher'))
        or (private.has_circle_perm('activities.propose', a.circle_id)
            and (a.status = 'returned' or (a.status = 'approved' and private.center_today(a.center_id) >= a.date)))
  ) t), '[]'::jsonb);
end
$$;
