-- spec/44 (D126، بطلب المالك 2026-11-19): «توقيعي»: يرفع الموظف توقيعه بنفسه ولا يراه غيره، ولا حتى المدير.
-- الصورة على قرص الخادم (مجلد التوقيعات)؛ هنا مفتاحها فقط، ولا يقرؤه حساب: يقرؤه خادم التطبيق (service_role) لمولّد PDF،
-- ولمعاينة صاحب التوقيع وحده بعد التحقق من جلسته. تعدّل D91/AC-8.6: «لا يقرؤها إلا صاحبها».

create table public.user_signatures (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  signature_key text not null check (signature_key ~ '^[0-9a-f-]{36}\.(png|webp|jpg|jpeg)$'),
  -- رفعها المدير قبل D126: صالحة حتى يرفع صاحبها توقيعه (إجابة المالك 1-أ)
  legacy boolean not null default false,
  uploaded_at timestamptz not null default now(),
  -- إيقاف طارئ من الإدارة دون رؤية الصورة؛ لا يُستعمل حتى يرفعه صاحبه من جديد
  disabled_at timestamptz,
  disabled_by uuid references public.profiles (id),
  disabled_reason text check (char_length(disabled_reason) <= 300)
);
create trigger trg_audit after insert or update or delete on public.user_signatures for each row execute function private.audit_row();
alter table public.user_signatures enable row level security;
alter table public.user_signatures force row level security;
revoke all on public.user_signatures from anon, authenticated;

-- المفتاح الصالح للاستعمال: غير موقوف، وصاحبه موظف نشط
create function private.signature_key_of(p_user uuid) returns text
language sql stable security definer set search_path = ''
as $$
  select u.signature_key from public.user_signatures u join public.profiles p on p.id = u.user_id
   where u.user_id = p_user and u.disabled_at is null and p.active
$$;

-- نقل ما رفعه المدير سابقاً (1-أ)
insert into public.user_signatures (user_id, signature_key, legacy, uploaded_at)
select g.user_id, g.signature_key, true, coalesce(g.updated_at, g.created_at) from public.signatories g where g.signature_key is not null
on conflict (user_id) do nothing;

-- signatories.signature_key صار مرآة يكتبها النظام وحده (الشهادات تقرؤها كما هي)
create function private.signatory_sync_key() returns trigger
language plpgsql security definer set search_path = ''
as $$ begin new.signature_key := private.signature_key_of(new.user_id); return new; end $$;
create trigger trg_sync_key before insert or update on public.signatories for each row execute function private.signatory_sync_key();

create function private.user_signature_changed() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  -- trg_sync_key على signatories يضع المفتاح الصالح
  update public.signatories g set signature_key = private.signature_key_of(g.user_id)
   where g.user_id = coalesce(new.user_id, old.user_id) and g.signature_key is distinct from private.signature_key_of(g.user_id);
  return null;
end
$$;
create trigger trg_signature_changed after insert or update or delete on public.user_signatures for each row execute function private.user_signature_changed();

-- إشعار أصحاب التواقيع المنقولة ليراجعوها
select private.notify(u.user_id, 'signature', 'راجع توقيعك في «توقيعي»',
  'توقيعك المحفوظ رفعته الإدارة سابقاً؛ صار بيدك وحدك: راجعه أو ارفع توقيعك من صفحة حسابك', '/security', 'user_signature', u.user_id)
  from public.user_signatures u where u.legacy;

-- رفع المدير لتواقيع غيره أُلغي
drop function public.admin_set_signature_key(uuid, text);
drop function private.set_signature_key(uuid, text);

-- ---------------------------------------------------------------- لصاحب التوقيع
-- حالة توقيعي (بلا المفتاح)
create function private.my_signature() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'has', u.user_id is not null and u.disabled_at is null, 'legacy', coalesce(u.legacy, false), 'uploaded_at', u.uploaded_at,
    'disabled', u.disabled_at is not null, 'disabled_reason', u.disabled_reason,
    'can_upload', private.current_user_active() and exists (select 1 from public.profiles p where p.id = (select auth.uid()) and p.account_kind = 'staff'))
  from (select 1) x left join public.user_signatures u on u.user_id = (select auth.uid())
$$;
create function public.my_signature() returns jsonb language sql stable security invoker set search_path = '' as $$ select private.my_signature() $$;

