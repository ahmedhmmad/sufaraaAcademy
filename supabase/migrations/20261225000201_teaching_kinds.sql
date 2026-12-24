-- spec/125 §5-1: صفة المعلم حقل صريح على الشخص: تحفيظ، أو دورات، أو الاثنان. الفارغ = تحفيظ.

alter table public.profiles add column teaching_kinds text[]
  check (teaching_kinds is null or (cardinality(teaching_kinds) between 1 and 2 and teaching_kinds <@ array['hifz', 'course']::text[]));

-- التعبئة الأولى من التكليفات النشطة؛ ومن لا تكليف له يبقى فارغاً (تحفيظ)
update public.profiles p set teaching_kinds = x.kinds
  from (select ct.user_id, array_agg(distinct c.type order by c.type) as kinds
          from public.circle_teachers ct join public.circles c on c.id = ct.circle_id
         where ct.valid_to is null and c.active group by ct.user_id) x
 where x.user_id = p.id;

create function private.teaching_kinds_of(p_user uuid) returns text[]
language sql stable security definer set search_path = ''
as $$ select coalesce((select teaching_kinds from public.profiles where id = p_user), array['hifz']) $$;

-- تكليف المعلم بحلقة أو دورة يضيف صفتها فلا يناقض الحقلُ الواقع
create function private.circle_teachers_add_kind() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare v_type text;
begin
  select type into v_type from public.circles where id = new.circle_id;
  -- الفارغ = تحفيظ، فيُضاف إليه ولا يُستبدل
  update public.profiles set teaching_kinds = array(select distinct k from unnest(coalesce(teaching_kinds, array['hifz']) || v_type) k order by k)
   where id = new.user_id and not v_type = any (coalesce(teaching_kinds, array['hifz']));
  return null;
end
$$;
create trigger trg_circle_teachers_kind after insert on public.circle_teachers
  for each row when (new.valid_to is null) execute function private.circle_teachers_add_kind();

create function private.teaching_kinds(p_user uuid) returns text[]
language plpgsql stable security definer set search_path = ''
as $$
declare v_user uuid := coalesce(p_user, (select auth.uid()));
begin
  if not private.current_user_active() then perform private.raise_error('forbidden'); end if;
  if v_user <> (select auth.uid()) and not (private.has_permission('staff.read', null) or private.shares_center_with(v_user, 'staff.read')) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'staff.read'));
  end if;
  return private.teaching_kinds_of(v_user);
end
$$;

-- يعدّلها من يملك staff.manage في مركز المعلم؛ المعلم لا يعدّلها لنفسه
create function private.set_teaching_kinds(p_user uuid, p_kinds text[]) returns text[]
language plpgsql security definer set search_path = ''
as $$
declare v_kinds text[];
begin
  if not private.current_user_active() or p_user = (select auth.uid())
     or not (private.has_permission('staff.manage', null)
             or exists (select 1 from public.center_memberships m where m.user_id = p_user and m.active and m.role = 'teacher'
                           and private.has_permission('staff.manage', m.center_id))) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'staff.manage'));
  end if;
  if not exists (select 1 from public.center_memberships m where m.user_id = p_user and m.active and m.role = 'teacher') then
    perform private.raise_error('not_found');
  end if;
  v_kinds := array(select distinct k from unnest(coalesce(p_kinds, '{}')) k order by k);
  if cardinality(v_kinds) = 0 or not v_kinds <@ array['hifz', 'course']::text[] then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('teaching_kinds')));
  end if;
  update public.profiles set teaching_kinds = v_kinds where id = p_user;
  return v_kinds;
end
$$;

create function public.teaching_kinds(p_user uuid default null) returns text[]
language sql stable security invoker set search_path = ''
as $$ select private.teaching_kinds(p_user) $$;
create function public.set_teaching_kinds(p_user uuid, p_kinds text[]) returns text[]
language sql volatile security invoker set search_path = ''
as $$ select private.set_teaching_kinds(p_user, p_kinds) $$;

-- D186: «افتتاح حلقة تحفيظ» لمعلم التحفيظ وحده؛ فارغ الخيارات يخفي الزر في الويب والتطبيق الحالي
do $patch$
declare v_def text; v_new text;
begin
  v_def := pg_get_functiondef('private.teacher_open_circle_options()'::regprocedure);
  v_new := replace(v_def, 'where c.active',
                   'where c.active and ''hifz'' = any (private.teaching_kinds_of(v_actor))');
  if v_new = v_def then raise exception 'patch teacher_open_circle_options'; end if;
  execute v_new;

  v_def := pg_get_functiondef('private.teacher_open_circle(uuid,text,uuid,text,text,int,text[],int[],text,text,text,uuid)'::regprocedure);
  v_new := replace(v_def, 'perform private.require_perm(''circles.teacher_open'', p_center, ''hifz'');',
                   'perform private.require_perm(''circles.teacher_open'', p_center, ''hifz'');
  if not ''hifz'' = any (private.teaching_kinds_of(v_actor)) then
    perform private.raise_error(''forbidden'', jsonb_build_object(''permission'', ''circles.teacher_open'', ''reason'', ''not_hifz_teacher''));
  end if;');
  if v_new = v_def then raise exception 'patch teacher_open_circle'; end if;
  execute v_new;
end
$patch$;

revoke all on function private.teaching_kinds_of(uuid), private.circle_teachers_add_kind(), private.teaching_kinds(uuid),
  private.set_teaching_kinds(uuid, text[]), public.teaching_kinds(uuid), public.set_teaching_kinds(uuid, text[]) from public, anon, authenticated;
grant execute on function private.teaching_kinds(uuid), private.set_teaching_kinds(uuid, text[]),
  public.teaching_kinds(uuid), public.set_teaching_kinds(uuid, text[]) to authenticated;
notify pgrst, 'reload schema';
