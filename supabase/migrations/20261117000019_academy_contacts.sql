-- D116 (1): وسائل اتصال الأكاديمية في الإعدادات، وما عليه علامة «يظهر» يُكتب في ذيل المطبوعات PDF بدل السطر
-- المرسوم في صورة الورق. القراءة لكل مستخدم مسجَّل (تظهر في مطبوعاته)، والتعديل بصلاحية settings.manage.
insert into public.app_settings (key, value) values ('academy_contacts', jsonb_build_object(
  'fields', jsonb_build_object(
    'whatsapp', '00201039162430', 'phone', null, 'email', 'Sufaraalqran@gmail.com', 'website', 'sufaraaalquran.com',
    'address', null, 'facebook', null, 'youtube', null, 'telegram', null, 'instagram', null),
  'show', jsonb_build_array('whatsapp', 'email', 'website')))
on conflict (key) do nothing;

create function private.get_academy_contacts() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select case when private.current_user_active() then
    coalesce((select value from public.app_settings where key = 'academy_contacts'), '{"fields": {}, "show": []}'::jsonb) end
$$;
create function public.get_academy_contacts() returns jsonb
language sql stable security invoker set search_path = ''
as $$ select private.get_academy_contacts() $$;

create function private.set_academy_contacts(p_value jsonb) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  k text;
  v_fields jsonb := '{}';
  v_show jsonb := '[]';
  keys text[] := array['phone', 'whatsapp', 'email', 'website', 'address', 'facebook', 'youtube', 'telegram', 'instagram'];
begin
  if not private.has_permission('settings.manage', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'settings.manage'));
  end if;
  foreach k in array keys loop
    if char_length(coalesce(p_value -> 'fields' ->> k, '')) > 200 then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array(k)));
    end if;
    v_fields := v_fields || jsonb_build_object(k, nullif(btrim(coalesce(p_value -> 'fields' ->> k, '')), ''));
    if (p_value -> 'show') ? k and nullif(btrim(coalesce(p_value -> 'fields' ->> k, '')), '') is not null then
      v_show := v_show || to_jsonb(k);
    end if;
  end loop;
  insert into public.app_settings (key, value, updated_at, updated_by)
  values ('academy_contacts', jsonb_build_object('fields', v_fields, 'show', v_show), now(), (select auth.uid()))
  on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = (select auth.uid());
  return jsonb_build_object('fields', v_fields, 'show', v_show);
end
$$;
create function public.set_academy_contacts(p_value jsonb) returns jsonb
language sql volatile security invoker set search_path = ''
as $$ select private.set_academy_contacts(p_value) $$;

revoke all on function private.get_academy_contacts(), public.get_academy_contacts(),
  private.set_academy_contacts(jsonb), public.set_academy_contacts(jsonb) from public, anon;
grant execute on function private.get_academy_contacts(), public.get_academy_contacts(),
  private.set_academy_contacts(jsonb), public.set_academy_contacts(jsonb) to authenticated;
