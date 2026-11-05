-- spec/32 ب-2 (D98): الاستيراد في خطوة واحدة: بعد إنشاء الحساب من ملف الاستيراد، عمود «الحلقة» يسجّل الطالب فيها
-- أو يعيّن المعلم لها (رئيسياً إن لم يكن لها رئيسي، وإلا مساعداً). الحلقة يجب أن تكون موجودة في المركز:
-- الحلقات تُنشأ من برامج الأكاديمية (D65)، فلا تُنشأ من ملف. يمر عبر enroll_student وassign_circle_teacher بفحوصهما كاملة.

create function private.import_place_in_circle(p_center uuid, p_username text, p_circle text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  c public.circles;
  p public.profiles;
  v_student uuid;
begin
  select * into c from public.circles
   where center_id = p_center and active and lower(regexp_replace(btrim(name), '\s+', ' ', 'g')) = lower(regexp_replace(btrim(p_circle), '\s+', ' ', 'g'));
  if not found then perform private.raise_error('not_found', jsonb_build_object('reason', 'circle_not_in_center')); end if;
  select * into p from public.profiles where username = lower(btrim(p_username));
  if not found then perform private.raise_error('not_found'); end if;
  select id into v_student from public.students where profile_id = p.id;
  if v_student is not null then
    if exists (select 1 from public.enrollments where student_id = v_student and circle_id = c.id and status = 'active') then
      return jsonb_build_object('circle', c.name, 'already', true);
    end if;
    return private.enroll_student(v_student, c.id, null, null) || jsonb_build_object('circle', c.name);
  end if;
  if exists (select 1 from public.circle_teachers where circle_id = c.id and user_id = p.id and valid_to is null) then
    return jsonb_build_object('circle', c.name, 'already', true);
  end if;
  return private.assign_circle_teacher(c.id, p.id,
           case when exists (select 1 from public.circle_teachers where circle_id = c.id and kind = 'main' and valid_to is null) then 'assistant' else 'main' end,
           null, null) || jsonb_build_object('circle', c.name);
end
$$;
revoke all on function private.import_place_in_circle(uuid, text, text) from public, anon;
grant execute on function private.import_place_in_circle(uuid, text, text) to authenticated;
create function public.import_place_in_circle(p_center uuid, p_username text, p_circle text) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.import_place_in_circle(p_center, p_username, p_circle) $$;
revoke all on function public.import_place_in_circle(uuid, text, text) from public, anon;
grant execute on function public.import_place_in_circle(uuid, text, text) to authenticated;
