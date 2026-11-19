-- spec/48 (D131، بطلب المالك 2026-11-19): الإرسال للاطلاع ومتابعته: المستلم يقرأ الكتاب أو المحضر في صفحة عرض داخل الموقع،
-- فيُسجَّل تلقائياً أول فتح ومدة البقاء والوصول إلى آخره، ويقرّ بالاطلاع بتوقيعه (D126)؛ والإدارة ترى ذلك وتنزّل كشف توقيعات الاطلاع.
-- read_at (القائم) = أول فتح؛ read_complete_at = «قرأه» (مدة كافية لحجمه والوصول إلى آخره)؛ acknowledged_at = «أقرّ بالاطلاع».

alter table public.letter_recipients
  add column view_seconds int not null default 0 check (view_seconds >= 0),
  add column reached_end boolean not null default false,
  add column pages smallint check (pages between 1 and 200),
  add column read_complete_at timestamptz,
  add column acknowledged_at timestamptz,
  add column ack_name text,
  add column ack_title text,
  add column ack_signature_key text;

-- مدة القراءة الكافية: 20 ثانية لكل صفحة (إجابة المالك 3-أ)
create function private.letter_read_seconds(p_pages int) returns int
language sql immutable set search_path = '' as $$ select 20 * greatest(coalesce(p_pages, 1), 1) $$;

-- نبضة من صفحة العرض (كل بضع ثوانٍ وهي ظاهرة): يزيد المدة ويسجّل الوصول إلى الآخر وعدد الصفحات
create function private.letter_view_ping(p_id uuid, p_seconds int, p_reached_end boolean, p_pages int) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare r public.letter_recipients;
begin
  update public.letter_recipients set
    read_at = coalesce(read_at, now()),
    view_seconds = view_seconds + least(greatest(coalesce(p_seconds, 0), 0), 30),
    reached_end = reached_end or coalesce(p_reached_end, false),
    pages = coalesce(least(greatest(p_pages, 1), 200), pages)
  where letter_id = p_id and user_id = (select auth.uid())
    and exists (select 1 from public.letters l where l.id = p_id and l.status in ('issued', 'cancelled'))
  returning * into r;
  if not found then return null; end if;
  if r.read_complete_at is null and r.reached_end and r.view_seconds >= private.letter_read_seconds(r.pages) then
    update public.letter_recipients set read_complete_at = now() where letter_id = p_id and user_id = r.user_id returning * into r;
  end if;
  return jsonb_build_object('read_at', r.read_at, 'read_complete_at', r.read_complete_at, 'acknowledged_at', r.acknowledged_at, 'view_seconds', r.view_seconds);
end
$$;

-- الإقرار بالاطلاع: للمستلم فقط، مرة واحدة لا تُلغى، ويُحفظ معه اسمه ولقبه وصفته وتوقيعه وقتها
create function private.acknowledge_letter(p_id uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare r public.letter_recipients; l public.letters; v_me uuid := (select auth.uid()); v_left int;
begin
  select * into l from public.letters where id = p_id;
  if not found or l.status <> 'issued' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'letter_not_issued')); end if;
  select * into r from public.letter_recipients where letter_id = p_id and user_id = v_me for update;
  if not found then perform private.raise_error('forbidden', jsonb_build_object('reason', 'not_a_recipient')); end if;
  if r.acknowledged_at is not null then return jsonb_build_object('acknowledged_at', r.acknowledged_at); end if;
  update public.letter_recipients set
    acknowledged_at = now(), read_at = coalesce(read_at, now()),
    ack_name = (select coalesce(nullif(honorific, '') || ' ', '') || full_name from public.profiles where id = v_me),
    ack_title = nullif(private.actor_title(v_me), 'المعتمِد'),
    ack_signature_key = private.signature_key_of(v_me)
  where letter_id = p_id and user_id = v_me returning * into r;
  -- اكتمل إقرار الجميع: إشعار الإدارة ومنشئ الكتاب
  select count(*) into v_left from public.letter_recipients where letter_id = p_id and acknowledged_at is null;
  if v_left = 0 then
    perform private.notify(u, 'letter_acks', 'اكتمل الاطلاع: ' || l.title, 'أقرّ كل المستلمين بالاطلاع؛ كشف التوقيعات جاهز',
                           '/correspondence/read/' || l.id, 'letter', l.id)
    from (select l.created_by u union select g.user_id from public.user_global_roles g where g.role in ('admin', 'general_supervisor', 'secretary')) x
    where u is not null;
  end if;
  return jsonb_build_object('acknowledged_at', r.acknowledged_at);
end
$$;

