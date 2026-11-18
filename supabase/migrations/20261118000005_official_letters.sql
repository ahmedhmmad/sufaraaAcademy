-- D124: الكتب الرسمية (spec/42، بطلب المالك 2026-11-18): إنشاء كتاب أو تعميم بنصه وموقّعيه من الموقع، وتوقيع كل موقّع
-- إلكترونياً باعتماده، وإصداره PDF مختوماً على ورق الأكاديمية برقم أرشيف التعاميم وتاريخ ميلادي وهجري ورمز QR للتحقق،
-- ثم إرساله تعميماً لمشرفي المراكز والإدارة مع حالة الاطلاع. قرارات المالك: PDF مختوم فقط، والإصدار جائز بالأسماء دون
-- انتظار التوقيعات (تظهر صورة توقيع من اعتمد فقط)، والإنشاء للإدارة ولأمير المراكز لمراكز مجموعته.

create table public.letters (
  id uuid primary key default gen_random_uuid(),
  kind text not null default 'circular' check (kind in ('circular', 'letter')),
  title text not null check (char_length(btrim(title)) between 2 and 120),
  subject text check (char_length(subject) <= 300),
  addressee text check (char_length(addressee) <= 300),
  greeting text check (char_length(greeting) <= 300),
  body jsonb not null default '[]' check (jsonb_typeof(body) = 'array' and jsonb_array_length(body) <= 300),
  closing text check (char_length(closing) <= 1000),
  issuer_line text check (char_length(issuer_line) <= 200),
  center_group_id uuid references public.center_groups (id),
  status text not null default 'draft' check (status in ('draft', 'issuing', 'issued', 'cancelled')),
  archive_id uuid references public.archive_documents (id),
  ref_number text,
  issued_on date,
  hijri_date text check (char_length(hijri_date) <= 60),
  issued_at timestamptz,
  verify_code text unique check (verify_code ~ '^[A-Z2-7]{26}$'),
  pdf_sha256 text check (pdf_sha256 ~ '^[0-9a-f]{64}$'),
  seal text,
  key_id text,
  cancelled_at timestamptz,
  cancel_reason text check (char_length(cancel_reason) <= 500),
  created_at timestamptz not null default now(),
  created_by uuid not null,
  updated_at timestamptz not null default now()
);
create index letters_status_idx on public.letters (status, created_at desc);

create table public.letter_signers (
  letter_id uuid not null references public.letters (id) on delete cascade,
  user_id uuid not null references public.profiles (id),
  position smallint not null,
  name text not null,
  title text not null check (char_length(btrim(title)) between 2 and 80),
  signed_at timestamptz,
  primary key (letter_id, user_id)
);

create table public.letter_recipients (
  letter_id uuid not null references public.letters (id) on delete cascade,
  user_id uuid not null references public.profiles (id),
  sent_at timestamptz not null default now(),
  sent_by uuid,
  read_at timestamptz,
  primary key (letter_id, user_id)
);

