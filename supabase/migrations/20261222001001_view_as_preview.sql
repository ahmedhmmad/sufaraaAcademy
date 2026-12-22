-- «عرض ك» (spec/118): مدير النظام يعاين الموقع كما يراه موظف بعينه، للقراءة فقط.
-- الفرض هنا لا في الواجهة: الطلب الذي يحمل الترويسة x-view-as (معرّف جلسة معاينة) يمر على public.pre_request قبل تنفيذه:
--   1) يُتحقق أن صاحب التوكن هو من فتح الجلسة، وأنه ما زال مدير النظام، وأن الجلسة لم تنتهِ (وإلا يُرفض الطلب كله)؛
--   2) تصير المعاملة للقراءة فقط (Postgres يرفض كل كتابة فيها ولا يسمح بالرجوع عن ذلك)؛
--   3) تصير هوية الطلب هوية الموظف، فتعمل RLS والدوال كلها بصلاحياته هو.
-- وبلا ترويسة لا يتغير شيء.

create table private.view_as_sessions (
  id uuid primary key default gen_random_uuid(),
  admin_id uuid not null references public.profiles(id) on delete cascade,
  target_id uuid not null references public.profiles(id) on delete cascade,
  started_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '1 hour',
  ended_at timestamptz,
  check (admin_id <> target_id)
);
create index view_as_sessions_admin_idx on private.view_as_sessions (admin_id) where ended_at is null;
alter table private.view_as_sessions enable row level security;
revoke all on private.view_as_sessions from public, anon, authenticated;

-- مدير النظام وحده (خارج كتالوج الصلاحيات كـD196: لا تُمنح من شاشة الصلاحيات)
create function private.is_system_admin(p_user uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from public.profiles p join public.user_global_roles r on r.user_id = p.id and r.role = 'admin'
     where p.id = p_user and p.active and not p.must_change_password)
$$;
revoke all on function private.is_system_admin(uuid) from public, anon, authenticated;

-- هل الطلب الحالي معاينة؟
create function private.view_as_active() returns boolean
language sql stable set search_path = ''
as $$ select coalesce(current_setting('app.view_as', true), '') = '1' $$;
revoke all on function private.view_as_active() from public, anon;
grant execute on function private.view_as_active() to authenticated, service_role;

-- يرجع الموظف المعروض لجلسة سارية يملكها المدير، وإلا null
create function private.view_as_resolve(p_session text) returns uuid
language sql stable security definer set search_path = ''
as $$
  select s.target_id from private.view_as_sessions s
    join public.profiles t on t.id = s.target_id
   where s.id::text = lower(p_session)
     and s.admin_id = (select auth.uid())
     and s.ended_at is null and s.expires_at > now()
     and t.active and t.account_kind = 'staff'
     and private.is_system_admin(s.admin_id)
$$;
revoke all on function private.view_as_resolve(text) from public, anon;
grant execute on function private.view_as_resolve(text) to authenticated;

-- تُستدعى قبل كل طلب REST (pgrst.db_pre_request). anon وservice_role يمران عليها أيضاً، فلا تلمس private إلا بوجود الترويسة.
create function public.pre_request() returns void
language plpgsql set search_path = ''
as $$
declare
  v_session text := nullif(current_setting('request.headers', true), '')::json ->> 'x-view-as';
  v_target uuid;
begin
  if v_session is null then
    return;
  end if;
  if current_user = 'authenticated' then
    v_target := private.view_as_resolve(v_session);
  end if;
  if v_target is null then
    raise exception 'forbidden' using errcode = 'P0001', detail = '{"reason":"view_as_invalid"}';
  end if;
  perform set_config('transaction_read_only', 'on', true);
  perform set_config('app.view_as', '1', true);
  perform set_config('request.jwt.claim.sub', v_target::text, true);
  perform set_config('request.jwt.claims',
    (current_setting('request.jwt.claims', true)::jsonb || jsonb_build_object('sub', v_target))::text, true);
