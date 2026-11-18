-- spec/43 (بطلب المالك 2026-11-18): كتابة محاضر الاجتماعات بطريقة الكتب نفسها، وصفحتا التعاميم والمحاضر بتبويبات تُحمَّل
-- كلٌّ وحده بصفحات من 20: الواردة، والصادرة، والمسودات والتوقيع، والملغاة (والأرشيف المرفوع كما هو). وأعداد التبويبات باستعلام خفيف.
alter table public.letters drop constraint letters_kind_check;
alter table public.letters add constraint letters_kind_check check (kind in ('circular', 'letter', 'minutes'));
-- حقول المحضر: التاريخ والوقت والمكان والحاضرون والمعتذرون وجدول الأعمال والقرارات
alter table public.letters add column meta jsonb not null default '{}' check (jsonb_typeof(meta) = 'object');
create index letters_kind_status_idx on public.letters (kind, status, created_at desc);
create index letter_recipients_user_idx on public.letter_recipients (user_id, read_at);
create index letter_signers_user_idx on public.letter_signers (user_id) where signed_at is null;

drop function public.save_letter(uuid, text, text, text, text, text, jsonb, text, text, jsonb);
drop function private.save_letter(uuid, text, text, text, text, text, jsonb, text, text, jsonb);
create function private.save_letter(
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
      insert into public.letter_signers (letter_id, user_id, position, name, title) values (l.id, v_uid, v_pos, v_name, btrim(x ->> 'title'));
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
create function public.save_letter(p_id uuid, p_kind text, p_title text, p_subject text, p_addressee text, p_greeting text, p_body jsonb, p_closing text, p_issuer_line text, p_signers jsonb, p_meta jsonb)
returns jsonb language sql volatile security invoker set search_path = ''
as $$ select private.save_letter(p_id, p_kind, p_title, p_subject, p_addressee, p_greeting, p_body, p_closing, p_issuer_line, p_signers, p_meta) $$;

create or replace function private.letter_begin_issue(p_id uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare l public.letters; v_cat text; v_year smallint; v_seq int; v_ref text; v_doc uuid; v_code text; v_today date := (now() at time zone 'Asia/Gaza')::date;
begin
  select * into l from public.letters where id = p_id for update;
  if not found then perform private.raise_error('not_found'); end if;
  if private.letter_access(p_id) is distinct from 'manage' then perform private.raise_error('forbidden', jsonb_build_object('permission', 'documents.manage')); end if;
  if l.status <> 'draft' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'letter_not_draft')); end if;
  if jsonb_array_length(l.body) = 0 then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('body'))); end if;
  if not exists (select 1 from public.letter_signers where letter_id = p_id) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('signers')));
  end if;
  v_cat := case l.kind when 'minutes' then 'minutes' else 'circular' end;
  v_year := extract(year from v_today)::smallint;
  perform pg_advisory_xact_lock(hashtext('archive:' || v_cat || ':' || v_year));
  select coalesce(max(seq), 0) + 1 into v_seq from public.archive_documents where category = v_cat and doc_year = v_year;
  v_ref := v_year || case v_cat when 'minutes' then '-م' else '-ع' end || lpad(v_seq::text, 3, '0');
  insert into public.archive_documents (category, doc_year, seq, ref_number, title, doc_date, summary, audience, file_key, file_name, file_size, file_mime, created_by)
  values (v_cat, v_year, v_seq, v_ref, left(l.title || coalesce(' — ' || l.subject, ''), 200), v_today, l.subject, 'management',
          'letter-' || l.id || '.pending', v_ref || '.pdf', 1, 'application/pdf', (select auth.uid()))
  returning id into v_doc;
  v_code := (select string_agg(substr('ABCDEFGHIJKLMNOPQRSTUVWXYZ234567', (get_byte(b, i) % 32) + 1, 1), '')
               from (select extensions.gen_random_bytes(26) b) r, generate_series(0, 25) i);
  update public.letters set status = 'issuing', archive_id = v_doc, ref_number = v_ref, issued_on = v_today, verify_code = v_code where id = p_id;
  return jsonb_build_object('id', p_id, 'ref_number', v_ref);