do $$
declare t text;
begin
  foreach t in array array['letters', 'letter_signers', 'letter_recipients'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('alter table public.%I force row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('create trigger trg_audit after insert or update or delete on public.%I for each row execute function private.audit_row()', t);
  end loop;
end
$$;

-- ---------------------------------------------------------------- من يكتب ومن يرى
create function private.my_amir_centers() returns uuid[]
language sql stable security definer set search_path = ''
as $$
  select coalesce(array_agg(m.center_id), '{}') from public.center_group_amirs a join public.center_group_members m on m.group_id = a.group_id
   where a.user_id = (select auth.uid()) and a.active
$$;
create function private.can_write_letters() returns boolean
language sql stable security definer set search_path = ''
as $$ select private.can_manage_documents('circular') or cardinality(private.my_amir_centers()) > 0 $$;

create function private.letter_access(p_letter uuid) returns text
language sql stable security definer set search_path = ''
as $$
  -- 'manage' للإدارة ومنشئ الكتاب، و'view' للموقّع والمستلم، وإلا null
  select case
    when private.can_manage_documents('circular') or l.created_by = (select auth.uid()) then 'manage'
    when exists (select 1 from public.letter_signers s where s.letter_id = l.id and s.user_id = (select auth.uid()))
      or (l.status in ('issued', 'cancelled') and exists (select 1 from public.letter_recipients r where r.letter_id = l.id and r.user_id = (select auth.uid()))) then 'view'
  end
  from public.letters l where l.id = p_letter and private.current_user_active()
$$;
revoke all on function private.my_amir_centers(), private.can_write_letters(), private.letter_access(uuid) from public, anon;
grant execute on function private.my_amir_centers(), private.can_write_letters(), private.letter_access(uuid) to authenticated;

-- ---------------------------------------------------------------- حفظ المسودة
-- p_body: [{t: 'h'|'p'|'li', x: نص}]؛ p_signers: [{user_id, title}] بالترتيب (حتى 6)
create function private.save_letter(
  p_id uuid, p_kind text, p_title text, p_subject text, p_addressee text, p_greeting text, p_body jsonb, p_closing text, p_issuer_line text, p_signers jsonb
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
  if p_body is null or jsonb_typeof(p_body) <> 'array' or exists (
       select 1 from jsonb_array_elements(p_body) b where coalesce(b ->> 't', '') not in ('h', 'p', 'li') or char_length(coalesce(b ->> 'x', '')) > 4000) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('body')));
  end if;
  if p_signers is null or jsonb_typeof(p_signers) <> 'array' or jsonb_array_length(p_signers) > 6 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('signers')));
  end if;
  begin
    if p_id is null then
      insert into public.letters (kind, title, subject, addressee, greeting, body, closing, issuer_line, center_group_id, created_by)
      values (coalesce(p_kind, 'circular'), btrim(p_title), nullif(btrim(p_subject), ''), nullif(btrim(p_addressee), ''), nullif(btrim(p_greeting), ''),
              p_body, nullif(btrim(p_closing), ''), nullif(btrim(p_issuer_line), ''),
              case when private.can_manage_documents('circular') then null else
                (select a.group_id from public.center_group_amirs a where a.user_id = (select auth.uid()) and a.active order by a.created_at limit 1) end,
              (select auth.uid()))
      returning * into l;
    else
      update public.letters set kind = coalesce(p_kind, kind), title = btrim(p_title), subject = nullif(btrim(p_subject), ''),
        addressee = nullif(btrim(p_addressee), ''), greeting = nullif(btrim(p_greeting), ''), body = p_body,
        closing = nullif(btrim(p_closing), ''), issuer_line = nullif(btrim(p_issuer_line), ''), updated_at = now()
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
      insert into public.letter_signers (letter_id, user_id, position, name, title) values (l.id, v_uid, v_pos, v_name, btrim(x ->> 'title'));
    exception when check_violation or not_null_violation or unique_violation then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('signers')));
    end;
    if v_uid <> (select auth.uid()) then
      perform private.notify(v_uid, 'letter_sign', 'كتاب بانتظار توقيعك: ' || l.title, l.subject, '/correspondence/circulars?letter=' || l.id, 'letter', l.id);
    end if;
  end loop;
  return to_jsonb(l);
end
$$;

create function private.sign_letter(p_id uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare l public.letters;
begin
  select * into l from public.letters where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  if l.status <> 'draft' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'letter_not_draft')); end if;
  update public.letter_signers set signed_at = now() where letter_id = p_id and user_id = (select auth.uid()) and signed_at is null;
  if not exists (select 1 from public.letter_signers where letter_id = p_id and user_id = (select auth.uid())) then
    perform private.raise_error('forbidden', jsonb_build_object('reason', 'not_letter_signer'));
  end if;
  return jsonb_build_object('id', p_id, 'signed', true);
end
$$;

create function private.delete_letter(p_id uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
begin
  if private.letter_access(p_id) is distinct from 'manage' then perform private.raise_error('forbidden', jsonb_build_object('permission', 'documents.manage')); end if;
  if not exists (select 1 from public.letters where id = p_id and status = 'draft') then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'letter_not_draft'));
  end if;
  delete from public.letters where id = p_id;
  return jsonb_build_object('id', p_id, 'deleted', true);
end
$$;

