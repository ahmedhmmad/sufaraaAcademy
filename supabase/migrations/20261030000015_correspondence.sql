-- المراسلات (D67): أرشيف المحاضر والتعاميم والخطط، والاحتياجات (طلبيات المراكز: وارد وصادر)، والمراسلات الداخلية بين مستخدمي النظام.
-- لا SMTP ولا جهة خارجية: كله داخل قاعدة البيانات. الكتابة والقراءة الحساسة عبر دوال security definer تتحقق من الصلاحية،
-- ولا وصول مباشر من العميل إلى جداول الرسائل. الملفات تُخزَّن على الخادم (مسار Next)، والجدول يحمل بياناتها الوصفية فقط.

-- ---------------------------------------------------------------- مساعدات الصلاحية
-- الإدارة التنفيذية: المدير والسكرتير العام والمشرف العام
create function private.is_mgmt() returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.current_user_active() and exists (
    select 1 from public.user_global_roles r where r.user_id = (select auth.uid()) and r.role in ('admin', 'secretary', 'general_supervisor'))
$$;
revoke all on function private.is_mgmt() from public, anon;
grant execute on function private.is_mgmt() to authenticated;

-- ---------------------------------------------------------------- الأرشيف: محاضر وتعاميم وخطط
create table public.archive_documents (
  id uuid primary key default gen_random_uuid(),
  category text not null check (category in ('minutes', 'circular', 'plan')),
  doc_year smallint not null,
  seq int not null,
  ref_number text not null,
  title text not null check (char_length(btrim(title)) between 2 and 200),
  doc_date date not null default current_date,
  summary text check (char_length(summary) <= 2000),
  tags text[] not null default '{}',
  audience text not null default 'supervisors' check (audience in ('management', 'supervisors', 'all_staff')),
  center_id uuid references public.centers (id),
  status text not null default 'active' check (status in ('active', 'archived')),
  file_key text not null unique,
  file_name text not null,
  file_size int not null check (file_size > 0),
  file_mime text not null,
  archived_at timestamptz,
  archived_by uuid,
  created_at timestamptz not null default now(),
  created_by uuid,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  version int not null default 1,
  unique (category, doc_year, seq)
);
create index archive_documents_list_idx on public.archive_documents (category, status, doc_date desc);
create trigger trg_stamp before insert or update on public.archive_documents for each row execute function private.stamp();
create trigger trg_audit after insert or update or delete on public.archive_documents for each row execute function private.audit_row();

