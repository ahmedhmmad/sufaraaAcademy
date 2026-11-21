-- D143 (spec/56، بطلب المالك 2026-11-21): تنسيق نص الكتاب والتعميم والمحضر وإدراج الصور داخله.
-- كتل النص الجديدة: «ul» بند نقطي، و«tbl» جدول (حتى 50 صفاً و10 أعمدة)، و«img» صورة برقمها، و«align: center» للتوسيط؛
-- والعريض والتسطير علامات داخل النص (**…** و__…__) يرسمها الخادم بعد تهريب النص. الكتب القديمة (h/p/li) كما هي.
-- الصور (5 على الأكثر) تُرفع للمسودة ممن يحرّرها، وتُضمَّن في PDF المختوم عند الإصدار، ولا تُمس بعده.

create table public.letter_images (
  id uuid primary key default gen_random_uuid(),
  letter_id uuid not null references public.letters (id) on delete cascade,
  n smallint not null check (n between 1 and 20),
  file_key text not null unique,
  file_name text not null check (char_length(file_name) between 1 and 200),
  file_size int not null check (file_size > 0),
  file_mime text not null check (file_mime in ('image/jpeg', 'image/png', 'image/webp')),
  width text not null default 'full' check (width in ('full', 'half')),
  caption text check (char_length(caption) <= 200),
  uploaded_by uuid,
  created_at timestamptz not null default now(),
  unique (letter_id, n)
);
create trigger trg_audit after insert or update or delete on public.letter_images for each row execute function private.audit_row();
alter table public.letter_images enable row level security;
alter table public.letter_images force row level security;
create policy letter_images_select on public.letter_images for select to authenticated using (private.letter_access(letter_id) is not null);
revoke all on public.letter_images from public, anon, authenticated;
grant select on public.letter_images to authenticated;

