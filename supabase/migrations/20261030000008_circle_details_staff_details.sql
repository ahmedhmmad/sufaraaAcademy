-- تفاصيل الحلقة/الدورة (D58): طريقة الانعقاد (وجاهي/أونلاين/مدمج) والمكان والمنهج والفئة وموعد الانعقاد والمشرف.
-- وبيانات المعلم الشخصية والمهنية (من نموذج الدورات): الهوية والحالة الاجتماعية والإقامة والمؤهل والإجازات والمحفوظ والمكافأة.

alter table public.circles
  add column delivery_mode text not null default 'in_person' check (delivery_mode in ('in_person', 'online', 'hybrid')),
  add column meeting_link text check (char_length(meeting_link) <= 500),
  add column location text check (char_length(location) <= 300),
  add column age_group text check (char_length(age_group) <= 200),
  add column curriculum text check (char_length(curriculum) <= 300),
  add column schedule_note text check (char_length(schedule_note) <= 300),
  add column supervisor_name text check (char_length(supervisor_name) <= 200);

create table public.staff_details (
  user_id uuid primary key references public.profiles (id),
  national_id text check (char_length(national_id) <= 30),
  marital_status text check (char_length(marital_status) <= 40),
  residence text check (char_length(residence) <= 200),
  qualification text check (char_length(qualification) <= 300),
  ijaza text check (char_length(ijaza) <= 1000),
  memorized text check (char_length(memorized) <= 100),
  is_muthbit boolean,
  monthly_reward text check (char_length(monthly_reward) <= 200),
  created_at timestamptz not null default now(),
  created_by uuid,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  version int not null default 1
);
create trigger trg_stamp before insert or update on public.staff_details for each row execute function private.stamp();
create trigger trg_audit after insert or update or delete on public.staff_details for each row execute function private.audit_row();
-- القراءة والكتابة عبر الدوال فقط (فيها الهوية): لا سياسة وصول مباشر
alter table public.staff_details enable row level security;
alter table public.staff_details force row level security;
revoke all on public.staff_details from anon, authenticated;

-- بيانات المعلم: لنفسه ولمن يقرأ طاقم مركزه؛ ورقم الهوية كاملاً للمدير والمشرف العام والسكرتير العام فقط وإلا مقنَّع
create function private.get_staff_details(p_user uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  d public.staff_details;
  v_full boolean;
begin
  if not (p_user = (select auth.uid())
          or exists (select 1 from public.center_memberships m where m.user_id = p_user and private.has_permission('staff.read', m.center_id))) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'staff.read'));
  end if;
  select * into d from public.staff_details where user_id = p_user;
  if not found then return null; end if;
  v_full := exists (select 1 from public.user_global_roles r where r.user_id = (select auth.uid()) and r.role in ('admin', 'general_supervisor', 'secretary'));
  return jsonb_build_object(
    'national_id', case when d.national_id is null then null when v_full then d.national_id else repeat('*', greatest(char_length(d.national_id) - 4, 0)) || right(d.national_id, 4) end,
    'marital_status', d.marital_status, 'residence', d.residence, 'qualification', d.qualification, 'ijaza', d.ijaza,
    'memorized', d.memorized, 'is_muthbit', d.is_muthbit, 'monthly_reward', d.monthly_reward);
end
$$;
create function public.get_staff_details(p_user uuid)
returns jsonb language sql security invoker set search_path = '' as $$ select private.get_staff_details(p_user) $$;

-- تفاصيل الحلقة (لمن يملك circles.manage على نوعها في مركزها)
create function private.set_circle_details(
  p_circle uuid, p_delivery_mode text, p_meeting_link text, p_location text, p_age_group text,
  p_curriculum text, p_schedule_note text, p_supervisor_name text
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare c public.circles;
begin
  select * into c from public.circles where id = p_circle for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('circles.manage', c.center_id, c.type);
  if p_delivery_mode not in ('in_person', 'online', 'hybrid') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('delivery_mode')));
  end if;
  begin
    update public.circles set delivery_mode = p_delivery_mode, meeting_link = nullif(btrim(p_meeting_link), ''), location = nullif(btrim(p_location), ''),
      age_group = nullif(btrim(p_age_group), ''), curriculum = nullif(btrim(p_curriculum), ''), schedule_note = nullif(btrim(p_schedule_note), ''),
      supervisor_name = nullif(btrim(p_supervisor_name), '')
    where id = p_circle returning * into c;
  exception when check_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('meeting_link', 'location', 'age_group', 'curriculum', 'schedule_note', 'supervisor_name')));
  end;
  return to_jsonb(c);
end
$$;
create function public.set_circle_details(
  p_circle uuid, p_delivery_mode text, p_meeting_link text default null, p_location text default null, p_age_group text default null,
  p_curriculum text default null, p_schedule_note text default null, p_supervisor_name text default null
) returns jsonb language sql security invoker set search_path = ''
as $$ select private.set_circle_details(p_circle, p_delivery_mode, p_meeting_link, p_location, p_age_group, p_curriculum, p_schedule_note, p_supervisor_name) $$;

revoke all on function private.get_staff_details(uuid), private.set_circle_details(uuid, text, text, text, text, text, text, text) from public, anon, authenticated;
grant execute on function private.get_staff_details(uuid), private.set_circle_details(uuid, text, text, text, text, text, text, text) to authenticated;
revoke all on function public.get_staff_details(uuid), public.set_circle_details(uuid, text, text, text, text, text, text, text) from public, anon, authenticated;
grant execute on function public.get_staff_details(uuid), public.set_circle_details(uuid, text, text, text, text, text, text, text) to authenticated;