end
$$;
revoke all on function public.pre_request() from public;
grant execute on function public.pre_request() to anon, authenticated, service_role;

-- الموظف المعروض في هذا الطلب (null خارج المعاينة)
create function public.view_as_target() returns uuid
language sql stable set search_path = ''
as $$ select case when private.view_as_active() then (select auth.uid()) end $$;

create function private.view_as_start(p_username text, p_hash text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  t public.profiles;
  v_id uuid;
begin
  if not private.is_system_admin(v_actor) then
    perform private.raise_error('forbidden', jsonb_build_object('reason', 'view_as_admin_only'));
  end if;
  -- بصمة الرقم أولاً، ثم اسم الدخول (= رقم الهوية) لمن لم تُحفظ بصمته
  select * into t from public.profiles p
   where p.account_kind = 'staff' and p.archived_at is null
     and (p.national_id_hash = p_hash or lower(p.username) = lower(p_username))
   order by (p.national_id_hash = p_hash) desc nulls last limit 1;
  if t.id is null then
    perform private.raise_error('not_found', jsonb_build_object('reason', 'view_as_not_found'));
  elsif t.id = v_actor then
    perform private.raise_error('validation_failed', jsonb_build_object('reason', 'view_as_self'));
  elsif not t.active then
    perform private.raise_error('validation_failed', jsonb_build_object('reason', 'view_as_inactive'));
  elsif t.must_change_password then
    perform private.raise_error('validation_failed', jsonb_build_object('reason', 'view_as_first_login'));
  end if;
  update private.view_as_sessions set ended_at = now() where admin_id = v_actor and ended_at is null;
  insert into private.view_as_sessions (admin_id, target_id) values (v_actor, t.id) returning id into v_id;
  perform audit.log('view_as_started', 'profiles', t.id::text, null, null, '{}'::jsonb);
  return jsonb_build_object('session', v_id, 'name', t.full_name);
end
$$;
create function public.view_as_start(p_username text, p_hash text) returns jsonb
language sql security invoker set search_path = ''
as $$ select private.view_as_start(p_username, p_hash) $$;

create function private.view_as_end() returns void
language plpgsql security definer set search_path = ''
as $$
declare r record;
begin
  for r in update private.view_as_sessions set ended_at = now()
            where admin_id = (select auth.uid()) and ended_at is null returning target_id loop
    perform audit.log('view_as_ended', 'profiles', r.target_id::text, null, null, '{}'::jsonb);
  end loop;
end
$$;
create function public.view_as_end() returns void
language sql security invoker set search_path = ''
as $$ select private.view_as_end() $$;

revoke all on function private.view_as_start(text, text), private.view_as_end(),
  public.view_as_start(text, text), public.view_as_end(), public.view_as_target() from public, anon;
grant execute on function private.view_as_start(text, text), private.view_as_end(),
  public.view_as_start(text, text), public.view_as_end(), public.view_as_target() to authenticated;

-- ---------------------------------------------------------------- D22: الرسائل الخاصة محجوبة في المعاينة
create or replace function public.list_conversations() returns jsonb
language sql stable security invoker set search_path = ''
as $$ select case when private.view_as_active() then '[]'::jsonb else private.list_conversations() end $$;
create or replace function public.get_conversation(p_conversation uuid) returns jsonb
language plpgsql volatile security invoker set search_path = ''
as $$
begin
  if private.view_as_active() then
    perform private.raise_error('forbidden', jsonb_build_object('reason', 'view_as_messages_hidden'));
  end if;
  return private.get_conversation(p_conversation);
end
$$;
-- إشعار الرسالة يحمل اسم المرسل وموضوع المحادثة
create policy notifications_view_as on public.notifications as restrictive for select to authenticated
  using (kind <> 'message' or not (select private.view_as_active()));

-- ---------------------------------------------------------------- التفعيل في PostgREST
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'authenticator') then
    execute 'alter role authenticator set pgrst.db_pre_request = ''public.pre_request''';
  end if;
end
$$;
notify pgrst, 'reload config';
notify pgrst, 'reload schema';
