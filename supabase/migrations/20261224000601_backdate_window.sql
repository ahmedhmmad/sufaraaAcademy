-- spec/124 (بطلب المالك 2026-12-24): مهلة التسجيل لأيام سابقة رقم واحد للأكاديمية كلها، يضبطه مدير النظام وحده.
-- كانت لكل مركز (centers.settings.sync_backdate_days، الافتراضي 7) بلا شاشة لتغييرها.
-- الدوال القائمة كلها تقرأ private.teacher_backdate_days، فيكفي تغييرها. وإضافة المزامنة دون اتصال (D140) كما هي.

insert into public.app_settings (key, value) values ('backdate_window', '{"days": 7}') on conflict (key) do nothing;

create function private.backdate_window_days() returns int
language sql stable security definer set search_path = ''
as $$ select coalesce((select (value ->> 'days')::int from public.app_settings where key = 'backdate_window'), 7) $$;

-- p_center باقٍ في التوقيع لأن الدوال القائمة تستدعيه، ولم يعد يغيّر النتيجة
create or replace function private.teacher_backdate_days(p_center uuid) returns int
language sql stable security definer set search_path = ''
as $$
  select private.backdate_window_days()
       + greatest(0, least(14, coalesce(nullif(current_setting('sufraa.sync_extra_days', true), '')::int, 0)))
$$;

-- قيمة المركز لم تعد تُقرأ: تُحذف حتى لا تبدو سارية
update public.centers set settings = settings - 'sync_backdate_days' where settings ? 'sync_backdate_days';

create function private.backdate_window_settings() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('days', private.backdate_window_days())
$$;

create function private.set_backdate_window(p_days int) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_system_admin() then
    perform private.raise_error('forbidden', jsonb_build_object('reason', 'system_admin_only'));
  end if;
  if p_days is null or p_days not between 0 and 90 then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('days')));
  end if;
  insert into public.app_settings (key, value, updated_at, updated_by)
  values ('backdate_window', jsonb_build_object('days', p_days), now(), (select auth.uid()))
  on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = (select auth.uid());
  return jsonb_build_object('days', p_days);
end
$$;

revoke all on function private.backdate_window_days(), private.backdate_window_settings(), private.set_backdate_window(int) from public, anon;
grant execute on function private.backdate_window_days(), private.backdate_window_settings(), private.set_backdate_window(int) to authenticated, service_role;

create function public.backdate_window_settings() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.backdate_window_settings() $$;
create function public.set_backdate_window(p_days int) returns jsonb
language sql security invoker set search_path = '' as $$ select private.set_backdate_window(p_days) $$;
revoke all on function public.backdate_window_settings(), public.set_backdate_window(int) from public, anon;
grant execute on function public.backdate_window_settings(), public.set_backdate_window(int) to authenticated;
