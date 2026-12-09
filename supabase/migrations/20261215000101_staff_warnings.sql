-- D266 (spec/111): «تنبيه» و«لفت نظر» لموظف: يكتبهما من فوق المعلم لمن دونه، وتحت اسمه «بواسطة مدير مركزه»،
-- ويصلان للموظف ولمدير مركزه معاً. بيانات الموظف في letters.meta تبنيها القاعدة.
alter table public.letters drop constraint letters_kind_check;
alter table public.letters add constraint letters_kind_check check (kind in ('circular', 'letter', 'minutes', 'warning', 'attention'));

create function private.can_warn_anyone() returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.current_user_active() and (
    exists (select 1 from public.user_global_roles r where r.user_id = (select auth.uid())
             and r.role in ('admin', 'academy_director', 'general_supervisor', 'secretary', 'hifz_supervisor', 'courses_supervisor'))
    or exists (select 1 from public.center_group_amirs a where a.user_id = (select auth.uid()) and a.active)
    or exists (select 1 from public.center_memberships m where m.user_id = (select auth.uid()) and m.active and m.role = 'center_supervisor'))
$$;

-- للأدنى فقط: الإدارة العليا للجميع؛ ولا يوجّه غيرها لصاحب دور عام ولا لأمير مراكز
create function private.can_warn(p_actor uuid, p_target uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select p_actor is distinct from p_target
    and exists (select 1 from public.profiles t where t.id = p_target and t.account_kind = 'staff' and t.active)
    and (
      exists (select 1 from public.user_global_roles r where r.user_id = p_actor and r.role in ('admin', 'academy_director', 'general_supervisor', 'secretary'))
      or (
        not exists (select 1 from public.user_global_roles r where r.user_id = p_target
                     and r.role in ('admin', 'academy_director', 'general_supervisor', 'secretary', 'hifz_supervisor', 'courses_supervisor'))
        and not exists (select 1 from public.center_group_amirs a where a.user_id = p_target and a.active)
        and (
          -- مشرفا القسمين: مشرفو المراكز، ومعلمو قسم كل منهما
          (exists (select 1 from public.user_global_roles r where r.user_id = p_actor and r.role in ('hifz_supervisor', 'courses_supervisor'))
           and exists (select 1 from public.center_memberships m where m.user_id = p_target and m.active and m.role = 'center_supervisor' and m.amir_group_id is null))
          or exists (select 1 from public.user_global_roles r
                       join public.circle_teachers ct on ct.user_id = p_target and ct.valid_to is null
                       join public.circles c on c.id = ct.circle_id and c.active
                      where r.user_id = p_actor
                        and ((r.role = 'hifz_supervisor' and c.type = 'hifz') or (r.role = 'courses_supervisor' and c.type = 'course')))
          -- أمير المراكز: طاقم مراكز مجموعته
          or exists (select 1 from public.center_group_amirs a
                       join public.center_group_members gm on gm.group_id = a.group_id
                       join public.center_memberships m on m.center_id = gm.center_id and m.active
                      where a.user_id = p_actor and a.active and m.user_id = p_target)
          -- مشرف المركز: معلمو مركزه وموظفوه
          or exists (select 1 from public.center_memberships ma
                       join public.center_memberships mt on mt.center_id = ma.center_id and mt.active and mt.role in ('teacher', 'staff')
                      where ma.user_id = p_actor and ma.active and ma.role = 'center_supervisor' and ma.amir_group_id is null and mt.user_id = p_target)
        )
      )
    )
$$;

-- مراكز الموظف التي يوجَّه إليه من خلالها، و via: هل يُكتب «بواسطة مدير المركز» (لا إن كان هو أو الكاتب مديره)
create function private.warning_centers(p_actor uuid, p_target uuid, p_author uuid)
returns table (id uuid, name text, via boolean)
language sql stable security definer set search_path = ''
as $$
  select c.id, c.name,
    not exists (select 1 from public.center_memberships s where s.center_id = c.id and s.active and s.role = 'center_supervisor'
                  and s.amir_group_id is null and s.user_id in (p_target, p_author))
  from public.centers c
  where exists (select 1 from public.center_memberships m where m.center_id = c.id and m.user_id = p_target and m.active and m.amir_group_id is null)
    and (
      exists (select 1 from public.user_global_roles r where r.user_id = p_actor
               and r.role in ('admin', 'academy_director', 'general_supervisor', 'secretary', 'hifz_supervisor', 'courses_supervisor'))
      or exists (select 1 from public.center_group_amirs a join public.center_group_members gm on gm.group_id = a.group_id
                  where a.user_id = p_actor and a.active and gm.center_id = c.id)
      or exists (select 1 from public.center_memberships s where s.center_id = c.id and s.user_id = p_actor and s.active and s.role = 'center_supervisor'))
$$;

create function private.warning_meta(p_meta jsonb, p_author uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_me uuid := (select auth.uid());
  v_target uuid;
  v_wanted uuid;
  v_name text;
  c record;
begin
  begin
    v_target := nullif(p_meta ->> 'target_user_id', '')::uuid;
    v_wanted := nullif(p_meta ->> 'center_id', '')::uuid;
  exception when invalid_text_representation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('target')));
  end;
  if v_target is null then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('target'))); end if;
  if not private.can_warn(v_me, v_target) then perform private.raise_error('forbidden', jsonb_build_object('reason', 'target_out_of_hierarchy')); end if;
  select full_name into v_name from public.profiles where id = v_target;
  select w.id, w.name, w.via into c from private.warning_centers(v_me, v_target, p_author) w
   where v_wanted is null or w.id = v_wanted order by w.name limit 1;
  if v_wanted is not null and c.id is null then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('center')));
  end if;
  return jsonb_build_object('target_user_id', v_target, 'target_name', v_name,
    'center_id', c.id, 'via_center_name', case when c.via then c.name end);
