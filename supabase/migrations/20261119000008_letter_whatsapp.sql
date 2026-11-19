-- spec/52 (D133، بطلب المالك 2026-11-19): إرسال واتساب آلياً لمستلمي الكتب والمحاضر عبر خدمة SendWhats (على الخادم نفسه).
-- المفتاح في إعدادات الخادم السرية فقط؛ وقاعدة البيانات تحفظ لكل مستلم حالة آخر رسالة: الدفعة، والحالة، والوقت، ومن أرسل، والخطأ.
-- المسار: خادم التطبيق يحجز المستلمين بصفة المستخدم (letter_wa_claim: لمن يدير الكتاب فقط)، ثم يرسل الدفعة، ثم يسجل النتيجة
-- بدور الخدمة (admin_letter_wa_result)، ويحدّث الحالات لاحقاً من SendWhats (admin_letter_wa_sync).

alter table public.letter_recipients
  add column wa_batch text,
  add column wa_status text check (wa_status in ('pending', 'queued', 'sending', 'sent', 'delivered', 'read', 'failed', 'cancelled', 'rejected')),
  add column wa_sent_at timestamptz,
  add column wa_sent_by uuid references public.profiles (id) on delete set null,
  add column wa_delivered_at timestamptz,
  add column wa_error text check (char_length(wa_error) <= 300),
  add column wa_count smallint not null default 0 check (wa_count >= 0);

-- رقم الواتساب (إجابة المالك 2-أ): «واتساب» في بيانات الموظف، وإلا جواله
create function private.recipient_wa_phone(p_user uuid) returns text
language sql stable security definer set search_path = ''
as $$
  select coalesce(nullif(btrim(sd.whatsapp), ''), nullif(btrim(p.phone), ''))
  from public.profiles p left join public.staff_details sd on sd.user_id = p.id where p.id = p_user
$$;

-- حجز المستلمين لدفعة جديدة (لمن يدير الكتاب): p_mode = 'new' (عند الإرسال: من لم تُرسل له رسالة قط) أو 'pending' (تذكير من لم يُقرّ بعد).
-- لا يُعاد الإرسال لمن أُرسل له خلال 10 دقائق (إلا إن فشلت رسالته)، فلا يتكرر بضغطتين.
-- يعيد الكتاب والمستلمين المحجوزين بأرقامهم؛ والحجز ذري (UPDATE … RETURNING) فلا يحجز طلبان المستلم نفسه.
create function private.letter_wa_claim(p_id uuid, p_mode text, p_batch text) returns jsonb
language plpgsql volatile security definer set search_path = ''
as $$
declare l public.letters; v_rows jsonb;
begin
  if private.letter_access(p_id) is distinct from 'manage' then perform private.raise_error('forbidden', jsonb_build_object('permission', 'documents.manage')); end if;
  select * into l from public.letters where id = p_id;
  if l.status <> 'issued' then perform private.raise_error('invalid_state', jsonb_build_object('reason', 'letter_not_issued')); end if;
  if p_mode not in ('new', 'pending') or p_batch !~ '^[A-Za-z0-9_-]{8,120}$' then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('mode')));
  end if;
  with picked as (
    update public.letter_recipients r set
      wa_batch = p_batch, wa_status = 'pending', wa_sent_at = now(), wa_sent_by = (select auth.uid()),
      wa_delivered_at = null, wa_error = null, wa_count = r.wa_count + 1
    where r.letter_id = p_id
      and private.recipient_wa_phone(r.user_id) is not null
      and r.acknowledged_at is null and (p_mode = 'pending' or r.wa_sent_at is null)
      and (r.wa_sent_at is null or r.wa_sent_at < now() - interval '10 minutes' or r.wa_status in ('failed', 'rejected', 'cancelled'))
    returning r.user_id
  )
  select coalesce(jsonb_agg(jsonb_build_object('user_id', p.id, 'name', p.full_name, 'honorific', p.honorific, 'phone', private.recipient_wa_phone(p.id)) order by p.full_name), '[]'::jsonb)
    into v_rows
  from picked k join public.profiles p on p.id = k.user_id;
  return jsonb_build_object('id', l.id, 'kind', l.kind, 'title', l.title, 'subject', l.subject, 'ref_number', l.ref_number, 'batch', p_batch, 'recipients', v_rows);
end
$$;

-- نتيجة الإرسال من SendWhats (لخادم التطبيق بدور الخدمة): المقبول في الطابور، والمرفوض برقم غير صالح، أو فشل الدفعة كلها
create function private.letter_wa_result(p_id uuid, p_batch text, p_rejected jsonb, p_error text) returns void
language plpgsql volatile security definer set search_path = ''
as $$
begin
  update public.letter_recipients r set
    wa_status = case when p_error is not null then 'failed'
                     when rj.reason is not null then 'rejected' else 'queued' end,
    wa_error = left(coalesce(p_error, rj.reason), 300)
  from (select r2.user_id, (select x ->> 'reason' from jsonb_array_elements(coalesce(p_rejected, '[]'::jsonb)) x where x ->> 'externalId' = r2.user_id::text limit 1) reason
        from public.letter_recipients r2 where r2.letter_id = p_id and r2.wa_batch = p_batch) rj
  where r.letter_id = p_id and r.wa_batch = p_batch and r.user_id = rj.user_id and r.wa_status = 'pending';