create function private.can_read_document(p_audience text, p_center uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.current_user_active() and (
    private.is_mgmt()
    or (p_audience in ('supervisors', 'all_staff') and exists (
          select 1 from public.user_global_roles r where r.user_id = (select auth.uid()) and r.role in ('hifz_supervisor', 'courses_supervisor')))
    or (p_audience in ('supervisors', 'all_staff') and exists (
          select 1 from public.center_memberships m where m.user_id = (select auth.uid()) and m.active and m.role = 'center_supervisor'
            and (p_center is null or m.center_id = p_center)))
    or (p_audience = 'all_staff' and exists (
          select 1 from public.center_memberships m where m.user_id = (select auth.uid()) and m.active and (p_center is null or m.center_id = p_center)))
  )
$$;
revoke all on function private.can_read_document(text, uuid) from public, anon;
grant execute on function private.can_read_document(text, uuid) to authenticated;

alter table public.archive_documents enable row level security;
alter table public.archive_documents force row level security;
create policy archive_documents_select on public.archive_documents for select to authenticated using (private.can_read_document(audience, center_id));
revoke all on public.archive_documents from anon, authenticated;
grant select on public.archive_documents to authenticated;

-- من يرفع: المحاضر للمدير والسكرتير العام فقط؛ التعاميم والخطط لهما وللمشرف العام
create function private.can_manage_documents(p_category text) returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.current_user_active() and exists (
    select 1 from public.user_global_roles r where r.user_id = (select auth.uid())
      and r.role = any (case when p_category = 'minutes' then array['admin', 'secretary'] else array['admin', 'secretary', 'general_supervisor'] end))
$$;
revoke all on function private.can_manage_documents(text) from public, anon;
grant execute on function private.can_manage_documents(text) to authenticated;

create function public.can_manage_documents(p_category text) returns boolean
language sql stable security invoker set search_path = '' as $$ select private.can_manage_documents(p_category) $$;

create function private.create_document(
  p_category text, p_title text, p_doc_date date, p_summary text, p_tags text[], p_audience text, p_center uuid,
  p_file_key text, p_file_name text, p_file_size int, p_file_mime text
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  d public.archive_documents;
  v_year smallint;
  v_seq int;
  v_prefix text;
begin
  if p_category not in ('minutes', 'circular', 'plan') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('category')));
  end if;
  if not private.can_manage_documents(p_category) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'archive.manage'));
  end if;
  if p_center is not null and not exists (select 1 from public.centers where id = p_center) then perform private.raise_error('not_found'); end if;
  v_year := extract(year from coalesce(p_doc_date, current_date))::smallint;
  perform pg_advisory_xact_lock(hashtext('archive:' || p_category || ':' || v_year));
  select coalesce(max(seq), 0) + 1 into v_seq from public.archive_documents where category = p_category and doc_year = v_year;
  v_prefix := case p_category when 'minutes' then 'م' when 'circular' then 'ع' else 'خ' end;
  begin
    insert into public.archive_documents (category, doc_year, seq, ref_number, title, doc_date, summary, tags, audience, center_id, file_key, file_name, file_size, file_mime)
    values (p_category, v_year, v_seq, v_year || '-' || v_prefix || lpad(v_seq::text, 3, '0'), btrim(p_title), coalesce(p_doc_date, current_date),
            nullif(btrim(p_summary), ''), coalesce(p_tags, '{}'), coalesce(p_audience, 'supervisors'), p_center, p_file_key, p_file_name, p_file_size, p_file_mime)
    returning * into d;
  exception when check_violation or not_null_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('title', 'audience', 'file')));
  end;
  return to_jsonb(d);
end
$$;

create function private.set_document_status(p_id uuid, p_status text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare d public.archive_documents;
begin
  if p_status not in ('active', 'archived') then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('status'))); end if;
  select * into d from public.archive_documents where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.can_manage_documents(d.category) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'archive.manage')); end if;
  update public.archive_documents
     set status = p_status, archived_at = case when p_status = 'archived' then now() end, archived_by = case when p_status = 'archived' then (select auth.uid()) end
   where id = p_id returning * into d;
  return to_jsonb(d);
end
$$;

-- ---------------------------------------------------------------- الاحتياجات: طلبيات المراكز
create table public.requests (
  id uuid primary key default gen_random_uuid(),
  req_year smallint not null,
  seq int not null,
  number text not null unique,
  center_id uuid not null references public.centers (id),
  requester_id uuid not null,
  title text not null check (char_length(btrim(title)) between 2 and 200),
  justification text check (char_length(justification) <= 2000),
  needed_by date,
  priority text not null default 'normal' check (priority in ('normal', 'urgent')),
  status text not null default 'submitted' check (status in ('submitted', 'under_review', 'returned', 'approved', 'rejected', 'fulfilled')),
  decision_note text check (char_length(decision_note) <= 2000),
  decided_by uuid,
  decided_at timestamptz,
  estimated_total numeric(14, 2),
  approved_total numeric(14, 2),
  created_at timestamptz not null default now(),
  created_by uuid,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  version int not null default 1,
  unique (req_year, seq)
);
create index requests_center_idx on public.requests (center_id, status);
create index requests_status_idx on public.requests (status, created_at desc);
create trigger trg_stamp before insert or update on public.requests for each row execute function private.stamp();
create trigger trg_audit after insert or update or delete on public.requests for each row execute function private.audit_row();

