-- D161 (spec/66 س-أ ب-6، ب-7): كتاب المعلم بلا «جهة إصدار» (المُصدِر هو المعلم)، والتعميم لمن يملك circulars.send فعلاً.
-- سُحبت circulars.send من دور المعلم بمراجعة في شاشة الصلاحيات (D160: role_permission_overrides بنمط revoke)،
-- فيعيدها مدير النظام من الشاشة نفسها («الافتراضي» أو «منح») دون تعديل ملفات البذور المطبَّقة.

create function private.can_send_circular() returns boolean
language sql stable security definer set search_path = '' as $$
  select private.current_user_active()
     and private.effective_permissions_of((select auth.uid())) @> '[{"permission": "circulars.send"}]'::jsonb
$$;
revoke all on function private.can_send_circular() from public, anon;
grant execute on function private.can_send_circular() to authenticated;

insert into public.role_permission_overrides (role, permission, mode, scope, note, updated_by)
values ('teacher', 'circulars.send', 'revoke', null, 'D161: المعلم يكتب كتاباً بالتسلسل ولا يصدر تعميماً (بطلب المالك 2026-11-23)', '00000000-0000-0000-0000-000000000000')
on conflict (role, permission) do update set mode = 'revoke', scope = null, note = excluded.note, updated_at = now();

CREATE OR REPLACE FUNCTION private.save_letter(p_id uuid, p_kind text, p_title text, p_subject text, p_addressee text, p_greeting text, p_body jsonb, p_closing text, p_issuer_line text, p_signers jsonb, p_meta jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$

;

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
                 where s.user_id = (select auth.uid()) and s.signed_at is null and l.status = 'draft'
                   and l.kind = any (case p_group when 'minutes' then array['minutes'] else array['circular', 'letter'] end)),
    'can_write', case p_group when 'minutes' then private.can_write_letters() and not private.letter_hierarchy_only() else private.can_write_letters() end,
    'hierarchy_only', private.letter_hierarchy_only(),
    'can_circular', private.can_send_circular(),
    'is_manager', private.can_manage_documents('circular'),
    'amir_centers', to_jsonb(private.my_amir_centers()))
$function$

;