end
$$;

create or replace function private.letter_render_data(p_id uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('id', l.id, 'kind', l.kind, 'title', l.title, 'subject', l.subject, 'addressee', l.addressee, 'greeting', l.greeting,
    'body', l.body, 'closing', l.closing, 'issuer_line', l.issuer_line, 'status', l.status, 'ref_number', l.ref_number, 'issued_on', l.issued_on,
    'verify_code', l.verify_code, 'meta', l.meta,
    'signers', coalesce((select jsonb_agg(jsonb_build_object('name', s.name, 'title', s.title, 'signed_at', s.signed_at,
        'signature_key', case when s.signed_at is not null then (select g.signature_key from public.signatories g where g.user_id = s.user_id and g.active) end)
        order by s.position) from public.letter_signers s where s.letter_id = l.id), '[]'::jsonb))
  from public.letters l where l.id = p_id
$$;

drop function public.send_letter(uuid, uuid[], boolean);
drop function private.send_letter(uuid, uuid[], boolean);
create function private.send_letter(p_id uuid, p_centers uuid[], p_management boolean, p_users uuid[]) returns jsonb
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
    union
    select u from unnest(coalesce(p_users, '{}')) u
  ) x join public.profiles p on p.id = x.u and p.active
  where x.u <> (select auth.uid())
  on conflict (letter_id, user_id) do nothing;
  get diagnostics v_n = row_count;
  perform private.notify(r.user_id, 'letter', case l.kind when 'circular' then 'تعميم جديد: ' when 'minutes' then 'محضر اجتماع: ' else 'كتاب جديد: ' end || l.title,
                         coalesce(l.subject, l.ref_number), case l.kind when 'minutes' then '/correspondence/minutes?tab=inbox' else '/correspondence/circulars?tab=inbox' end, 'letter', l.id)
    from public.letter_recipients r where r.letter_id = p_id and r.read_at is null and r.sent_at > now() - interval '5 seconds';
  return jsonb_build_object('id', p_id, 'sent', v_n);
end
$$;
create function public.send_letter(p_id uuid, p_centers uuid[], p_management boolean, p_users uuid[]) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.send_letter(p_id, p_centers, p_management, p_users) $$;

-- ---------------------------------------------------------------- قوائم التبويبات بصفحات (حقول مختصرة، بلا نص الكتاب)
-- p_group: 'letters' (تعميم وكتاب) أو 'minutes'؛ p_tab: inbox | outbox | issued (الصادرة والواردة) | drafts | cancelled
create function private.letter_light(l public.letters) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('id', l.id, 'kind', l.kind, 'title', l.title, 'subject', l.subject, 'status', l.status, 'ref_number', l.ref_number,
    'issued_on', l.issued_on, 'verify_code', l.verify_code, 'cancel_reason', l.cancel_reason, 'created_at', l.created_at,
    'meeting_date', l.meta ->> 'meeting_date',
    'access', private.letter_access(l.id),
    'creator', (select full_name from public.profiles where id = l.created_by),
    'signers', coalesce((select jsonb_agg(jsonb_build_object('user_id', s.user_id, 'name', s.name, 'title', s.title, 'signed_at', s.signed_at) order by s.position)
      from public.letter_signers s where s.letter_id = l.id), '[]'::jsonb),
    'my_signature_pending', exists (select 1 from public.letter_signers s where s.letter_id = l.id and s.user_id = (select auth.uid()) and s.signed_at is null),
    'recipients_total', (select count(*) from public.letter_recipients r where r.letter_id = l.id),
    'recipients_read', (select count(*) from public.letter_recipients r where r.letter_id = l.id and r.read_at is not null),
    'to_me', exists (select 1 from public.letter_recipients r where r.letter_id = l.id and r.user_id = (select auth.uid())),
    'my_read_at', (select r.read_at from public.letter_recipients r where r.letter_id = l.id and r.user_id = (select auth.uid())))