create table public.request_items (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.requests (id) on delete cascade,
  position smallint not null,
  name text not null check (char_length(btrim(name)) between 2 and 200),
  quantity numeric(10, 2) not null check (quantity > 0),
  unit text check (char_length(unit) <= 40),
  unit_price numeric(12, 2) check (unit_price is null or unit_price >= 0),
  note text check (char_length(note) <= 500),
  approved_quantity numeric(10, 2) check (approved_quantity is null or approved_quantity >= 0),
  approved_unit_price numeric(12, 2) check (approved_unit_price is null or approved_unit_price >= 0),
  approved_note text check (char_length(approved_note) <= 500)
);
create index request_items_req_idx on public.request_items (request_id, position);
create trigger trg_audit after insert or update or delete on public.request_items for each row execute function private.audit_row();

create table public.request_events (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.requests (id) on delete cascade,
  actor_id uuid,
  action text not null check (action in ('submitted', 'edited', 'returned', 'resubmitted', 'approved', 'rejected', 'fulfilled')),
  note text check (char_length(note) <= 2000),
  created_at timestamptz not null default now()
);
create index request_events_req_idx on public.request_events (request_id, created_at);

create function private.can_see_request(p_center uuid, p_requester uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.current_user_active() and (
    private.is_mgmt()
    or p_requester = (select auth.uid())
    or exists (select 1 from public.center_memberships m where m.user_id = (select auth.uid()) and m.active and m.role = 'center_supervisor' and m.center_id = p_center))
$$;
revoke all on function private.can_see_request(uuid, uuid) from public, anon;
grant execute on function private.can_see_request(uuid, uuid) to authenticated;

alter table public.requests enable row level security;
alter table public.requests force row level security;
alter table public.request_items enable row level security;
alter table public.request_items force row level security;
alter table public.request_events enable row level security;
alter table public.request_events force row level security;
create policy requests_select on public.requests for select to authenticated using (private.can_see_request(center_id, requester_id));
create policy request_items_select on public.request_items for select to authenticated
  using (exists (select 1 from public.requests r where r.id = request_id));
create policy request_events_select on public.request_events for select to authenticated
  using (exists (select 1 from public.requests r where r.id = request_id));
revoke all on public.requests, public.request_items, public.request_events from anon, authenticated;
grant select on public.requests, public.request_items, public.request_events to authenticated;

-- بنود الطلبية من JSON: [{name, quantity, unit?, unit_price?, note?}]
create function private.insert_request_items(p_request uuid, p_items jsonb) returns numeric
language plpgsql security definer set search_path = ''
as $$
declare
  v_item jsonb;
  v_pos smallint := 0;
  v_total numeric(14, 2) := 0;
  v_has_price boolean := false;
begin
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) not between 1 and 40 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('items')));
  end if;
  for v_item in select * from jsonb_array_elements(p_items) loop
    v_pos := v_pos + 1;
    begin
      insert into public.request_items (request_id, position, name, quantity, unit, unit_price, note)
      values (p_request, v_pos, btrim(v_item ->> 'name'), (v_item ->> 'quantity')::numeric, nullif(btrim(v_item ->> 'unit'), ''),
              nullif(v_item ->> 'unit_price', '')::numeric, nullif(btrim(v_item ->> 'note'), ''));
    exception when check_violation or not_null_violation or invalid_text_representation then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('items'), 'row', v_pos));
    end;
    if nullif(v_item ->> 'unit_price', '') is not null then
      v_has_price := true;
      v_total := v_total + (v_item ->> 'quantity')::numeric * (v_item ->> 'unit_price')::numeric;
    end if;
  end loop;
  return case when v_has_price then v_total end;
end
$$;