-- ---------------------------------------------------------------- الإصدار: رقم الأرشيف ورمز التحقق، ثم الختم من الخادم
create function private.letter_begin_issue(p_id uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare l public.letters; v_year smallint; v_seq int; v_ref text; v_doc uuid; v_code text; v_today date := (now() at time zone 'Asia/Gaza')::date;
begin
  select * into l from public.letters where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  if private.letter_access(p_id) is distinct from 'manage' then perform private.raise_error('forbidden', jsonb_build_object('permission', 'documents.manage')); end if;
  if l.status <> 'draft' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'letter_not_draft')); end if;
  if jsonb_array_length(l.body) = 0 then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('body'))); end if;
  if not exists (select 1 from public.letter_signers where letter_id = p_id) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('signers')));
  end if;
  v_year := extract(year from v_today)::smallint;
  perform pg_advisory_xact_lock(hashtext('archive:circular:' || v_year));
  select coalesce(max(seq), 0) + 1 into v_seq from public.archive_documents where category = 'circular' and doc_year = v_year;
  v_ref := v_year || '-ع' || lpad(v_seq::text, 3, '0');
  insert into public.archive_documents (category, doc_year, seq, ref_number, title, doc_date, summary, audience, file_key, file_name, file_size, file_mime, created_by)
  values ('circular', v_year, v_seq, v_ref, left(l.title || coalesce(' — ' || l.subject, ''), 200), v_today, l.subject, 'management',
          'letter-' || l.id || '.pending', v_ref || '.pdf', 1, 'application/pdf', (select auth.uid()))
  returning id into v_doc;
  v_code := (select string_agg(substr('ABCDEFGHIJKLMNOPQRSTUVWXYZ234567', (get_byte(b, i) % 32) + 1, 1), '')
               from (select extensions.gen_random_bytes(26) b) r, generate_series(0, 25) i);
  update public.letters set status = 'issuing', archive_id = v_doc, ref_number = v_ref, issued_on = v_today, verify_code = v_code where id = p_id;
  return jsonb_build_object('id', p_id, 'ref_number', v_ref);
end
$$;

create function private.letter_render_data(p_id uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('id', l.id, 'kind', l.kind, 'title', l.title, 'subject', l.subject, 'addressee', l.addressee, 'greeting', l.greeting,
    'body', l.body, 'closing', l.closing, 'issuer_line', l.issuer_line, 'status', l.status, 'ref_number', l.ref_number, 'issued_on', l.issued_on,
    'verify_code', l.verify_code,
    'signers', coalesce((select jsonb_agg(jsonb_build_object('name', s.name, 'title', s.title, 'signed_at', s.signed_at,
        'signature_key', case when s.signed_at is not null then (select g.signature_key from public.signatories g where g.user_id = s.user_id and g.active) end)
        order by s.position) from public.letter_signers s where s.letter_id = l.id), '[]'::jsonb))
  from public.letters l where l.id = p_id
$$;

create function private.finalize_letter(p_id uuid, p_file_key text, p_file_size int, p_sha text, p_seal text, p_key_id text, p_issued_at timestamptz, p_hijri text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare l public.letters;
begin
  select * into l from public.letters where id = p_id for update;
  if not found or l.status <> 'issuing' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'letter_not_issuing')); end if;
  update public.archive_documents set file_key = p_file_key, file_size = p_file_size where id = l.archive_id;
  update public.letters set status = 'issued', pdf_sha256 = p_sha, seal = p_seal, key_id = p_key_id, issued_at = p_issued_at, hijri_date = p_hijri
   where id = p_id returning * into l;
  return to_jsonb(l);
end
$$;

