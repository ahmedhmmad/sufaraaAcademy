-- تغيير تصنيف الحلقة بين تحفيظ ودورة (D64): معايير التقييم وطريقة المتابعة تختلف بين النوعين، فيُصحَّح التصنيف من شاشة الإدارة.
-- ما زال المركز لا يتغير. التحويل عبر الدالة فقط (علم جلسة موقَّت)، بصلاحية circles.manage على النوعين، ومدقَّق،
-- ويُمنع إن كان في الحلقة ما يتعارض مع النوع الجديد: أعمال حفظ (للتحويل إلى دورة) أو اختبارات من النوع الآخر.

create or replace function private.circles_immutable() returns trigger
language plpgsql set search_path = ''
as $$
begin
  if new.center_id <> old.center_id then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_center_and_type_are_immutable'));
  end if;
  if new.type <> old.type and coalesce(current_setting('sufraa.allow_circle_type_change', true), '') <> 'on' then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_center_and_type_are_immutable'));
  end if;
  return new;
end
$$;

create function private.set_circle_type(p_circle uuid, p_type text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare c public.circles;
begin
  if p_type is null or p_type not in ('hifz', 'course') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('type')));
  end if;
  select * into c from public.circles where id = p_circle for update;
  if not found then perform private.raise_error('not_found'); end if;
  if c.type = p_type then return to_jsonb(c); end if;
  perform private.require_perm('circles.manage', c.center_id, c.type);
  perform private.require_perm('circles.manage', c.center_id, p_type);

  if p_type = 'course' and exists (select 1 from public.student_work w where w.circle_id = c.id and w.voided_at is null) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_has_work_records'));
  end if;
  if exists (select 1 from public.exams e where e.circle_id = c.id and (e.kind like 'course%') <> (p_type = 'course')) then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'circle_has_exams_of_other_kind'));
  end if;

  perform set_config('sufraa.allow_circle_type_change', 'on', true);
  update public.circles set type = p_type where id = c.id returning * into c;
  perform set_config('sufraa.allow_circle_type_change', 'off', true);
  perform audit.log('circle_type_changed', 'circles', c.id::text, c.center_id, array['type'], jsonb_build_object('to', p_type));
  return to_jsonb(c);
end
$$;
revoke all on function private.set_circle_type(uuid, text) from public, anon;
grant execute on function private.set_circle_type(uuid, text) to authenticated;

create function public.set_circle_type(p_circle uuid, p_type text) returns jsonb
language sql volatile security invoker set search_path = ''
as $$ select private.set_circle_type(p_circle, p_type) $$;
revoke all on function public.set_circle_type(uuid, text) from public, anon;
grant execute on function public.set_circle_type(uuid, text) to authenticated;