create function private.create_request(p_center uuid, p_title text, p_justification text, p_needed_by date, p_priority text, p_items jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  r public.requests;
  v_actor uuid := (select auth.uid());
  v_year smallint := extract(year from current_date)::smallint;
  v_seq int;
  v_total numeric;
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  if not exists (select 1 from public.centers where id = p_center and active) then perform private.raise_error('not_found'); end if;
  if not (private.is_mgmt() or exists (select 1 from public.center_memberships m where m.user_id = v_actor and m.active and m.center_id = p_center)) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'requests.create'));
  end if;
  perform pg_advisory_xact_lock(hashtext('requests:' || v_year));
  select coalesce(max(seq), 0) + 1 into v_seq from public.requests where req_year = v_year;
  begin
    insert into public.requests (req_year, seq, number, center_id, requester_id, title, justification, needed_by, priority)
    values (v_year, v_seq, 'REQ-' || v_year || '-' || lpad(v_seq::text, 4, '0'), p_center, v_actor, btrim(p_title), nullif(btrim(p_justification), ''),
            p_needed_by, coalesce(p_priority, 'normal'))
    returning * into r;
  exception when check_violation or not_null_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('title', 'priority')));
  end;
  v_total := private.insert_request_items(r.id, p_items);
  update public.requests set estimated_total = v_total where id = r.id returning * into r;
  insert into public.request_events (request_id, actor_id, action) values (r.id, v_actor, 'submitted');
  return to_jsonb(r);
end
$$;

-- تعديل الإدارة للبنود المعتمدة (الكمية والسعر والملاحظة) قبل القرار؛ الأصل يبقى كما طلبه المركز
create function private.review_update_items(p_id uuid, p_items jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  r public.requests;
  v_item jsonb;
begin
  if not private.is_mgmt() then perform private.raise_error('forbidden', jsonb_build_object('permission', 'requests.review')); end if;
  select * into r from public.requests where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  if r.status not in ('submitted', 'under_review') then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'request_not_in_inbox')); end if;
  for v_item in select * from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) loop
    update public.request_items set
      approved_quantity = (v_item ->> 'approved_quantity')::numeric,
      approved_unit_price = nullif(v_item ->> 'approved_unit_price', '')::numeric,
      approved_note = nullif(btrim(v_item ->> 'approved_note'), '')
    where id = (v_item ->> 'id')::uuid and request_id = p_id;
  end loop;
  update public.requests set status = 'under_review' where id = p_id returning * into r;
  insert into public.request_events (request_id, actor_id, action) values (p_id, (select auth.uid()), 'edited');
  return to_jsonb(r);
end
$$;

create function private.decide_request(p_id uuid, p_decision text, p_note text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  r public.requests;
  v_total numeric(14, 2);
begin
  if not private.is_mgmt() then perform private.raise_error('forbidden', jsonb_build_object('permission', 'requests.review')); end if;
  if p_decision not in ('approved', 'rejected', 'returned') then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('decision'))); end if;
  if p_decision in ('rejected', 'returned') and char_length(btrim(coalesce(p_note, ''))) < 3 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('note')));
  end if;
  select * into r from public.requests where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  if r.status not in ('submitted', 'under_review') then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'request_not_in_inbox')); end if;
  if p_decision = 'approved' then
    update public.request_items set approved_quantity = quantity where request_id = p_id and approved_quantity is null;
    select case when bool_or(coalesce(approved_unit_price, unit_price) is not null)
                then sum(approved_quantity * coalesce(approved_unit_price, unit_price)) end into v_total
      from public.request_items where request_id = p_id;
  end if;
  update public.requests set status = p_decision, decision_note = nullif(btrim(p_note), ''), decided_by = (select auth.uid()), decided_at = now(),
         approved_total = case when p_decision = 'approved' then v_total end
   where id = p_id returning * into r;
  insert into public.request_events (request_id, actor_id, action, note) values (p_id, (select auth.uid()), p_decision, nullif(btrim(p_note), ''));
  return to_jsonb(r);
end
$$;

create function private.mark_request_fulfilled(p_id uuid, p_note text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare r public.requests;
begin
  if not private.is_mgmt() then perform private.raise_error('forbidden', jsonb_build_object('permission', 'requests.review')); end if;
  select * into r from public.requests where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  if r.status <> 'approved' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'request_not_approved')); end if;
  update public.requests set status = 'fulfilled' where id = p_id returning * into r;
  insert into public.request_events (request_id, actor_id, action, note) values (p_id, (select auth.uid()), 'fulfilled', nullif(btrim(p_note), ''));
  return to_jsonb(r);