end
$$;

create function private.letter_warning_targets() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select case when private.can_warn_anyone() then coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.full_name, 'honorific', p.honorific,
      'title', nullif(private.actor_title(p.id), 'المعتمِد'),
      'centers', coalesce((select jsonb_agg(jsonb_build_object('id', w.id, 'name', w.name, 'via', w.via) order by w.name)
                             from private.warning_centers((select auth.uid()), p.id, (select auth.uid())) w), '[]'::jsonb))
    order by p.full_name), '[]'::jsonb) else '[]'::jsonb end
  from public.profiles p where p.account_kind = 'staff' and p.active and private.can_warn((select auth.uid()), p.id)
$$;
create function public.letter_warning_targets() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.letter_warning_targets() $$;

revoke all on function private.can_warn_anyone(), private.can_warn(uuid, uuid), private.warning_centers(uuid, uuid, uuid), private.warning_meta(jsonb, uuid),
  private.letter_warning_targets(), public.letter_warning_targets() from public, anon;
grant execute on function private.can_warn_anyone(), private.letter_warning_targets(), public.letter_warning_targets() to authenticated;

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
    if coalesce(p_kind, 'circular') not in ('circular', 'letter', 'warning', 'attention') then
      perform private.raise_error('forbidden', jsonb_build_object('reason', 'kind_not_allowed'));
    end if;
    if exists (select 1 from jsonb_array_elements(coalesce(p_signers, '[]'::jsonb)) sg where (sg.value ->> 'user_id') is distinct from (select auth.uid())::text) then
      perform private.raise_error('forbidden', jsonb_build_object('reason', 'signers_self_only'));
    end if;
  end if;
  -- D266: التنبيه ولفت النظر لموظف دون الكاتب، وبياناته تبنيها القاعدة؛ ولا يتحول أحدهما كتاباً (تطبيق لا يعرف النوع)
  if l.kind in ('warning', 'attention') and coalesce(p_kind, l.kind) not in ('warning', 'attention') then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'kind_locked'));
  end if;
  if coalesce(p_kind, l.kind) in ('warning', 'attention') then
    p_meta := private.warning_meta(p_meta, coalesce(l.created_by, (select auth.uid())));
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
$function$;