$$;

create function private.letters_page(p_group text, p_tab text, p_q text, p_limit int, p_offset int) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_me uuid := (select auth.uid());
  v_mgr boolean := private.can_manage_documents('circular');
  v_kinds text[] := case p_group when 'minutes' then array['minutes'] else array['circular', 'letter'] end;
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
      and (v_q is null or l.title ilike '%' || v_q || '%' or l.subject ilike '%' || v_q || '%' or l.ref_number ilike '%' || v_q || '%')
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

-- أعداد التبويبات: غير المقروء في الوارد، وما ينتظر توقيعي، ومسوداتي
create function private.letters_counts(p_group text) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'inbox_unread', (select count(*) from public.letter_recipients r join public.letters l on l.id = r.letter_id
                      where r.user_id = (select auth.uid()) and r.read_at is null and l.status = 'issued'
                        and l.kind = any (case p_group when 'minutes' then array['minutes'] else array['circular', 'letter'] end)),
    'to_sign', (select count(*) from public.letter_signers s join public.letters l on l.id = s.letter_id
                 where s.user_id = (select auth.uid()) and s.signed_at is null and l.status = 'draft'
                   and l.kind = any (case p_group when 'minutes' then array['minutes'] else array['circular', 'letter'] end)),
    'can_write', private.can_write_letters(),
    'is_manager', private.can_manage_documents('circular'),
    'amir_centers', to_jsonb(private.my_amir_centers()))
$$;

-- الكتاب كاملاً للتعديل (المسودة) أو للاطلاع
create function private.get_letter(p_id uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select case when private.letter_access(l.id) is not null then private.letter_row(l, private.letter_access(l.id)) end
  from public.letters l where l.id = p_id
$$;

create function public.letters_page(p_group text, p_tab text, p_q text, p_limit int, p_offset int) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.letters_page(p_group, p_tab, p_q, p_limit, p_offset) $$;
create function public.letters_counts(p_group text) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.letters_counts(p_group) $$;
create function public.get_letter(p_id uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.get_letter(p_id) $$;

revoke all on function private.save_letter(uuid, text, text, text, text, text, jsonb, text, text, jsonb, jsonb), public.save_letter(uuid, text, text, text, text, text, jsonb, text, text, jsonb, jsonb),
  private.send_letter(uuid, uuid[], boolean, uuid[]), public.send_letter(uuid, uuid[], boolean, uuid[]),
  private.letter_light(public.letters), private.letters_page(text, text, text, int, int), public.letters_page(text, text, text, int, int),
  private.letters_counts(text), public.letters_counts(text), private.get_letter(uuid), public.get_letter(uuid) from public, anon;
grant execute on function private.save_letter(uuid, text, text, text, text, text, jsonb, text, text, jsonb, jsonb), public.save_letter(uuid, text, text, text, text, text, jsonb, text, text, jsonb, jsonb),
  private.send_letter(uuid, uuid[], boolean, uuid[]), public.send_letter(uuid, uuid[], boolean, uuid[]),
  private.letter_light(public.letters), private.letters_page(text, text, text, int, int), public.letters_page(text, text, text, int, int),
  private.letters_counts(text), public.letters_counts(text), private.get_letter(uuid), public.get_letter(uuid) to authenticated;

-- سنوات الأرشيف المرفوع لقائمة التصفية بلا تحميل كل الوثائق (RLS الوثائق تسري: الدالة invoker)
create function public.archive_doc_years(p_categories text[]) returns int[]
language sql stable security invoker set search_path = ''
as $$ select coalesce(array_agg(y order by y desc), '{}') from (select distinct d.doc_year y from public.archive_documents d where d.category = any (p_categories)) z $$;
revoke all on function public.archive_doc_years(text[]) from public, anon;
grant execute on function public.archive_doc_years(text[]) to authenticated;