end
$$;

-- إعادة التقديم بعد الإعادة للتعديل: للمقدِّم أو مشرف المركز
create function private.resubmit_request(p_id uuid, p_title text, p_justification text, p_needed_by date, p_items jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  r public.requests;
  v_total numeric;
begin
  select * into r from public.requests where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  if not (r.requester_id = (select auth.uid())
          or exists (select 1 from public.center_memberships m where m.user_id = (select auth.uid()) and m.active and m.role = 'center_supervisor' and m.center_id = r.center_id)) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'requests.create'));
  end if;
  if r.status <> 'returned' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'request_not_returned')); end if;
  delete from public.request_items where request_id = p_id;
  v_total := private.insert_request_items(p_id, p_items);
  update public.requests set status = 'submitted', title = btrim(p_title), justification = nullif(btrim(p_justification), ''), needed_by = p_needed_by,
         estimated_total = v_total, decision_note = null, decided_by = null, decided_at = null
   where id = p_id returning * into r;
  insert into public.request_events (request_id, actor_id, action) values (p_id, (select auth.uid()), 'resubmitted');
  return to_jsonb(r);
end
$$;

-- ---------------------------------------------------------------- المراسلات الداخلية
create table public.conversations (
  id uuid primary key default gen_random_uuid(),
  subject text check (char_length(subject) <= 200),
  created_by uuid not null,
  created_at timestamptz not null default now(),
  last_message_at timestamptz not null default now()
);
create table public.conversation_participants (
  conversation_id uuid not null references public.conversations (id) on delete cascade,
  user_id uuid not null,
  last_read_at timestamptz,
  primary key (conversation_id, user_id)
);
create index conversation_participants_user_idx on public.conversation_participants (user_id);
create table public.messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations (id) on delete cascade,
  sender_id uuid not null,
  body text not null check (char_length(btrim(body)) between 1 and 5000),
  created_at timestamptz not null default now()
);
create index messages_conv_idx on public.messages (conversation_id, created_at);
alter table public.conversations enable row level security;
alter table public.conversations force row level security;
alter table public.conversation_participants enable row level security;
alter table public.conversation_participants force row level security;
alter table public.messages enable row level security;
alter table public.messages force row level security;
revoke all on public.conversations, public.conversation_participants, public.messages from anon, authenticated;

-- من يحق لمستخدم أن يراسله: الإدارة العامة تراسل الجميع؛ والجميع يراسل الإدارة العامة ومشرف مركزه؛
-- مشرف المركز يراسل طاقم مركزه وطلابه وأولياء أمورهم؛ المعلم يراسل زملاءه في المركز وطلاب حلقاته وأولياء أمورهم؛
-- الطالب وولي الأمر يراسلان معلمي حلقاتهما (وحلقات أبنائهما).
create function private.messageable_users(p_actor uuid) returns table (user_id uuid)
language sql stable security definer set search_path = ''
as $$
  with my_centers as (
    select m.center_id, m.role from public.center_memberships m where m.user_id = p_actor and m.active
    union
    select s.home_center_id, 'student' from public.students s where s.profile_id = p_actor
    union
    select s.home_center_id, 'guardian' from public.guardian_students g join public.students s on s.id = g.student_id where g.guardian_id = p_actor
  ),
  is_global as (select exists (select 1 from public.user_global_roles r where r.user_id = p_actor) as v),
  i_supervise as (select center_id from my_centers where role = 'center_supervisor'),
  i_teach as (select ct.circle_id from public.circle_teachers ct where ct.user_id = p_actor and ct.valid_to is null)
  select p.id from public.profiles p
  where p.active and p.id <> p_actor and (
    (select v from is_global)
    or exists (select 1 from public.user_global_roles r where r.user_id = p.id)
    or exists (select 1 from public.center_memberships m join my_centers mc on mc.center_id = m.center_id where m.user_id = p.id and m.active and m.role = 'center_supervisor')
    or exists (select 1 from public.center_memberships m join i_supervise sv on sv.center_id = m.center_id where m.user_id = p.id and m.active)
    or exists (select 1 from public.students s join i_supervise sv on sv.center_id = s.home_center_id where s.profile_id = p.id)
    or exists (select 1 from public.guardian_students g join public.students s on s.id = g.student_id join i_supervise sv on sv.center_id = s.home_center_id where g.guardian_id = p.id)
    or exists (select 1 from public.center_memberships m join my_centers mc on mc.center_id = m.center_id and mc.role = 'teacher' where m.user_id = p.id and m.active and m.role in ('teacher', 'staff'))
    or exists (select 1 from public.enrollments e join i_teach t on t.circle_id = e.circle_id join public.students s on s.id = e.student_id where e.status = 'active' and s.profile_id = p.id)
    or exists (select 1 from public.enrollments e join i_teach t on t.circle_id = e.circle_id join public.guardian_students g on g.student_id = e.student_id where e.status = 'active' and g.guardian_id = p.id)
    or exists (select 1 from public.circle_teachers ct join public.enrollments e on e.circle_id = ct.circle_id and e.status = 'active' join public.students s on s.id = e.student_id
               where ct.user_id = p.id and ct.valid_to is null and s.profile_id = p_actor)
    or exists (select 1 from public.circle_teachers ct join public.enrollments e on e.circle_id = ct.circle_id and e.status = 'active' join public.guardian_students g on g.student_id = e.student_id
               where ct.user_id = p.id and ct.valid_to is null and g.guardian_id = p_actor)
  )