CREATE OR REPLACE FUNCTION private.send_letter(p_id uuid, p_centers uuid[], p_management boolean, p_users uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare l public.letters; v_amir uuid[] := private.my_amir_centers(); v_n int; v_mgr boolean := private.can_manage_documents('circular');
begin
  select * into l from public.letters where id = p_id;
  if not found then perform private.raise_error('not_found'); end if;
  if private.letter_access(p_id) is distinct from 'manage' then perform private.raise_error('forbidden', jsonb_build_object('permission', 'documents.manage')); end if;
  if l.status <> 'issued' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'letter_not_issued')); end if;
  if l.kind in ('warning', 'attention') then
    -- D266: المستلمان ثابتان: الموظف المعني، ومدير مركزه إن كُتب «بواسطته»؛ ولا يُلتفت لغيرهما
    p_centers := '{}';
    p_management := false;
    p_users := array(
      select (l.meta ->> 'target_user_id')::uuid
      union
      select m.user_id from public.center_memberships m
       where l.meta ->> 'via_center_name' is not null and m.center_id = (l.meta ->> 'center_id')::uuid
         and m.active and m.role = 'center_supervisor' and m.amir_group_id is null);
  else
    -- أمير المراكز يرسل لمراكز مجموعته فقط
    if not v_mgr and cardinality(v_amir) > 0 and exists (select 1 from unnest(coalesce(p_centers, '{}')) c where not (c = any (v_amir))) then
      perform private.raise_error('forbidden', jsonb_build_object('reason', 'center_not_in_group'));
    end if;
    -- D155: كل مستلم بالتسلسل الإداري
    if exists (
      select 1 from (
        select m.user_id u from public.center_memberships m
         where m.active and m.role = 'center_supervisor' and m.center_id = any (coalesce(p_centers, '{}'))
        union
        select r.user_id from public.user_global_roles r where coalesce(p_management, false) and r.role in ('admin', 'academy_director', 'general_supervisor', 'secretary')
        union
        select u from unnest(coalesce(p_users, '{}')) u
      ) x join public.profiles p on p.id = x.u and p.active
      where x.u <> (select auth.uid()) and not private.letter_can_address((select auth.uid()), x.u)) then
      perform private.raise_error('forbidden', jsonb_build_object('reason', 'recipient_out_of_hierarchy'));
    end if;
  end if;
  insert into public.letter_recipients (letter_id, user_id, sent_by)
  select distinct p_id, u, (select auth.uid()) from (
    select m.user_id u from public.center_memberships m
     where m.active and m.role = 'center_supervisor' and m.center_id = any (coalesce(p_centers, '{}'))
    union
    select r.user_id from public.user_global_roles r where coalesce(p_management, false) and r.role in ('admin', 'academy_director', 'general_supervisor', 'secretary')
    union
    select u from unnest(coalesce(p_users, '{}')) u
  ) x join public.profiles p on p.id = x.u and p.active
  where x.u <> (select auth.uid())
  on conflict (letter_id, user_id) do nothing;
  get diagnostics v_n = row_count;
  perform private.notify(r.user_id, 'letter', case l.kind when 'circular' then 'تعميم جديد: ' when 'minutes' then 'محضر اجتماع: ' when 'warning' then 'تنبيه جديد: ' when 'attention' then 'لفت نظر: ' else 'كتاب جديد: ' end || l.title,
                         coalesce(l.subject, l.ref_number), '/correspondence/read/' || l.id, 'letter', l.id)
    from public.letter_recipients r where r.letter_id = p_id and r.read_at is null and r.sent_at > now() - interval '5 seconds';
  return jsonb_build_object('id', p_id, 'sent', v_n);
end
$function$;