-- صحة كتل النص
create function private.letter_body_ok(p_body jsonb) returns boolean
language sql immutable set search_path = ''
as $$
  select not exists (
    select 1 from jsonb_array_elements(p_body) b
    where jsonb_typeof(b) <> 'object'
       or coalesce(b ->> 't', '') not in ('h', 'p', 'li', 'ul', 'tbl', 'img')
       or (b ->> 't' in ('h', 'p', 'li', 'ul') and (jsonb_typeof(b -> 'x') is distinct from 'string' or char_length(b ->> 'x') > 4000))
       or (b ? 'align' and b ->> 'align' is distinct from 'center')
       or (b ->> 't' = 'img' and (jsonb_typeof(b -> 'n') is distinct from 'number' or (b ->> 'n')::numeric not between 1 and 20))
       or (b ->> 't' = 'tbl' and (jsonb_typeof(b -> 'rows') is distinct from 'array' or jsonb_array_length(b -> 'rows') not between 1 and 50
           or exists (select 1 from jsonb_array_elements(b -> 'rows') r
                      where jsonb_typeof(r) <> 'array' or jsonb_array_length(r) not between 1 and 10
                         or exists (select 1 from jsonb_array_elements(r) c where jsonb_typeof(c) <> 'string' or char_length(c #>> '{}') > 500))))
  )
$$;

-- لا إصدار وفي النص صورة بلا ملف
create function private.letters_images_on_issue() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.status = 'issuing' and old.status = 'draft' and exists (
       select 1 from jsonb_array_elements(new.body) b
        where b ->> 't' = 'img' and not exists (select 1 from public.letter_images i where i.letter_id = new.id and i.n = (b ->> 'n')::int)) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('body'), 'reason', 'letter_image_missing'));
  end if;
  return new;
end
$$;
create trigger trg_letters_images_on_issue before update of status on public.letters for each row execute function private.letters_images_on_issue();

-- الحفظ يقبل الكتل الجديدة
create or replace function private.save_letter(
  p_id uuid, p_kind text, p_title text, p_subject text, p_addressee text, p_greeting text, p_body jsonb, p_closing text, p_issuer_line text, p_signers jsonb, p_meta jsonb
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare l public.letters; x jsonb; v_pos int := 0; v_uid uuid; v_name text;
begin
  if p_id is null then
    if not private.can_write_letters() then perform private.raise_error('forbidden', jsonb_build_object('permission', 'documents.manage')); end if;
  else
    select * into l from public.letters where id = p_id for update;
    if not found then perform private.raise_error('not_found'); end if;
    if private.letter_access(p_id) is distinct from 'manage' then perform private.raise_error('forbidden', jsonb_build_object('permission', 'documents.manage')); end if;
    if l.status <> 'draft' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'letter_not_draft')); end if;
  end if;
  if p_body is null or jsonb_typeof(p_body) <> 'array' or jsonb_array_length(p_body) > 300 or not private.letter_body_ok(p_body) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('body')));
  end if;
  if p_meta is not null and (jsonb_typeof(p_meta) <> 'object' or char_length(p_meta::text) > 30000) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('meta')));
  end if;
  if p_signers is null or jsonb_typeof(p_signers) <> 'array' or jsonb_array_length(p_signers) > 6 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('signers')));
  end if;
  begin
    if p_id is null then
      insert into public.letters (kind, title, subject, addressee, greeting, body, closing, issuer_line, center_group_id, created_by, meta)
      values (coalesce(p_kind, 'circular'), btrim(p_title), nullif(btrim(p_subject), ''), nullif(btrim(p_addressee), ''), nullif(btrim(p_greeting), ''),
              p_body, nullif(btrim(p_closing), ''), nullif(btrim(p_issuer_line), ''),
              case when private.can_manage_documents('circular') then null else
                (select a.group_id from public.center_group_amirs a where a.user_id = (select auth.uid()) and a.active order by a.created_at limit 1) end,
              (select auth.uid()), coalesce(p_meta, '{}'::jsonb))
      returning * into l;
    else
      update public.letters set kind = coalesce(p_kind, kind), title = btrim(p_title), subject = nullif(btrim(p_subject), ''),
        addressee = nullif(btrim(p_addressee), ''), greeting = nullif(btrim(p_greeting), ''), body = p_body,
        closing = nullif(btrim(p_closing), ''), issuer_line = nullif(btrim(p_issuer_line), ''), meta = coalesce(p_meta, '{}'::jsonb), updated_at = now()
       where id = p_id returning * into l;
    end if;
  exception when check_violation or not_null_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('title', 'subject', 'addressee', 'body')));
  end;
  -- تعديل النص يُسقط التوقيعات السابقة: الموقّع يعتمد النص الذي رآه
  delete from public.letter_signers where letter_id = l.id;
  for x in select * from jsonb_array_elements(p_signers) loop
    v_pos := v_pos + 1;
    v_uid := (x ->> 'user_id')::uuid;
    select full_name into v_name from public.profiles where id = v_uid and account_kind = 'staff' and active;
    if v_name is null then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('signers'))); end if;
    begin
      insert into public.letter_signers (letter_id, user_id, position, name, title, honorific)
        values (l.id, v_uid, v_pos, v_name, btrim(x ->> 'title'),
                case when x ? 'honorific' then nullif(btrim(x ->> 'honorific'), '') else (select honorific from public.profiles where id = v_uid) end);
    exception when check_violation or not_null_violation or unique_violation then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('signers')));
    end;
    if v_uid <> (select auth.uid()) then
      perform private.notify(v_uid, 'letter_sign', case l.kind when 'minutes' then 'محضر بانتظار توقيعك: ' else 'كتاب بانتظار توقيعك: ' end || l.title, l.subject,
        case l.kind when 'minutes' then '/correspondence/minutes?tab=drafts' else '/correspondence/circulars?tab=drafts' end, 'letter', l.id);
    end if;
  end loop;
  return to_jsonb(l);
end
$$;