create function private.abort_letter_issue(p_id uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare l public.letters;
begin
  select * into l from public.letters where id = p_id for update;
  if not found or l.status <> 'issuing' then return; end if;
  update public.letters set status = 'draft', archive_id = null, ref_number = null, issued_on = null, verify_code = null where id = p_id;
  delete from public.archive_documents where id = l.archive_id;
end
$$;

-- ---------------------------------------------------------------- الإرسال تعميماً، والاطلاع، والإلغاء
create function private.send_letter(p_id uuid, p_centers uuid[], p_management boolean) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare l public.letters; v_amir uuid[] := private.my_amir_centers(); v_n int; v_mgr boolean := private.can_manage_documents('circular');
begin
  select * into l from public.letters where id = p_id;
  if not found then perform private.raise_error('not_found'); end if;
  if private.letter_access(p_id) is distinct from 'manage' then perform private.raise_error('forbidden', jsonb_build_object('permission', 'documents.manage')); end if;
  if l.status <> 'issued' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'letter_not_issued')); end if;
  -- أمير المراكز يرسل لمراكز مجموعته فقط
  if not v_mgr and exists (select 1 from unnest(coalesce(p_centers, '{}')) c where not (c = any (v_amir))) then
    perform private.raise_error('forbidden', jsonb_build_object('reason', 'center_not_in_group'));
  end if;
  insert into public.letter_recipients (letter_id, user_id, sent_by)
  select distinct p_id, u, (select auth.uid()) from (
    select m.user_id u from public.center_memberships m
     where m.active and m.role = 'center_supervisor' and m.center_id = any (coalesce(p_centers, '{}'))
    union
    select r.user_id from public.user_global_roles r where coalesce(p_management, false) and r.role in ('admin', 'general_supervisor', 'secretary')
  ) x join public.profiles p on p.id = x.u and p.active
  where x.u <> (select auth.uid())
  on conflict (letter_id, user_id) do nothing;
  get diagnostics v_n = row_count;
  perform private.notify(r.user_id, 'letter', case l.kind when 'circular' then 'تعميم جديد: ' else 'كتاب جديد: ' end || l.title,
                         coalesce(l.subject, l.ref_number), '/correspondence/circulars?letter=' || l.id, 'letter', l.id)
    from public.letter_recipients r where r.letter_id = p_id and r.read_at is null and r.sent_at > now() - interval '5 seconds';
  return jsonb_build_object('id', p_id, 'sent', v_n);
end
$$;

create function private.mark_letter_read(p_id uuid) returns void
language sql security definer set search_path = ''
as $$ update public.letter_recipients set read_at = now() where letter_id = p_id and user_id = (select auth.uid()) and read_at is null $$;

create function private.cancel_letter(p_id uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
begin
  if private.letter_access(p_id) is distinct from 'manage' then perform private.raise_error('forbidden', jsonb_build_object('permission', 'documents.manage')); end if;
  if coalesce(char_length(btrim(p_reason)), 0) < 3 then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('reason'))); end if;
  update public.letters set status = 'cancelled', cancelled_at = now(), cancel_reason = btrim(p_reason) where id = p_id and status = 'issued';
  if not found then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'letter_not_issued')); end if;
  return jsonb_build_object('id', p_id, 'cancelled', true);
end
$$;

-- ---------------------------------------------------------------- القراءة
create function private.letter_row(l public.letters, p_access text) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select to_jsonb(l) - 'seal' - 'pdf_sha256' - 'key_id' || jsonb_build_object(
    'access', p_access,
    'creator', (select full_name from public.profiles where id = l.created_by),
    'signers', coalesce((select jsonb_agg(jsonb_build_object('user_id', s.user_id, 'name', s.name, 'title', s.title, 'signed_at', s.signed_at,
        'has_signature', exists (select 1 from public.signatories g where g.user_id = s.user_id and g.active and g.signature_key is not null)) order by s.position)
      from public.letter_signers s where s.letter_id = l.id), '[]'::jsonb),
    'my_signature_pending', exists (select 1 from public.letter_signers s where s.letter_id = l.id and s.user_id = (select auth.uid()) and s.signed_at is null),
    'recipients', case when p_access = 'manage' then coalesce((select jsonb_agg(jsonb_build_object('name', p.full_name, 'read_at', r.read_at) order by p.full_name)
        from public.letter_recipients r join public.profiles p on p.id = r.user_id where r.letter_id = l.id), '[]'::jsonb) end,
    'my_read_at', (select r.read_at from public.letter_recipients r where r.letter_id = l.id and r.user_id = (select auth.uid())))
$$;