-- يستدعيها خادم التطبيق بعد التحقق من الجلسة وكلمة المرور؛ p_user هو صاحب الجلسة دائماً. تعيد المفتاح القديم لحذف ملفه.
create function private.set_user_signature(p_user uuid, p_key text) returns text
language plpgsql security definer set search_path = ''
as $$
declare v_old text;
begin
  if not exists (select 1 from public.profiles p where p.id = p_user and p.active and p.account_kind = 'staff') then
    perform private.raise_error('forbidden', jsonb_build_object('reason', 'not_active_staff'));
  end if;
  select signature_key into v_old from public.user_signatures where user_id = p_user for update;
  if p_key is null then
    delete from public.user_signatures where user_id = p_user;
  else
    insert into public.user_signatures (user_id, signature_key, legacy, uploaded_at) values (p_user, p_key, false, now())
    on conflict (user_id) do update set signature_key = excluded.signature_key, legacy = false, uploaded_at = now(),
      disabled_at = null, disabled_by = null, disabled_reason = null;
  end if;
  perform private.notify(p_user, 'signature', case when p_key is null then 'حُذف توقيعك' else 'تغيّر توقيعك' end,
    'إن لم تكن أنت من فعل ذلك فغيّر كلمة المرور فوراً وأبلغ الإدارة', '/security', 'user_signature', p_user);
  return v_old;
end
$$;

-- لمعاينة صاحب التوقيع فقط (خادم التطبيق يمرّر معرّف صاحب الجلسة)
create function private.signature_key_for_owner(p_user uuid) returns text
language sql stable security definer set search_path = ''
as $$ select signature_key from public.user_signatures where user_id = p_user $$;

-- إشعار وتدقيق عند استعمال التوقيع في مستند صادر
create function private.signature_used(p_users uuid[], p_title text, p_link text, p_entity_type text, p_entity_id uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare u uuid;
begin
  foreach u in array coalesce(p_users, '{}') loop
    perform private.notify(u, 'signature', 'استُعمل توقيعك: ' || p_title, 'في مستند صادر اعتمدته', p_link, p_entity_type, p_entity_id);
    perform audit.log('use', 'user_signatures', u::text, null, '{}', jsonb_build_object('entity_type', p_entity_type, 'entity_id', p_entity_id));
  end loop;
end
$$;

-- ---------------------------------------------------------------- للإدارة: الحالة والإيقاف، بلا الصورة
create function private.signatures_overview() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not private.can_manage_signatories() then perform private.raise_error('forbidden', jsonb_build_object('permission', 'signatories.manage')); end if;
  return coalesce((select jsonb_agg(jsonb_build_object('user_id', u.user_id, 'name', p.full_name, 'legacy', u.legacy, 'uploaded_at', u.uploaded_at,
      'disabled', u.disabled_at is not null, 'disabled_reason', u.disabled_reason, 'active_account', p.active) order by p.full_name)
    from public.user_signatures u join public.profiles p on p.id = u.user_id), '[]'::jsonb);
end
$$;
create function public.signatures_overview() returns jsonb language sql stable security invoker set search_path = '' as $$ select private.signatures_overview() $$;

create function private.disable_signature(p_user uuid, p_reason text) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if not private.can_manage_signatories() then perform private.raise_error('forbidden', jsonb_build_object('permission', 'signatories.manage')); end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('reason'))); end if;
  update public.user_signatures set disabled_at = now(), disabled_by = (select auth.uid()), disabled_reason = btrim(p_reason)
   where user_id = p_user and disabled_at is null;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.notify(p_user, 'signature', 'أوقفت الإدارة توقيعك', btrim(p_reason) || ' — ارفعه من جديد من «توقيعي» ليُستعمل', '/security', 'user_signature', p_user);
end
$$;
create function public.disable_signature(p_user uuid, p_reason text) returns void language sql volatile security invoker set search_path = '' as $$ select private.disable_signature(p_user, p_reason) $$;