create or replace function private.letter_light(l public.letters) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('id', l.id, 'kind', l.kind, 'title', l.title, 'subject', l.subject, 'status', l.status, 'ref_number', l.ref_number,
    'issued_on', l.issued_on, 'verify_code', l.verify_code, 'cancel_reason', l.cancel_reason, 'created_at', l.created_at,
    'meeting_date', l.meta ->> 'meeting_date', 'target_name', l.meta ->> 'target_name',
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
                        and l.kind = any (case p_group when 'minutes' then array['minutes'] else array['circular', 'letter', 'warning', 'attention'] end)),
    'to_sign', (select count(*) from public.letter_signers s join public.letters l on l.id = s.letter_id
                 where s.user_id = (select auth.uid()) and s.signed_at is null and l.status = 'draft' and l.signing_requested_at is not null
                   and l.kind = any (case p_group when 'minutes' then array['minutes'] else array['circular', 'letter', 'warning', 'attention'] end)),
    'can_write', case p_group when 'minutes' then private.can_write_letters() and not private.letter_hierarchy_only() else private.can_write_letters() end,
    'hierarchy_only', private.letter_hierarchy_only(),
    'can_circular', private.can_send_circular(),
    'can_warn', private.can_warn_anyone(),
    'is_manager', private.can_manage_documents('circular'),
    'amir_centers', to_jsonb(private.my_amir_centers()))
$function$;

create or replace function private.letters_page(p_group text, p_tab text, p_q text, p_limit int, p_offset int) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_me uuid := (select auth.uid());
  v_mgr boolean := private.can_manage_documents('circular');
  v_kinds text[] := case p_group when 'minutes' then array['minutes'] else array['circular', 'letter', 'warning', 'attention'] end;
  v_q text := nullif(btrim(coalesce(p_q, '')), '');
  v_lim int := least(greatest(coalesce(p_limit, 20), 1), 50);
  v_rows jsonb;
begin
  if not private.current_user_active() then return jsonb_build_object('items', '[]'::jsonb, 'has_more', false); end if;
  select coalesce(jsonb_agg(private.letter_light(x.l) order by x.sort_at desc), '[]'::jsonb) into v_rows
  from (
    select l, coalesce(l.issued_at, l.created_at) as sort_at
    from public.letters l
    where l.kind = any (v_kinds)
      and (v_q is null or private.norm_ar_name(l.title) ilike '%' || private.norm_ar_name(v_q) || '%'
           or private.norm_ar_name(l.subject) ilike '%' || private.norm_ar_name(v_q) || '%' or l.ref_number ilike '%' || v_q || '%')
      and case p_tab
        when 'inbox' then l.status = 'issued' and exists (select 1 from public.letter_recipients r where r.letter_id = l.id and r.user_id = v_me)
        when 'outbox' then l.status in ('issued', 'issuing') and (v_mgr or l.created_by = v_me)
        -- المحاضر: الصادرة والواردة معاً
        when 'issued' then l.status in ('issued', 'issuing') and (v_mgr or l.created_by = v_me
          or exists (select 1 from public.letter_recipients r where r.letter_id = l.id and r.user_id = v_me))
        when 'drafts' then l.status = 'draft' and (v_mgr or l.created_by = v_me or exists (select 1 from public.letter_signers s where s.letter_id = l.id and s.user_id = v_me))
        when 'cancelled' then l.status = 'cancelled' and (v_mgr or l.created_by = v_me
          or exists (select 1 from public.letter_recipients r where r.letter_id = l.id and r.user_id = v_me))
        else false end
    order by coalesce(l.issued_at, l.created_at) desc
    limit v_lim + 1 offset greatest(coalesce(p_offset, 0), 0)
  ) x;
  return jsonb_build_object(
    'items', coalesce((select jsonb_agg(e) from (select e from jsonb_array_elements(v_rows) with ordinality t(e, n) where n <= v_lim order by n) z), '[]'::jsonb),
    'has_more', jsonb_array_length(v_rows) > v_lim);
end
$$;
