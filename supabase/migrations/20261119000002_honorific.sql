-- spec/45 (D127، بطلب المالك 2026-11-19): «اللقب» قبل الاسم في الرسميات فقط (الشيخ، أ.، د.، م.…)، والاسم يبقى نظيفاً للبحث والكشوف.
-- المستند يحفظ اللقب لحظة كتابته، فتغييره لاحقاً لا يغيّر ما صدر.
alter table public.profiles add column honorific text check (char_length(honorific) between 1 and 30 and honorific !~ '[0-9٠-٩]');
alter table public.letter_signers add column honorific text check (char_length(honorific) between 1 and 30);

-- يضبطه الموظف لنفسه، أو من يملك إدارة الطاقم في أحد مراكزه (أو عامة)
create function private.set_honorific(p_user uuid, p_value text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare v text := nullif(btrim(coalesce(p_value, '')), '');
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  if p_user is distinct from (select auth.uid()) and not (private.has_permission('staff.manage', null)
       or exists (select 1 from public.center_memberships m where m.user_id = p_user and m.active and private.has_permission('staff.manage', m.center_id))) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'staff.manage'));
  end if;
  if not exists (select 1 from public.profiles where id = p_user and account_kind = 'staff') then perform private.raise_error('not_found'); end if;
  begin
    update public.profiles set honorific = v where id = p_user;
  exception when check_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('honorific')));
  end;
  return jsonb_build_object('honorific', v);
end
$$;
create function public.set_honorific(p_user uuid, p_value text) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.set_honorific(p_user, p_value) $$;
revoke all on function private.set_honorific(uuid, text), public.set_honorific(uuid, text) from public, anon;
grant execute on function private.set_honorific(uuid, text), public.set_honorific(uuid, text) to authenticated;

-- الشهادات: لقب كل موقّع يُحفظ في نسخة القالب عند طلب الشهادة
create function private.certificate_snapshot_honorific() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.template_snapshot ? 'signatories' then
    new.template_snapshot := jsonb_set(new.template_snapshot, '{signatories}', coalesce((
      select jsonb_agg(case when sg ? 'honorific' then sg else sg || jsonb_build_object('honorific', p.honorific) end order by o)
        from jsonb_array_elements(new.template_snapshot -> 'signatories') with ordinality t(sg, o)
        left join public.profiles p on p.id = nullif(sg ->> 'user_id', '')::uuid), '[]'::jsonb));
  end if;
  return new;
end
$$;
create trigger trg_snapshot_honorific before insert or update of template_snapshot on public.certificates for each row execute function private.certificate_snapshot_honorific();
revoke all on function private.certificate_snapshot_honorific() from public, anon, authenticated;

-- قائمة الموقّعين للمحرّر: باللقب
create or replace function private.letter_signer_options() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select case when private.can_write_letters() then coalesce(jsonb_agg(jsonb_build_object(
      'id', p.id, 'name', p.full_name, 'honorific', p.honorific,
      'title', coalesce((select g.title from public.signatories g where g.user_id = p.id and g.active), nullif(private.actor_title(p.id), 'المعتمِد'), ''),
      'has_signature', private.signature_key_of(p.id) is not null)
    order by p.full_name), '[]'::jsonb) end
  from public.profiles p
  where p.account_kind = 'staff' and p.active
    and (exists (select 1 from public.user_global_roles r where r.user_id = p.id)
         or exists (select 1 from public.signatories g where g.user_id = p.id and g.active)
         or exists (select 1 from public.center_memberships m where m.user_id = p.id and m.active and m.role = 'center_supervisor'))
$$;

-- حفظ الكتاب/المحضر: لقب كل موقّع من خانته في المحرّر، وإلا من ملفه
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
  if p_body is null or jsonb_typeof(p_body) <> 'array' or exists (
       select 1 from jsonb_array_elements(p_body) b where coalesce(b ->> 't', '') not in ('h', 'p', 'li') or char_length(coalesce(b ->> 'x', '')) > 4000) then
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