end
$$;

-- تحديث الحالات من GET batches: لكل رسالة (externalId = معرّف المستلم) حالتها ووقت وصولها وخطؤها
create function private.letter_wa_sync(p_id uuid, p_batch text, p_messages jsonb) returns int
language plpgsql volatile security definer set search_path = ''
as $$
declare v int;
begin
  update public.letter_recipients r set
    wa_status = m.status,
    wa_delivered_at = coalesce(m.delivered_at, r.wa_delivered_at),
    wa_error = left(m.error, 300)
  from (select (x ->> 'externalId')::uuid user_id, x ->> 'status' status, (x ->> 'deliveredAt')::timestamptz delivered_at, nullif(x ->> 'error', '') error
        from jsonb_array_elements(coalesce(p_messages, '[]'::jsonb)) x
        where x ->> 'externalId' ~ '^[0-9a-f-]{36}$' and x ->> 'status' in ('queued', 'sending', 'sent', 'delivered', 'read', 'failed', 'cancelled')) m
  where r.letter_id = p_id and r.wa_batch = p_batch and r.user_id = m.user_id and r.wa_status is distinct from 'rejected';
  get diagnostics v = row_count;
  return v;
end
$$;

-- الدفعات التي ما زالت رسائلها في الطريق (للتحديث عند فتح المتابعة)
create function private.letter_wa_open_batches(p_id uuid) returns text[]
language sql stable security definer set search_path = ''
as $$
  select coalesce(array_agg(distinct wa_batch), '{}') from public.letter_recipients
  where letter_id = p_id and wa_batch is not null and wa_status in ('pending', 'queued', 'sending', 'sent') and wa_sent_at > now() - interval '7 days'
$$;

-- متابعة الاطلاع (D131) مع حالة الواتساب
create or replace function private.letter_receipts(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if private.letter_access(p_id) is distinct from 'manage' then perform private.raise_error('forbidden', jsonb_build_object('permission', 'documents.manage')); end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'user_id', r.user_id, 'name', p.full_name, 'honorific', p.honorific, 'title', nullif(private.actor_title(r.user_id), 'المعتمِد'),
      'phone', private.recipient_wa_phone(r.user_id),
      'sent_at', r.sent_at, 'opened_at', r.read_at, 'view_seconds', r.view_seconds, 'reached_end', r.reached_end, 'pages', r.pages,
      'read_complete_at', r.read_complete_at, 'acknowledged_at', r.acknowledged_at,
      'wa_status', r.wa_status, 'wa_sent_at', r.wa_sent_at, 'wa_delivered_at', r.wa_delivered_at, 'wa_error', r.wa_error, 'wa_count', r.wa_count,
      'wa_sent_by', (select s.full_name from public.profiles s where s.id = r.wa_sent_by)) order by (r.acknowledged_at is null) desc, p.full_name)
    from public.letter_recipients r join public.profiles p on p.id = r.user_id
    where r.letter_id = p_id), '[]'::jsonb);
end
$$;

create function public.letter_wa_claim(p_id uuid, p_mode text, p_batch text) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.letter_wa_claim(p_id, p_mode, p_batch) $$;
create function public.admin_letter_wa_result(p_id uuid, p_batch text, p_rejected jsonb, p_error text) returns void
language sql volatile security invoker set search_path = '' as $$ select private.letter_wa_result(p_id, p_batch, p_rejected, p_error) $$;
create function public.admin_letter_wa_sync(p_id uuid, p_batch text, p_messages jsonb) returns int
language sql volatile security invoker set search_path = '' as $$ select private.letter_wa_sync(p_id, p_batch, p_messages) $$;
create function public.admin_letter_wa_open_batches(p_id uuid) returns text[]
language sql stable security invoker set search_path = '' as $$ select private.letter_wa_open_batches(p_id) $$;

revoke all on function private.recipient_wa_phone(uuid), private.letter_wa_claim(uuid, text, text), private.letter_wa_result(uuid, text, jsonb, text),
  private.letter_wa_sync(uuid, text, jsonb), private.letter_wa_open_batches(uuid),
  public.letter_wa_claim(uuid, text, text), public.admin_letter_wa_result(uuid, text, jsonb, text), public.admin_letter_wa_sync(uuid, text, jsonb),
  public.admin_letter_wa_open_batches(uuid) from public, anon, authenticated;
grant execute on function private.letter_wa_claim(uuid, text, text), public.letter_wa_claim(uuid, text, text) to authenticated;
grant execute on function private.recipient_wa_phone(uuid), private.letter_wa_result(uuid, text, jsonb, text), private.letter_wa_sync(uuid, text, jsonb),
  private.letter_wa_open_batches(uuid), public.admin_letter_wa_result(uuid, text, jsonb, text), public.admin_letter_wa_sync(uuid, text, jsonb),
  public.admin_letter_wa_open_batches(uuid) to service_role;