-- ---------------------------------------------------------------- الكتب والمحاضر تقرأ التوقيع من صاحبه (لا من قائمة موقّعي الشهادات)
create or replace function private.letter_render_data(p_id uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('id', l.id, 'kind', l.kind, 'title', l.title, 'subject', l.subject, 'addressee', l.addressee, 'greeting', l.greeting,
    'body', l.body, 'closing', l.closing, 'issuer_line', l.issuer_line, 'status', l.status, 'ref_number', l.ref_number, 'issued_on', l.issued_on,
    'verify_code', l.verify_code, 'meta', l.meta,
    'signers', coalesce((select jsonb_agg(jsonb_build_object('user_id', s.user_id, 'name', s.name, 'title', s.title, 'signed_at', s.signed_at,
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
    'signers', coalesce((select jsonb_agg(jsonb_build_object('user_id', s.user_id, 'name', s.name, 'title', s.title, 'signed_at', s.signed_at,
        'has_signature', private.signature_key_of(s.user_id) is not null) order by s.position)
      from public.letter_signers s where s.letter_id = l.id), '[]'::jsonb),
    'my_signature_pending', exists (select 1 from public.letter_signers s where s.letter_id = l.id and s.user_id = (select auth.uid()) and s.signed_at is null),
    'recipients', case when p_access = 'manage' then coalesce((select jsonb_agg(jsonb_build_object('name', p.full_name, 'read_at', r.read_at) order by p.full_name)
        from public.letter_recipients r join public.profiles p on p.id = r.user_id where r.letter_id = l.id), '[]'::jsonb) end,
    'my_read_at', (select r.read_at from public.letter_recipients r where r.letter_id = l.id and r.user_id = (select auth.uid())))
$$;

create or replace function private.letter_signer_options() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select case when private.can_write_letters() then coalesce(jsonb_agg(jsonb_build_object(
      'id', p.id, 'name', p.full_name,
      'title', coalesce((select g.title from public.signatories g where g.user_id = p.id and g.active), nullif(private.actor_title(p.id), 'المعتمِد'), ''),
      'has_signature', private.signature_key_of(p.id) is not null)
    order by p.full_name), '[]'::jsonb) end
  from public.profiles p
  where p.account_kind = 'staff' and p.active
    and (exists (select 1 from public.user_global_roles r where r.user_id = p.id)
         or exists (select 1 from public.signatories g where g.user_id = p.id and g.active)
         or exists (select 1 from public.center_memberships m where m.user_id = p.id and m.active and m.role = 'center_supervisor'))
$$;

-- ---------------------------------------------------------------- خادم التطبيق (service_role)
create function public.admin_set_user_signature(p_user uuid, p_key text) returns text
language sql volatile security invoker set search_path = '' as $$ select private.set_user_signature(p_user, p_key) $$;
create function public.admin_signature_key_for_owner(p_user uuid) returns text
language sql stable security invoker set search_path = '' as $$ select private.signature_key_for_owner(p_user) $$;
create function public.admin_signature_used(p_users uuid[], p_title text, p_link text, p_entity_type text, p_entity_id uuid) returns void
language sql volatile security invoker set search_path = '' as $$ select private.signature_used(p_users, p_title, p_link, p_entity_type, p_entity_id) $$;

revoke all on function private.signature_key_of(uuid), private.signatory_sync_key(), private.user_signature_changed(), private.my_signature(), public.my_signature(),
  private.set_user_signature(uuid, text), private.signature_key_for_owner(uuid), private.signature_used(uuid[], text, text, text, uuid),
  private.signatures_overview(), public.signatures_overview(), private.disable_signature(uuid, text), public.disable_signature(uuid, text),
  public.admin_set_user_signature(uuid, text), public.admin_signature_key_for_owner(uuid), public.admin_signature_used(uuid[], text, text, text, uuid)
  from public, anon, authenticated;
grant execute on function private.my_signature(), public.my_signature(), private.signatures_overview(), public.signatures_overview(),
  private.disable_signature(uuid, text), public.disable_signature(uuid, text) to authenticated;
grant execute on function private.set_user_signature(uuid, text), private.signature_key_for_owner(uuid), private.signature_used(uuid[], text, text, text, uuid),
  public.admin_set_user_signature(uuid, text), public.admin_signature_key_for_owner(uuid), public.admin_signature_used(uuid[], text, text, text, uuid) to service_role;

-- الشهادات: معرّف صاحب التوقيع مع كل توقيع (لإشعاره عند استعماله)؛ بقية الدالة كما في D93
create or replace function private.certificate_render_data(p_cert uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('id', c.id, 'serial', c.serial, 'status', c.status, 'verify_code', c.verify_code, 'template', c.template_snapshot,
           'data', c.data_snapshot, 'student', p.full_name, 'center', ce.name, 'center_code', ce.code, 'created_at', c.created_at,
           'signatures', coalesce((select jsonb_agg(sg || jsonb_build_object('user_id', g.user_id, 'signature_key', g.signature_key, 'signed_at', c.approved_at))
                                     from jsonb_array_elements(c.template_snapshot -> 'signatories') sg
                                     join public.signatories g on g.id = (sg ->> 'id')::uuid), '[]'::jsonb))
    from public.certificates c join public.students s on s.id = c.student_id join public.profiles p on p.id = s.profile_id
    join public.centers ce on ce.id = c.center_id
   where c.id = p_cert
$$;