-- الرسم والقوائم والتحقق: اللقب مع كل موقّع
create or replace function private.letter_render_data(p_id uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('id', l.id, 'kind', l.kind, 'title', l.title, 'subject', l.subject, 'addressee', l.addressee, 'greeting', l.greeting,
    'body', l.body, 'closing', l.closing, 'issuer_line', l.issuer_line, 'status', l.status, 'ref_number', l.ref_number, 'issued_on', l.issued_on,
    'verify_code', l.verify_code, 'meta', l.meta,
    'signers', coalesce((select jsonb_agg(jsonb_build_object('user_id', s.user_id, 'name', s.name, 'honorific', s.honorific, 'title', s.title, 'signed_at', s.signed_at,
        'signature_key', case when s.signed_at is not null then private.signature_key_of(s.user_id) end)
        order by s.position) from public.letter_signers s where s.letter_id = l.id), '[]'::jsonb))
  from public.letters l where l.id = p_id
$$;

create or replace function private.letter_row(l public.letters, p_access text) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select to_jsonb(l) - 'seal' - 'pdf_sha256' - 'key_id' || jsonb_build_object(
    'access', p_access,
    'creator', (select full_name from public.profiles where id = l.created_by),
    'signers', coalesce((select jsonb_agg(jsonb_build_object('user_id', s.user_id, 'name', s.name, 'honorific', s.honorific, 'title', s.title, 'signed_at', s.signed_at,
        'has_signature', private.signature_key_of(s.user_id) is not null) order by s.position)
      from public.letter_signers s where s.letter_id = l.id), '[]'::jsonb),
    'my_signature_pending', exists (select 1 from public.letter_signers s where s.letter_id = l.id and s.user_id = (select auth.uid()) and s.signed_at is null),
    'recipients', case when p_access = 'manage' then coalesce((select jsonb_agg(jsonb_build_object('name', p.full_name, 'read_at', r.read_at) order by p.full_name)
        from public.letter_recipients r join public.profiles p on p.id = r.user_id where r.letter_id = l.id), '[]'::jsonb) end,
    'my_read_at', (select r.read_at from public.letter_recipients r where r.letter_id = l.id and r.user_id = (select auth.uid())))
$$;

create or replace function private.letter_light(l public.letters) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('id', l.id, 'kind', l.kind, 'title', l.title, 'subject', l.subject, 'status', l.status, 'ref_number', l.ref_number,
    'issued_on', l.issued_on, 'verify_code', l.verify_code, 'cancel_reason', l.cancel_reason, 'created_at', l.created_at,
    'meeting_date', l.meta ->> 'meeting_date',
    'access', private.letter_access(l.id),
    'creator', (select full_name from public.profiles where id = l.created_by),
    'signers', coalesce((select jsonb_agg(jsonb_build_object('user_id', s.user_id, 'name', s.name, 'honorific', s.honorific, 'title', s.title, 'signed_at', s.signed_at) order by s.position)
      from public.letter_signers s where s.letter_id = l.id), '[]'::jsonb),
    'my_signature_pending', exists (select 1 from public.letter_signers s where s.letter_id = l.id and s.user_id = (select auth.uid()) and s.signed_at is null),
    'recipients_total', (select count(*) from public.letter_recipients r where r.letter_id = l.id),
    'recipients_read', (select count(*) from public.letter_recipients r where r.letter_id = l.id and r.read_at is not null),
    'to_me', exists (select 1 from public.letter_recipients r where r.letter_id = l.id and r.user_id = (select auth.uid())),
    'my_read_at', (select r.read_at from public.letter_recipients r where r.letter_id = l.id and r.user_id = (select auth.uid())))
$$;

create or replace function private.verify_letter(p_code text) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('ref_number', l.ref_number, 'kind', l.kind, 'title', l.title, 'subject', l.subject, 'status', l.status,
    'issued_on', l.issued_on, 'issued_at', l.issued_at, 'hijri_date', l.hijri_date, 'cancel_reason', l.cancel_reason,
    'pdf_sha256', l.pdf_sha256, 'seal', l.seal, 'key_id', l.key_id,
    'signers', coalesce((select jsonb_agg(jsonb_build_object('name', s.name, 'honorific', s.honorific, 'title', s.title, 'signed', s.signed_at is not null) order by s.position)
      from public.letter_signers s where s.letter_id = l.id), '[]'::jsonb))
  from public.letters l where l.verify_code = p_code and l.status in ('issued', 'cancelled')
$$;

-- معاينة الشهادة قبل الموافقة: باللقب كذلك
create or replace function private.certificate_signers(p_cert uuid, p_signatories uuid[], p_supervisor boolean, p_teacher boolean) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', g.id, 'user_id', g.user_id, 'title', g.title, 'name', p.full_name, 'honorific', p.honorific) order by g.rank), '[]'::jsonb)
    from (
      select distinct on (x.id) x.id, x.user_id, x.title, x.rank from (
        select s.id, s.user_id, s.title, 1 as rank from public.signatories s where s.active and s.id = any (coalesce(p_signatories, '{}'))
        union all
        select s.id, s.user_id, s.title, 2 from public.signatories s join public.certificates c on c.id = p_cert
          join public.center_memberships m on m.user_id = s.user_id and m.center_id = c.center_id and m.role = 'center_supervisor' and m.active
         where s.active and coalesce(p_supervisor, false)
        union all
        select s.id, s.user_id, s.title, 3 from public.signatories s join public.certificates c on c.id = p_cert
          join public.exams e on e.id = c.related_entity_id or (c.related_entity_type = 'course' and e.course_id = c.related_entity_id)
          join public.circle_teachers t on t.circle_id = e.circle_id and t.user_id = s.user_id and t.kind = 'main' and t.valid_to is null
         where s.active and coalesce(p_teacher, false)
      ) x order by x.id, x.rank
    ) g join public.profiles p on p.id = g.user_id
$$;