create function private.letters_list() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'can_write', private.can_write_letters(),
    'is_manager', private.can_manage_documents('circular'),
    'amir_centers', to_jsonb(private.my_amir_centers()),
    'letters', coalesce((select jsonb_agg(private.letter_row(l, private.letter_access(l.id)) order by l.created_at desc)
      from public.letters l where private.letter_access(l.id) is not null and (l.status <> 'draft' or private.letter_access(l.id) = 'manage'
        or exists (select 1 from public.letter_signers s where s.letter_id = l.id and s.user_id = (select auth.uid())))), '[]'::jsonb))
$$;

-- ---------------------------------------------------------------- خدمة (service_role): الرسم والتحقق والملف
create function private.verify_letter(p_code text) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('ref_number', l.ref_number, 'kind', l.kind, 'title', l.title, 'subject', l.subject, 'status', l.status,
    'issued_on', l.issued_on, 'issued_at', l.issued_at, 'hijri_date', l.hijri_date, 'cancel_reason', l.cancel_reason,
    'pdf_sha256', l.pdf_sha256, 'seal', l.seal, 'key_id', l.key_id,
    'signers', coalesce((select jsonb_agg(jsonb_build_object('name', s.name, 'title', s.title, 'signed', s.signed_at is not null) order by s.position)
      from public.letter_signers s where s.letter_id = l.id), '[]'::jsonb))
  from public.letters l where l.verify_code = p_code and l.status in ('issued', 'cancelled')