$$;
revoke all on function private.messageable_users(uuid) from public, anon, authenticated;

create function private.list_message_recipients(p_q text, p_limit int) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare v_actor uuid := (select auth.uid());
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  return coalesce((
    select jsonb_agg(x order by x ->> 'name') from (
      select jsonb_build_object('id', p.id, 'name', p.full_name,
        'hint', coalesce(
          (select string_agg(case r.role when 'admin' then 'مدير النظام' when 'general_supervisor' then 'المشرف العام' when 'secretary' then 'السكرتير العام'
                              when 'hifz_supervisor' then 'مشرف التحفيظ' when 'courses_supervisor' then 'مشرف الدورات' else r.role end, '، ')
             from public.user_global_roles r where r.user_id = p.id),
          (select string_agg(distinct case m.role when 'center_supervisor' then 'مشرف ' when 'teacher' then 'معلم ' else 'موظف ' end || c.name, '، ')
             from public.center_memberships m join public.centers c on c.id = m.center_id where m.user_id = p.id and m.active),
          case p.account_kind when 'student' then 'طالب' when 'guardian' then 'ولي أمر' else '' end)) as x
      from public.profiles p join private.messageable_users(v_actor) u on u.user_id = p.id
      where coalesce(btrim(p_q), '') = '' or p.full_name ilike '%' || btrim(p_q) || '%'
      order by p.full_name limit least(coalesce(p_limit, 20), 50)) t), '[]'::jsonb);
end
$$;

create function private.start_conversation(p_recipients uuid[], p_subject text, p_body text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  v_id uuid;
  v_r uuid;
  v_arr uuid[];
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  if p_recipients is null or cardinality(p_recipients) not between 1 and 100 or char_length(btrim(coalesce(p_body, ''))) < 1 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('recipients', 'body')));
  end if;
  if exists (select 1 from unnest(p_recipients) r where not exists (select 1 from private.messageable_users(v_actor) u where u.user_id = r)) then
    perform private.raise_error('forbidden', jsonb_build_object('reason', 'recipient_not_allowed'));
  end if;
  insert into public.conversations (subject, created_by) values (nullif(btrim(p_subject), ''), v_actor) returning id into v_id;
  insert into public.conversation_participants (conversation_id, user_id, last_read_at) values (v_id, v_actor, now());
  select array_agg(distinct x) into v_arr from unnest(p_recipients) x where x <> v_actor;
  foreach v_r in array coalesce(v_arr, '{}') loop
    insert into public.conversation_participants (conversation_id, user_id) values (v_id, v_r);
  end loop;
  insert into public.messages (conversation_id, sender_id, body) values (v_id, v_actor, btrim(p_body));
  return jsonb_build_object('id', v_id);
