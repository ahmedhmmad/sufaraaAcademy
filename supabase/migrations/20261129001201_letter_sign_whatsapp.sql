-- D214: «إرسال للتوقيع» يعيد للمُعِدّ (من يدير الكتاب) الموقّعين وأرقام واتسابهم ليُرسل لهم رسالة الحث على التوقيع.
create or replace function private.request_letter_signing(p_id uuid) returns jsonb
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
  return jsonb_build_object('id', p_id, 'signing_requested', true, 'kind', l.kind, 'title', l.title, 'subject', l.subject,
    'signers', coalesce((select jsonb_agg(jsonb_build_object('user_id', g.user_id, 'name', g.name, 'honorific', g.honorific, 'phone', private.recipient_wa_phone(g.user_id)) order by g.position)
      from public.letter_signers g join public.profiles p on p.id = g.user_id and p.active
      where g.letter_id = p_id and g.user_id <> (select auth.uid()) and private.recipient_wa_phone(g.user_id) is not null), '[]'::jsonb));
end
$$;
