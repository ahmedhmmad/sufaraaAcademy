-- المرحلة 7د و7هـ (spec/20): أنواع الطلبيات ومرفقاتها.
-- الأنواع يديرها المدير والسكرتير؛ والمرفقات ملفات على قرص الخادم (كالأرشيف، D67) يرفعها صاحب الطلب أو مشرف مركزه
-- والطلبية مسودة أو مُعادة، ويراها كل من يرى الطلبية.

-- ---------------------------------------------------------------- 7د: الأنواع
create table public.request_types (
  id uuid primary key default gen_random_uuid(),
  name text not null unique check (char_length(btrim(name)) between 2 and 100),
  has_financial_value boolean not null default true,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  created_by uuid,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  version int not null default 1
);
create trigger trg_stamp before insert or update on public.request_types for each row execute function private.stamp();
create trigger trg_audit after insert or update or delete on public.request_types for each row execute function private.audit_row();
alter table public.request_types enable row level security;
alter table public.request_types force row level security;
create policy request_types_select on public.request_types for select to authenticated using (private.current_user_active());
revoke all on public.request_types from anon, authenticated;
grant select on public.request_types to authenticated;

insert into public.request_types (name, has_financial_value) values
  ('مستلزمات تعليمية', true), ('صيانة', true), ('أثاث وتجهيزات', true), ('طلب إداري', false);

alter table public.requests add column type_id uuid references public.request_types (id);

create function private.can_manage_request_types() returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.current_user_active() and exists (
    select 1 from public.user_global_roles r where r.user_id = (select auth.uid()) and r.role in ('admin', 'secretary'))
$$;

create function private.save_request_type(p_id uuid, p_name text, p_has_financial_value boolean, p_active boolean) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare t public.request_types;
begin
  if not private.can_manage_request_types() then perform private.raise_error('forbidden', jsonb_build_object('permission', 'request_types.manage')); end if;
  begin
    if p_id is null then
      insert into public.request_types (name, has_financial_value, active) values (btrim(p_name), coalesce(p_has_financial_value, true), coalesce(p_active, true))
      returning * into t;
    else
      update public.request_types set name = btrim(p_name), has_financial_value = coalesce(p_has_financial_value, true), active = coalesce(p_active, true)
       where id = p_id returning * into t;
      if not found then perform private.raise_error('not_found'); end if;
    end if;
  exception
    when unique_violation then perform private.raise_error('conflict', jsonb_build_object('field', 'name'));
    when check_violation or not_null_violation then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('name')));
  end;
  return to_jsonb(t);
end
$$;

-- النوع يُختار عند الإنشاء ويُعدَّل مع المسودة أو المُعادة
drop function public.create_request(uuid, text, text, date, text, jsonb, boolean);
create function public.create_request(p_center uuid, p_title text, p_justification text default null, p_needed_by date default null,
                                      p_priority text default 'normal', p_items jsonb default null, p_submit boolean default true,
                                      p_type uuid default null) returns jsonb
language plpgsql volatile security invoker set search_path = ''
as $$
declare v jsonb;
begin
  v := private.create_request(p_center, p_title, p_justification, p_needed_by, p_priority, p_items, false);
  if p_type is not null then perform private.set_request_type((v ->> 'id')::uuid, p_type); end if;
  if coalesce(p_submit, true) then
    return private.save_request((v ->> 'id')::uuid, v ->> 'title', v ->> 'justification', (v ->> 'needed_by')::date,
      (select jsonb_agg(jsonb_build_object('name', i.name, 'quantity', i.quantity, 'unit', i.unit, 'unit_price', i.unit_price, 'note', i.note) order by i.position)
         from public.request_items i where i.request_id = (v ->> 'id')::uuid), true);
  end if;
  return private.request_json((v ->> 'id')::uuid);
end
$$;

create function private.request_json(p_id uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$ select to_jsonb(r) from public.requests r where r.id = p_id $$;

create function private.set_request_type(p_id uuid, p_type uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare r public.requests;
begin
  select * into r from public.requests where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.can_edit_request(r) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'requests.create')); end if;
  if p_type is not null and not exists (select 1 from public.request_types where id = p_type and active) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('type')));
  end if;
  update public.requests set type_id = p_type where id = p_id returning * into r;  -- trigger: draft/returned فقط
  return to_jsonb(r);
end
$$;