end
$$;

create function private.send_message(p_conversation uuid, p_body text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare v_actor uuid := (select auth.uid());
begin
  if not private.current_user_active() or not exists (select 1 from public.conversation_participants where conversation_id = p_conversation and user_id = v_actor) then
    perform private.raise_error('not_found');
  end if;
  if char_length(btrim(coalesce(p_body, ''))) < 1 then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('body'))); end if;
  insert into public.messages (conversation_id, sender_id, body) values (p_conversation, v_actor, btrim(p_body));
  update public.conversations set last_message_at = now() where id = p_conversation;
  update public.conversation_participants set last_read_at = now() where conversation_id = p_conversation and user_id = v_actor;
  return jsonb_build_object('ok', true);
end
$$;

create function private.list_conversations() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare v_actor uuid := (select auth.uid());
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  return coalesce((
    select jsonb_agg(row order by (row ->> 'last_message_at') desc) from (
      select jsonb_build_object(
        'id', c.id, 'subject', c.subject, 'last_message_at', c.last_message_at,
        'last_body', left(lm.body, 120), 'last_sender', (select full_name from public.profiles where id = lm.sender_id),
        'unread', (select count(*) from public.messages m2 where m2.conversation_id = c.id and m2.sender_id <> v_actor and (cp.last_read_at is null or m2.created_at > cp.last_read_at)),
        'participants', (select coalesce(jsonb_agg(p.full_name order by p.full_name), '[]') from public.conversation_participants x join public.profiles p on p.id = x.user_id
                         where x.conversation_id = c.id and x.user_id <> v_actor)) as row
      from public.conversation_participants cp
      join public.conversations c on c.id = cp.conversation_id
      join lateral (select m.body, m.sender_id from public.messages m where m.conversation_id = c.id order by m.created_at desc limit 1) lm on true
      where cp.user_id = v_actor) t), '[]'::jsonb);
end
$$;

create function private.get_conversation(p_conversation uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  c public.conversations;
begin
  if not private.current_user_active() or not exists (select 1 from public.conversation_participants where conversation_id = p_conversation and user_id = v_actor) then
    perform private.raise_error('not_found');
  end if;
  select * into c from public.conversations where id = p_conversation;
  update public.conversation_participants set last_read_at = now() where conversation_id = p_conversation and user_id = v_actor;
  return jsonb_build_object(
    'id', c.id, 'subject', c.subject,
    'participants', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.full_name) order by p.full_name), '[]')
                     from public.conversation_participants x join public.profiles p on p.id = x.user_id where x.conversation_id = c.id),
    'messages', (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'sender_id', m.sender_id, 'sender', p.full_name, 'body', m.body, 'created_at', m.created_at) order by m.created_at), '[]')
                 from public.messages m join public.profiles p on p.id = m.sender_id where m.conversation_id = c.id));
end
$$;

create function private.unread_message_count() returns int
language sql stable security definer set search_path = ''
as $$
  select count(*)::int from public.messages m
  join public.conversation_participants cp on cp.conversation_id = m.conversation_id and cp.user_id = (select auth.uid())
  where m.sender_id <> (select auth.uid()) and (cp.last_read_at is null or m.created_at > cp.last_read_at)
$$;

-- ---------------------------------------------------------------- الامتيازات والواجهات العامة
revoke all on function
  private.create_document(text, text, date, text, text[], text, uuid, text, text, int, text), private.set_document_status(uuid, text),
  private.insert_request_items(uuid, jsonb), private.create_request(uuid, text, text, date, text, jsonb), private.review_update_items(uuid, jsonb),
  private.decide_request(uuid, text, text), private.mark_request_fulfilled(uuid, text), private.resubmit_request(uuid, text, text, date, jsonb),
  private.list_message_recipients(text, int), private.start_conversation(uuid[], text, text), private.send_message(uuid, text),
  private.list_conversations(), private.get_conversation(uuid), private.unread_message_count()
  from public, anon;
