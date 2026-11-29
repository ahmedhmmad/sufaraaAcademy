-- D205: لا إشعار للموقّعين عند حفظ المسودة؛ الإشعار عند «إرسال للتوقيع» فقط (بطلب المالك 2026-11-29).
-- التعديل بعد الإرسال يُشعر الموقّعين «للعلم» ويُسقط التوقيعات وحالة الإرسال. الإصدار (طباعة واعتماد) لا يشترط التوقيع.
alter table public.letters add column signing_requested_at timestamptz;

CREATE OR REPLACE FUNCTION private.save_letter(p_id uuid, p_kind text, p_title text, p_subject text, p_addressee text, p_greeting text, p_body jsonb, p_closing text, p_issuer_line text, p_signers jsonb, p_meta jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare l public.letters; x jsonb; v_pos int := 0; v_uid uuid; v_name text; v_was_sent boolean := false; v_old uuid[] := '{}'; v_new uuid[] := '{}';
begin
  if p_id is null then
    if not private.can_write_letters() then perform private.raise_error('forbidden', jsonb_build_object('permission', 'documents.manage')); end if;
  else
    select * into l from public.letters where id = p_id for update;
    if not found then perform private.raise_error('not_found'); end if;
    if private.letter_access(p_id) is distinct from 'manage' then perform private.raise_error('forbidden', jsonb_build_object('permission', 'documents.manage')); end if;
    if l.status <> 'draft' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'letter_not_draft')); end if;
    v_was_sent := l.signing_requested_at is not null;
    select coalesce(array_agg(user_id), '{}') into v_old from public.letter_signers where letter_id = p_id;
  end if;
  -- D155: من يكتب بالتسلسل لا يكتب محضراً، ويوقّع كتابه بنفسه فقط
  -- D161 ب-7: التعميم لمن يملك circulars.send فعلاً (شاشة الصلاحيات D160 تمنحها أو تسحبها)
  if p_kind = 'circular' and not private.can_send_circular() then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'circulars.send'));
  end if;
  -- D161 ب-6: من يكتب بالتسلسل هو المُصدِر نفسه، فلا «جهة إصدار»
  if private.letter_hierarchy_only() then
    p_issuer_line := null;
  end if;
  if private.letter_hierarchy_only() then
    if coalesce(p_kind, 'circular') not in ('circular', 'letter') then
      perform private.raise_error('forbidden', jsonb_build_object('reason', 'kind_not_allowed'));
    end if;
    if exists (select 1 from jsonb_array_elements(coalesce(p_signers, '[]'::jsonb)) sg where (sg.value ->> 'user_id') is distinct from (select auth.uid())::text) then
      perform private.raise_error('forbidden', jsonb_build_object('reason', 'signers_self_only'));
    end if;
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
        closing = nullif(btrim(p_closing), ''), issuer_line = nullif(btrim(p_issuer_line), ''), meta = coalesce(p_meta, '{}'::jsonb), updated_at = now(), signing_requested_at = null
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
    v_new := v_new || v_uid;
  end loop;
  -- D205: المسودة لا تُشعر أحداً. إن كانت أُرسلت للتوقيع ثم عُدّلت: إشعار «للعلم» للموقّعين (القدامى والحاليين)،
  -- وتسقط التوقيعات وحالة «أُرسل للتوقيع»، فيعيد المُعِدّ الإرسال بعد التعديل.
  if v_was_sent then
    for v_uid in select distinct u from unnest(v_old || v_new) u where u <> (select auth.uid()) loop
      perform private.notify(v_uid, 'letter_edited', 'تم تعديل ' || case l.kind when 'minutes' then 'المحضر: ' else 'الكتاب: ' end || l.title,
        'للعلم: عُدّل النص وأُلغيت التوقيعات السابقة؛ سيصلك إشعار آخر حين يُعاد إرساله للتوقيع',
        case l.kind when 'minutes' then '/correspondence/minutes?tab=drafts' else '/correspondence/circulars?tab=drafts' end, 'letter', l.id);
    end loop;
  end if;
  return to_jsonb(l);
end
$function$

;