-- متابعة الاطلاع لمن يدير الكتاب: كل مستلم بحالته ورقم واتسابه
create function private.letter_receipts(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if private.letter_access(p_id) is distinct from 'manage' then perform private.raise_error('forbidden', jsonb_build_object('permission', 'documents.manage')); end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'user_id', r.user_id, 'name', p.full_name, 'honorific', p.honorific, 'title', nullif(private.actor_title(r.user_id), 'المعتمِد'),
      'phone', coalesce(nullif(sd.whatsapp, ''), p.phone),
      'sent_at', r.sent_at, 'opened_at', r.read_at, 'view_seconds', r.view_seconds, 'reached_end', r.reached_end, 'pages', r.pages,
      'read_complete_at', r.read_complete_at, 'acknowledged_at', r.acknowledged_at) order by (r.acknowledged_at is null) desc, p.full_name)
    from public.letter_recipients r join public.profiles p on p.id = r.user_id left join public.staff_details sd on sd.user_id = r.user_id
    where r.letter_id = p_id), '[]'::jsonb);
end
$$;

-- حالة المستلم نفسه (لصفحة العرض)
create function private.my_letter_receipt(p_id uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('opened_at', r.read_at, 'read_complete_at', r.read_complete_at, 'acknowledged_at', r.acknowledged_at, 'view_seconds', r.view_seconds)
  from public.letter_recipients r where r.letter_id = p_id and r.user_id = (select auth.uid())
$$;

-- بيانات كشف التوقيعات لخادم التطبيق (بعد فحص الإدارة بصفة المستخدم)
create function private.letter_ack_sheet(p_id uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('id', l.id, 'kind', l.kind, 'title', l.title, 'subject', l.subject, 'ref_number', l.ref_number, 'issued_on', l.issued_on, 'verify_code', l.verify_code,
    'rows', coalesce((select jsonb_agg(jsonb_build_object('name', coalesce(r.ack_name, p.full_name), 'title', coalesce(r.ack_title, ''), 'acknowledged_at', r.acknowledged_at,
                        'opened_at', r.read_at, 'signature_key', r.ack_signature_key) order by (r.acknowledged_at is null), r.acknowledged_at, p.full_name)
                      from public.letter_recipients r join public.profiles p on p.id = r.user_id where r.letter_id = l.id), '[]'::jsonb))
  from public.letters l where l.id = p_id
$$;

-- قائمة الطاقم لاختيار المستلمين بأسمائهم (لمن يكتب الكتب)
create function private.letter_recipient_options() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select case when private.can_write_letters() then coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.full_name, 'honorific', p.honorific,
      'title', nullif(private.actor_title(p.id), 'المعتمِد'),
      'centers', (select string_agg(distinct c.name, '، ') from public.center_memberships m join public.centers c on c.id = m.center_id where m.user_id = p.id and m.active))
    order by p.full_name), '[]'::jsonb) end
  from public.profiles p where p.account_kind = 'staff' and p.active
$$;

create function public.letter_view_ping(p_id uuid, p_seconds int, p_reached_end boolean default false, p_pages int default null) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.letter_view_ping(p_id, p_seconds, p_reached_end, p_pages) $$;
create function public.acknowledge_letter(p_id uuid) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.acknowledge_letter(p_id) $$;
create function public.letter_receipts(p_id uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.letter_receipts(p_id) $$;
create function public.my_letter_receipt(p_id uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.my_letter_receipt(p_id) $$;
create function public.letter_recipient_options() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.letter_recipient_options() $$;
create function public.admin_letter_ack_sheet(p_id uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.letter_ack_sheet(p_id) $$;

revoke all on function private.letter_read_seconds(int), private.letter_view_ping(uuid, int, boolean, int), private.acknowledge_letter(uuid), private.letter_receipts(uuid),
  private.my_letter_receipt(uuid), private.letter_ack_sheet(uuid), private.letter_recipient_options(),
  public.letter_view_ping(uuid, int, boolean, int), public.acknowledge_letter(uuid), public.letter_receipts(uuid), public.my_letter_receipt(uuid),
  public.letter_recipient_options(), public.admin_letter_ack_sheet(uuid) from public, anon, authenticated;
grant execute on function private.letter_read_seconds(int), private.letter_view_ping(uuid, int, boolean, int), private.acknowledge_letter(uuid), private.letter_receipts(uuid),
  private.my_letter_receipt(uuid), private.letter_recipient_options(),
  public.letter_view_ping(uuid, int, boolean, int), public.acknowledge_letter(uuid), public.letter_receipts(uuid), public.my_letter_receipt(uuid),
  public.letter_recipient_options() to authenticated;
grant execute on function private.letter_ack_sheet(uuid), public.admin_letter_ack_sheet(uuid) to service_role;

-- الإرسال: الإشعار يفتح صفحة الاطلاع مباشرة
create or replace function private.send_letter(p_id uuid, p_centers uuid[], p_management boolean, p_users uuid[]) returns jsonb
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
                         coalesce(l.subject, l.ref_number), '/correspondence/read/' || l.id, 'letter', l.id)
    from public.letter_recipients r where r.letter_id = p_id and r.read_at is null and r.sent_at > now() - interval '5 seconds';
  return jsonb_build_object('id', p_id, 'sent', v_n);
end
$$;