grant execute on function
  private.create_document(text, text, date, text, text[], text, uuid, text, text, int, text), private.set_document_status(uuid, text),
  private.create_request(uuid, text, text, date, text, jsonb), private.review_update_items(uuid, jsonb),
  private.decide_request(uuid, text, text), private.mark_request_fulfilled(uuid, text), private.resubmit_request(uuid, text, text, date, jsonb),
  private.list_message_recipients(text, int), private.start_conversation(uuid[], text, text), private.send_message(uuid, text),
  private.list_conversations(), private.get_conversation(uuid), private.unread_message_count()
  to authenticated;

create function public.create_document(p_category text, p_title text, p_doc_date date, p_summary text, p_tags text[], p_audience text, p_center uuid,
  p_file_key text, p_file_name text, p_file_size int, p_file_mime text) returns jsonb
language sql volatile security invoker set search_path = ''
as $$ select private.create_document(p_category, p_title, p_doc_date, p_summary, p_tags, p_audience, p_center, p_file_key, p_file_name, p_file_size, p_file_mime) $$;
create function public.set_document_status(p_id uuid, p_status text) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.set_document_status(p_id, p_status) $$;
create function public.create_request(p_center uuid, p_title text, p_justification text default null, p_needed_by date default null, p_priority text default 'normal', p_items jsonb default null) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.create_request(p_center, p_title, p_justification, p_needed_by, p_priority, p_items) $$;
create function public.review_update_items(p_id uuid, p_items jsonb) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.review_update_items(p_id, p_items) $$;
create function public.decide_request(p_id uuid, p_decision text, p_note text default null) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.decide_request(p_id, p_decision, p_note) $$;
create function public.mark_request_fulfilled(p_id uuid, p_note text default null) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.mark_request_fulfilled(p_id, p_note) $$;
create function public.resubmit_request(p_id uuid, p_title text, p_justification text default null, p_needed_by date default null, p_items jsonb default null) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.resubmit_request(p_id, p_title, p_justification, p_needed_by, p_items) $$;
create function public.list_message_recipients(p_q text default null, p_limit int default 20) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.list_message_recipients(p_q, p_limit) $$;
create function public.start_conversation(p_recipients uuid[], p_subject text default null, p_body text default null) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.start_conversation(p_recipients, p_subject, p_body) $$;
create function public.send_message(p_conversation uuid, p_body text) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.send_message(p_conversation, p_body) $$;
create function public.list_conversations() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.list_conversations() $$;
create function public.get_conversation(p_conversation uuid) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.get_conversation(p_conversation) $$;
create function public.unread_message_count() returns int
language sql stable security invoker set search_path = '' as $$ select private.unread_message_count() $$;

revoke all on function
  public.can_manage_documents(text), public.create_document(text, text, date, text, text[], text, uuid, text, text, int, text), public.set_document_status(uuid, text),
  public.create_request(uuid, text, text, date, text, jsonb), public.review_update_items(uuid, jsonb), public.decide_request(uuid, text, text),
  public.mark_request_fulfilled(uuid, text), public.resubmit_request(uuid, text, text, date, jsonb), public.list_message_recipients(text, int),
  public.start_conversation(uuid[], text, text), public.send_message(uuid, text), public.list_conversations(), public.get_conversation(uuid), public.unread_message_count()
  from public, anon;
grant execute on function
  public.can_manage_documents(text), public.create_document(text, text, date, text, text[], text, uuid, text, text, int, text), public.set_document_status(uuid, text),
  public.create_request(uuid, text, text, date, text, jsonb), public.review_update_items(uuid, jsonb), public.decide_request(uuid, text, text),
  public.mark_request_fulfilled(uuid, text), public.resubmit_request(uuid, text, text, date, jsonb), public.list_message_recipients(text, int),
  public.start_conversation(uuid[], text, text), public.send_message(uuid, text), public.list_conversations(), public.get_conversation(uuid), public.unread_message_count()
  to authenticated;