create function private.request_letter_signing(p_id uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare l public.letters; s record;
begin
  select * into l from public.letters where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  if private.letter_access(p_id) is distinct from 'manage' then perform private.raise_error('forbidden', jsonb_build_object('permission', 'documents.manage')); end if;
  if l.status <> 'draft' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'letter_not_draft')); end if;
  if l.signing_requested_at is not null then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'signing_already_requested')); end if;
  if jsonb_array_length(l.body) = 0 or not exists (select 1 from public.letter_signers where letter_id = p_id) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('body', 'signers')));
  end if;
  update public.letters set signing_requested_at = now() where id = p_id;
  for s in select user_id from public.letter_signers where letter_id = p_id and user_id <> (select auth.uid()) loop
    perform private.notify(s.user_id, 'letter_sign', case l.kind when 'minutes' then 'محضر بانتظار توقيعك: ' else 'كتاب بانتظار توقيعك: ' end || l.title, l.subject,
      case l.kind when 'minutes' then '/correspondence/minutes?tab=drafts' else '/correspondence/circulars?tab=drafts' end, 'letter', l.id);
  end loop;
  return jsonb_build_object('id', p_id, 'signing_requested', true);
end
$$;
create function public.request_letter_signing(p_id uuid) returns jsonb language sql volatile security invoker set search_path = '' as $$ select private.request_letter_signing(p_id) $$;
revoke all on function private.request_letter_signing(uuid), public.request_letter_signing(uuid) from public, anon;
grant execute on function private.request_letter_signing(uuid), public.request_letter_signing(uuid) to authenticated;

-- الاعتماد بالتوقيع لا يكون قبل «إرسال للتوقيع»
create or replace function private.sign_letter(p_id uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare l public.letters;
begin
  select * into l from public.letters where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  if l.status <> 'draft' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'letter_not_draft')); end if;
  if l.signing_requested_at is null then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'signing_not_requested')); end if;
  update public.letter_signers set signed_at = now() where letter_id = p_id and user_id = (select auth.uid()) and signed_at is null;
  if not exists (select 1 from public.letter_signers where letter_id = p_id and user_id = (select auth.uid())) then
    perform private.raise_error('forbidden', jsonb_build_object('reason', 'not_letter_signer'));
  end if;
  return jsonb_build_object('id', p_id, 'signed', true);
end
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
    'my_signature_pending', exists (select 1 from public.letter_signers s where s.letter_id = l.id and s.user_id = (select auth.uid()) and s.signed_at is null and l.signing_requested_at is not null),
    'signing_requested_at', l.signing_requested_at,
    'recipients_total', (select count(*) from public.letter_recipients r where r.letter_id = l.id),
    'recipients_read', (select count(*) from public.letter_recipients r where r.letter_id = l.id and r.read_at is not null),
    'to_me', exists (select 1 from public.letter_recipients r where r.letter_id = l.id and r.user_id = (select auth.uid())),
    'my_read_at', (select r.read_at from public.letter_recipients r where r.letter_id = l.id and r.user_id = (select auth.uid())))
$$;

CREATE OR REPLACE FUNCTION private.letters_counts(p_group text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select jsonb_build_object(
    'inbox_unread', (select count(*) from public.letter_recipients r join public.letters l on l.id = r.letter_id
                      where r.user_id = (select auth.uid()) and r.read_at is null and l.status = 'issued'
                        and l.kind = any (case p_group when 'minutes' then array['minutes'] else array['circular', 'letter'] end)),
    'to_sign', (select count(*) from public.letter_signers s join public.letters l on l.id = s.letter_id
                 where s.user_id = (select auth.uid()) and s.signed_at is null and l.status = 'draft' and l.signing_requested_at is not null
                   and l.kind = any (case p_group when 'minutes' then array['minutes'] else array['circular', 'letter'] end)),
    'can_write', case p_group when 'minutes' then private.can_write_letters() and not private.letter_hierarchy_only() else private.can_write_letters() end,
    'hierarchy_only', private.letter_hierarchy_only(),
    'can_circular', private.can_send_circular(),
    'is_manager', private.can_manage_documents('circular'),
    'amir_centers', to_jsonb(private.my_amir_centers()))
$function$
;