-- بيانات الرسم تحمل الصور (مفتاح الملف لا يخرج إلا لدور الخدمة عبر admin_letter_render_data)
create or replace function private.letter_render_data(p_id uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('id', l.id, 'kind', l.kind, 'title', l.title, 'subject', l.subject, 'addressee', l.addressee, 'greeting', l.greeting,
    'body', l.body, 'closing', l.closing, 'issuer_line', l.issuer_line, 'status', l.status, 'ref_number', l.ref_number, 'issued_on', l.issued_on,
    'verify_code', l.verify_code, 'meta', l.meta,
    'signers', coalesce((select jsonb_agg(jsonb_build_object('user_id', s.user_id, 'name', s.name, 'honorific', s.honorific, 'title', s.title, 'signed_at', s.signed_at,
        'signature_key', case when s.signed_at is not null then private.signature_key_of(s.user_id) end)
        order by s.position) from public.letter_signers s where s.letter_id = l.id), '[]'::jsonb),
    'images', coalesce((select jsonb_agg(jsonb_build_object('n', i.n, 'file_key', i.file_key, 'file_mime', i.file_mime, 'width', i.width, 'caption', i.caption) order by i.n)
        from public.letter_images i where i.letter_id = l.id), '[]'::jsonb))
  from public.letters l where l.id = p_id
$$;

-- ---------------------------------------------------------------- الصور: للمسودة ممن يحرّرها
create function private.can_attach_letter_image(p_letter uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from public.letters l where l.id = p_letter and l.status = 'draft') and coalesce(private.letter_access(p_letter) = 'manage', false)
$$;

create function private.add_letter_image(p_letter uuid, p_file_key text, p_file_name text, p_file_size int, p_file_mime text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare i public.letter_images; v_n int;
begin
  perform 1 from public.letters where id = p_letter for update;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.can_attach_letter_image(p_letter) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'documents.manage')); end if;
  if (select count(*) from public.letter_images where letter_id = p_letter) >= 5 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('file'), 'reason', 'too_many_letter_images'));
  end if;
  -- أصغر رقم غير مستعمل، فحذف صورة لا يغيّر أرقام غيرها في النص
  select min(g) into v_n from generate_series(1, 20) g where not exists (select 1 from public.letter_images x where x.letter_id = p_letter and x.n = g);
  begin
    insert into public.letter_images (letter_id, n, file_key, file_name, file_size, file_mime, uploaded_by)
    values (p_letter, v_n, p_file_key, p_file_name, p_file_size, p_file_mime, (select auth.uid())) returning * into i;
  exception when check_violation or not_null_violation or unique_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('file')));
  end;
  return jsonb_build_object('id', i.id, 'n', i.n, 'file_name', i.file_name, 'width', i.width, 'caption', i.caption);
end
$$;

create function private.set_letter_image(p_image uuid, p_width text, p_caption text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare i public.letter_images;
begin
  select * into i from public.letter_images where id = p_image;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.can_attach_letter_image(i.letter_id) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'documents.manage')); end if;
  begin
    update public.letter_images set width = coalesce(p_width, width), caption = nullif(btrim(p_caption), '') where id = p_image returning * into i;
  exception when check_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('width', 'caption')));
  end;
  return jsonb_build_object('id', i.id, 'n', i.n, 'file_name', i.file_name, 'width', i.width, 'caption', i.caption);
end
$$;

create function private.delete_letter_image(p_image uuid) returns text
language plpgsql security definer set search_path = ''
as $$
declare i public.letter_images;
begin
  select * into i from public.letter_images where id = p_image;
  if not found then perform private.raise_error('not_found'); end if;
  if not private.can_attach_letter_image(i.letter_id) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'documents.manage')); end if;
  delete from public.letter_images where id = p_image;
  return i.file_key;
end
$$;

create function private.letter_images(p_letter uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'n', i.n, 'file_name', i.file_name, 'width', i.width, 'caption', i.caption) order by i.n), '[]')
  from public.letter_images i where i.letter_id = p_letter and private.letter_access(p_letter) is not null
$$;

revoke all on function private.letter_body_ok(jsonb), private.letters_images_on_issue(), private.can_attach_letter_image(uuid),
  private.add_letter_image(uuid, text, text, int, text), private.set_letter_image(uuid, text, text), private.delete_letter_image(uuid),
  private.letter_images(uuid) from public, anon;
grant execute on function private.letter_body_ok(jsonb), private.can_attach_letter_image(uuid), private.add_letter_image(uuid, text, text, int, text),
  private.set_letter_image(uuid, text, text), private.delete_letter_image(uuid), private.letter_images(uuid) to authenticated;

create function public.can_attach_letter_image(p_letter uuid) returns boolean
language sql stable security invoker set search_path = '' as $$ select private.can_attach_letter_image(p_letter) $$;
create function public.add_letter_image(p_letter uuid, p_file_key text, p_file_name text, p_file_size int, p_file_mime text) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.add_letter_image(p_letter, p_file_key, p_file_name, p_file_size, p_file_mime) $$;
create function public.set_letter_image(p_image uuid, p_width text, p_caption text) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.set_letter_image(p_image, p_width, p_caption) $$;
create function public.delete_letter_image(p_image uuid) returns text
language sql volatile security invoker set search_path = '' as $$ select private.delete_letter_image(p_image) $$;
create function public.letter_images(p_letter uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.letter_images(p_letter) $$;
revoke all on function public.can_attach_letter_image(uuid), public.add_letter_image(uuid, text, text, int, text), public.set_letter_image(uuid, text, text),
  public.delete_letter_image(uuid), public.letter_images(uuid) from public, anon;
grant execute on function public.can_attach_letter_image(uuid), public.add_letter_image(uuid, text, text, int, text), public.set_letter_image(uuid, text, text),
  public.delete_letter_image(uuid), public.letter_images(uuid) to authenticated;