-- ---------------------------------------------------------------- 7هـ: المرفقات
create table public.request_attachments (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.requests (id) on delete cascade,
  file_key text not null unique,
  file_name text not null check (char_length(file_name) between 1 and 200),
  file_size int not null check (file_size > 0),
  file_mime text not null,
  uploaded_by uuid,
  created_at timestamptz not null default now()
);
create index request_attachments_req_idx on public.request_attachments (request_id, created_at);
create trigger trg_audit after insert or update or delete on public.request_attachments for each row execute function private.audit_row();
alter table public.request_attachments enable row level security;
alter table public.request_attachments force row level security;
create policy request_attachments_select on public.request_attachments for select to authenticated
  using (exists (select 1 from public.requests r where r.id = request_id));
revoke all on public.request_attachments from anon, authenticated;
grant select on public.request_attachments to authenticated;

-- هل يرفع الفاعل مرفقاً لهذه الطلبية الآن (يستدعيه مسار الرفع قبل حفظ الملف)
create function private.can_attach_request(p_id uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from public.requests r where r.id = p_id and r.status in ('draft', 'returned') and private.can_edit_request(r))
$$;

create function private.add_request_attachment(p_id uuid, p_file_key text, p_file_name text, p_file_size int, p_file_mime text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  a public.request_attachments;
begin
  perform 1 from public.requests where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.can_attach_request(p_id) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'requests.create')); end if;
  if (select count(*) from public.request_attachments where request_id = p_id) >= 10 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('file'), 'reason', 'too_many_attachments'));
  end if;
  begin
    insert into public.request_attachments (request_id, file_key, file_name, file_size, file_mime, uploaded_by)
    values (p_id, p_file_key, p_file_name, p_file_size, p_file_mime, (select auth.uid())) returning * into a;
  exception when check_violation or not_null_violation or unique_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('file')));
  end;
  return to_jsonb(a);
end
$$;

-- يرجع مفتاح الملف ليحذفه مسار الخادم من القرص
create function private.delete_request_attachment(p_attachment uuid) returns text
language plpgsql security definer set search_path = ''
as $$
declare a public.request_attachments;
begin
  select * into a from public.request_attachments where id = p_attachment;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.can_attach_request(a.request_id) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'requests.create')); end if;
  delete from public.request_attachments where id = p_attachment;
  return a.file_key;
end
$$;

revoke all on function private.can_manage_request_types(), private.save_request_type(uuid, text, boolean, boolean), private.request_json(uuid),
  private.set_request_type(uuid, uuid), private.can_attach_request(uuid), private.add_request_attachment(uuid, text, text, int, text),
  private.delete_request_attachment(uuid) from public, anon;
grant execute on function private.can_manage_request_types(), private.save_request_type(uuid, text, boolean, boolean), private.request_json(uuid),
  private.set_request_type(uuid, uuid), private.can_attach_request(uuid), private.add_request_attachment(uuid, text, text, int, text),
  private.delete_request_attachment(uuid) to authenticated;

create function public.can_manage_request_types() returns boolean
language sql stable security invoker set search_path = '' as $$ select private.can_manage_request_types() $$;
create function public.save_request_type(p_id uuid, p_name text, p_has_financial_value boolean default true, p_active boolean default true) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.save_request_type(p_id, p_name, p_has_financial_value, p_active) $$;
create function public.set_request_type(p_id uuid, p_type uuid) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.set_request_type(p_id, p_type) $$;
create function public.can_attach_request(p_id uuid) returns boolean
language sql stable security invoker set search_path = '' as $$ select private.can_attach_request(p_id) $$;
create function public.add_request_attachment(p_id uuid, p_file_key text, p_file_name text, p_file_size int, p_file_mime text) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.add_request_attachment(p_id, p_file_key, p_file_name, p_file_size, p_file_mime) $$;
create function public.delete_request_attachment(p_attachment uuid) returns text
language sql volatile security invoker set search_path = '' as $$ select private.delete_request_attachment(p_attachment) $$;
revoke all on function public.create_request(uuid, text, text, date, text, jsonb, boolean, uuid), public.can_manage_request_types(),
  public.save_request_type(uuid, text, boolean, boolean), public.set_request_type(uuid, uuid), public.can_attach_request(uuid),
  public.add_request_attachment(uuid, text, text, int, text), public.delete_request_attachment(uuid) from public, anon;
grant execute on function public.create_request(uuid, text, text, date, text, jsonb, boolean, uuid), public.can_manage_request_types(),
  public.save_request_type(uuid, text, boolean, boolean), public.set_request_type(uuid, uuid), public.can_attach_request(uuid),
  public.add_request_attachment(uuid, text, text, int, text), public.delete_request_attachment(uuid) to authenticated;
