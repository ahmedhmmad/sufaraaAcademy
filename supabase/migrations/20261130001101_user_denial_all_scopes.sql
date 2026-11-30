-- إصلاح D160: السحب الفردي لصلاحية من مستخدم بعينه (user_permission_denials) يسري على كل النطاقات.
-- كان يمنع ما يمر بـ has_permission_for وحدها، أما نطاقات الدور المحلية (المعلم في حلقته O، والطالب لنفسه S،
-- وولي الأمر لأبنائه K) فتُفحص بـ role_scope_allows(دور، صلاحية، نطاق) التي لا تعرف المستخدم، فلم يمنعها السحب:
-- سحب صلاحية من معلم واحد لم يمنعه منها في حلقاته، وعمل السحب من دور المعلم كله وحده.
-- الإصلاح: actor_scope_allows(المستخدم، ...) = role_scope_allows و«ليست مسحوبة منه»، وتُستبدل بها كل استدعاءات
-- role_scope_allows في الدوال القائمة (التعريف الحالي نفسه، بتبديل النداء وحده، ويُتحقق من العدد).
-- القاعدة لكل دالة لاحقة: نطاق الدور لمستخدم بعينه يُفحص بـ actor_scope_allows لا بـ role_scope_allows.

create function private.actor_scope_allows(p_actor uuid, p_role text, p_perm text, p_scope text) returns boolean
language sql stable security definer set search_path = ''
as $$
  select private.role_scope_allows(p_role, p_perm, p_scope)
     and not exists (select 1 from public.user_permission_denials d where d.user_id = p_actor and d.permission = p_perm)
$$;
revoke all on function private.actor_scope_allows(uuid, text, text, text) from public, anon;
grant execute on function private.actor_scope_allows(uuid, text, text, text) to authenticated, service_role;

do $patch$
declare
  r record;
  v_actor text;
  v_def text;
  v_n int := 0;
begin
  for r in
    select p.oid, p.oid::regprocedure::text as sig, p.prosrc
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname in ('private', 'public') and p.prosrc like '%private.role_scope_allows(%'
       and p.proname not in ('actor_scope_allows', 'role_scope_allows')
  loop
    -- المستخدم المفحوص في الدالة: p_actor في دوال has_*_perm_for، وv_actor في دوال المعلم
    -- وactor في small_teacher_roster_ids (قائمة طلاب المعلم، مرآة فرع المعلم في has_student_perm_for)
    v_actor := case when r.prosrc ~ '\mp_actor\M' then 'p_actor' when r.prosrc ~ '\mv_actor\M' then 'v_actor'
                    when r.prosrc ~ '\mactor\M' then 'actor' end;
    if v_actor is null then raise exception 'لا متغير للمستخدم في %', r.sig; end if;
    v_def := replace(pg_get_functiondef(r.oid), 'private.role_scope_allows(', 'private.actor_scope_allows(' || v_actor || ', ');
    execute v_def;
    v_n := v_n + 1;
  end loop;
  -- has_circle_perm_for، وhas_student_perm_for، وrecord_teacher_attendance، وlist_teacher_day، وteacher_offline_snapshot،
  -- وsmall_teacher_roster_ids
  if v_n <> 6 then raise exception 'المتوقع 6 دوال، وُجد %', v_n; end if;
end
$patch$;
