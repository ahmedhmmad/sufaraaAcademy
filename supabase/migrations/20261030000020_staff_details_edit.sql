-- تعديل بيانات العضو (D73): الاسم والجوال من profiles، والبيانات المهنية من staff_details. بصلاحية staff.manage على أحد مراكز العضو أو عامة.
-- الهوية تُحفظ كاملة وتُعرض مقنّعة لمن لا يملك الاطلاع الكامل (كما في get_staff_details).

create function private.set_staff_details(
  p_user uuid, p_full_name text, p_phone text, p_national_id text, p_marital_status text, p_residence text,
  p_qualification text, p_ijaza text, p_memorized text, p_is_muthbit boolean, p_monthly_reward text
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_ok boolean;
  v_phone text := case when p_phone is null then null when btrim(p_phone) = '' then null else btrim(p_phone) end;
begin
  if not exists (select 1 from public.profiles where id = p_user) then perform private.raise_error('not_found'); end if;
  v_ok := private.has_permission('staff.manage', null)
    or exists (select 1 from public.center_memberships m where m.user_id = p_user and m.active and private.has_permission('staff.manage', m.center_id));
  if not v_ok then perform private.raise_error('forbidden', jsonb_build_object('permission', 'staff.manage')); end if;

  begin
    update public.profiles set
      full_name = coalesce(nullif(btrim(p_full_name), ''), full_name),
      phone = v_phone
    where id = p_user;
  exception when check_violation or not_null_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('full_name', 'phone')));
  end;

  begin
    insert into public.staff_details (user_id, national_id, marital_status, residence, qualification, ijaza, memorized, is_muthbit, monthly_reward)
    values (p_user, nullif(btrim(p_national_id), ''), nullif(btrim(p_marital_status), ''), nullif(btrim(p_residence), ''),
            nullif(btrim(p_qualification), ''), nullif(btrim(p_ijaza), ''), nullif(btrim(p_memorized), ''), p_is_muthbit,
            nullif(btrim(p_monthly_reward), ''))
    on conflict (user_id) do update set
      national_id = excluded.national_id, marital_status = excluded.marital_status, residence = excluded.residence,
      qualification = excluded.qualification, ijaza = excluded.ijaza, memorized = excluded.memorized,
      is_muthbit = excluded.is_muthbit, monthly_reward = excluded.monthly_reward;
  exception when check_violation then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('national_id', 'marital_status', 'residence', 'qualification', 'monthly_reward')));
  end;
  return jsonb_build_object('user_id', p_user, 'saved', true);
end
$$;

create function public.set_staff_details(
  p_user uuid, p_full_name text default null, p_phone text default null, p_national_id text default null, p_marital_status text default null,
  p_residence text default null, p_qualification text default null, p_ijaza text default null, p_memorized text default null,
  p_is_muthbit boolean default null, p_monthly_reward text default null
) returns jsonb language sql volatile security invoker set search_path = ''
as $$ select private.set_staff_details(p_user, p_full_name, p_phone, p_national_id, p_marital_status, p_residence, p_qualification, p_ijaza, p_memorized, p_is_muthbit, p_monthly_reward) $$;

revoke all on function private.set_staff_details(uuid, text, text, text, text, text, text, text, text, boolean, text) from public, anon;
grant execute on function private.set_staff_details(uuid, text, text, text, text, text, text, text, text, boolean, text) to authenticated;
revoke all on function public.set_staff_details(uuid, text, text, text, text, text, text, text, text, boolean, text) from public, anon;
grant execute on function public.set_staff_details(uuid, text, text, text, text, text, text, text, text, boolean, text) to authenticated;