$$;
create function private.letter_file(p_id uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('file_key', d.file_key, 'file_name', d.file_name)
  from public.letters l join public.archive_documents d on d.id = l.archive_id
  where l.id = p_id and l.status in ('issued', 'cancelled') and private.letter_access(p_id) is not null
$$;

-- الأغلفة
create function public.save_letter(p_id uuid, p_kind text, p_title text, p_subject text, p_addressee text, p_greeting text, p_body jsonb, p_closing text, p_issuer_line text, p_signers jsonb)
returns jsonb language sql volatile security invoker set search_path = ''
as $$ select private.save_letter(p_id, p_kind, p_title, p_subject, p_addressee, p_greeting, p_body, p_closing, p_issuer_line, p_signers) $$;
create function public.sign_letter(p_id uuid) returns jsonb language sql volatile security invoker set search_path = '' as $$ select private.sign_letter(p_id) $$;
create function public.delete_letter(p_id uuid) returns jsonb language sql volatile security invoker set search_path = '' as $$ select private.delete_letter(p_id) $$;
create function public.letter_begin_issue(p_id uuid) returns jsonb language sql volatile security invoker set search_path = '' as $$ select private.letter_begin_issue(p_id) $$;
create function public.send_letter(p_id uuid, p_centers uuid[], p_management boolean) returns jsonb language sql volatile security invoker set search_path = '' as $$ select private.send_letter(p_id, p_centers, p_management) $$;
create function public.mark_letter_read(p_id uuid) returns void language sql volatile security invoker set search_path = '' as $$ select private.mark_letter_read(p_id) $$;
create function public.cancel_letter(p_id uuid, p_reason text) returns jsonb language sql volatile security invoker set search_path = '' as $$ select private.cancel_letter(p_id, p_reason) $$;
create function public.letters_list() returns jsonb language sql stable security invoker set search_path = '' as $$ select private.letters_list() $$;
create function public.letter_file(p_id uuid) returns jsonb language sql stable security invoker set search_path = '' as $$ select private.letter_file(p_id) $$;
create function public.admin_letter_render_data(p_id uuid) returns jsonb language sql stable security invoker set search_path = '' as $$ select private.letter_render_data(p_id) $$;
create function public.admin_finalize_letter(p_id uuid, p_file_key text, p_file_size int, p_sha text, p_seal text, p_key_id text, p_issued_at timestamptz, p_hijri text)
returns jsonb language sql volatile security invoker set search_path = '' as $$ select private.finalize_letter(p_id, p_file_key, p_file_size, p_sha, p_seal, p_key_id, p_issued_at, p_hijri) $$;
create function public.admin_abort_letter_issue(p_id uuid) returns void language sql volatile security invoker set search_path = '' as $$ select private.abort_letter_issue(p_id) $$;
create function public.admin_verify_letter(p_code text) returns jsonb language sql stable security invoker set search_path = '' as $$ select private.verify_letter(p_code) $$;

revoke all on function
  private.save_letter(uuid, text, text, text, text, text, jsonb, text, text, jsonb), private.sign_letter(uuid), private.delete_letter(uuid),
  private.letter_begin_issue(uuid), private.send_letter(uuid, uuid[], boolean), private.mark_letter_read(uuid), private.cancel_letter(uuid, text),
  private.letter_row(public.letters, text), private.letters_list(), private.letter_file(uuid),
  private.letter_render_data(uuid), private.finalize_letter(uuid, text, int, text, text, text, timestamptz, text), private.abort_letter_issue(uuid), private.verify_letter(text),
  public.save_letter(uuid, text, text, text, text, text, jsonb, text, text, jsonb), public.sign_letter(uuid), public.delete_letter(uuid),
  public.letter_begin_issue(uuid), public.send_letter(uuid, uuid[], boolean), public.mark_letter_read(uuid), public.cancel_letter(uuid, text),
  public.letters_list(), public.letter_file(uuid),
  public.admin_letter_render_data(uuid), public.admin_finalize_letter(uuid, text, int, text, text, text, timestamptz, text), public.admin_abort_letter_issue(uuid), public.admin_verify_letter(text)
  from public, anon, authenticated;
grant execute on function
  private.save_letter(uuid, text, text, text, text, text, jsonb, text, text, jsonb), private.sign_letter(uuid), private.delete_letter(uuid),
  private.letter_begin_issue(uuid), private.send_letter(uuid, uuid[], boolean), private.mark_letter_read(uuid), private.cancel_letter(uuid, text),
  private.letter_row(public.letters, text), private.letters_list(), private.letter_file(uuid),
  public.save_letter(uuid, text, text, text, text, text, jsonb, text, text, jsonb), public.sign_letter(uuid), public.delete_letter(uuid),
  public.letter_begin_issue(uuid), public.send_letter(uuid, uuid[], boolean), public.mark_letter_read(uuid), public.cancel_letter(uuid, text),
  public.letters_list(), public.letter_file(uuid)
  to authenticated;
grant execute on function
  private.letter_render_data(uuid), private.finalize_letter(uuid, text, int, text, text, text, timestamptz, text), private.abort_letter_issue(uuid), private.verify_letter(text),
  public.admin_letter_render_data(uuid), public.admin_finalize_letter(uuid, text, int, text, text, text, timestamptz, text), public.admin_abort_letter_issue(uuid), public.admin_verify_letter(text)
  to service_role;

-- ---------------------------------------------------------------- الموقّعون المحتملون بصفاتهم من الموقع
-- الصفة: صفة الموقّع المسجَّلة (شاشة الموقّعين)، وإلا لقب المنصب (مثل «أمير مراكز الدرداء»، «المشرف العام»)
create function private.letter_signer_options() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select case when private.can_write_letters() then coalesce(jsonb_agg(jsonb_build_object(
      'id', p.id, 'name', p.full_name,
      'title', coalesce((select g.title from public.signatories g where g.user_id = p.id and g.active), nullif(private.actor_title(p.id), 'المعتمِد'), ''),
      'has_signature', exists (select 1 from public.signatories g where g.user_id = p.id and g.active and g.signature_key is not null))
    order by p.full_name), '[]'::jsonb) end
  from public.profiles p
  where p.account_kind = 'staff' and p.active
    and (exists (select 1 from public.user_global_roles r where r.user_id = p.id)
         or exists (select 1 from public.signatories g where g.user_id = p.id and g.active)
         or exists (select 1 from public.center_memberships m where m.user_id = p.id and m.active and m.role = 'center_supervisor'))
$$;
create function public.letter_signer_options() returns jsonb language sql stable security invoker set search_path = '' as $$ select private.letter_signer_options() $$;
revoke all on function private.letter_signer_options(), public.letter_signer_options() from public, anon;
grant execute on function private.letter_signer_options(), public.letter_signer_options() to authenticated;
