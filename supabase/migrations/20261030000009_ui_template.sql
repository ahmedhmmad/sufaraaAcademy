-- قالب التصميم (D60): الشكل فقط (ألوان وأسطح)، دون أي تغيير في طريقة العمل. قالبان: classic (الحالي) و figma (الجديد).
-- يقرؤه كل مستخدم مسجَّل (للعرض)، ويغيّره من يملك settings.manage فقط، ويُدقَّق التغيير.
insert into public.app_settings (key, value) values ('ui_template', jsonb_build_object('template', 'classic')) on conflict (key) do nothing;

create function public.get_ui_template() returns text
language sql stable security invoker set search_path = ''
as $$ select coalesce((select value ->> 'template' from private.app_settings_row('ui_template')), 'classic') $$;

create function private.set_ui_template(p_template text) returns text
language plpgsql security definer set search_path = ''
as $$
begin
  if not private.has_permission('settings.manage', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'settings.manage'));
  end if;
  if p_template not in ('classic', 'figma') then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('template')));
  end if;
  insert into public.app_settings (key, value, updated_at, updated_by)
  values ('ui_template', jsonb_build_object('template', p_template), now(), (select auth.uid()))
  on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = excluded.updated_by;
  perform audit.log('ui_template_changed', 'app_settings', 'ui_template', null, array['template'], jsonb_build_object('template', p_template));
  return p_template;
end
$$;
revoke all on function private.set_ui_template(text) from public, anon;
grant execute on function private.set_ui_template(text) to authenticated;

create function public.set_ui_template(p_template text) returns text
language sql volatile security invoker set search_path = ''
as $$ select private.set_ui_template(p_template) $$;

revoke all on function public.get_ui_template(), public.set_ui_template(text) from public, anon;
grant execute on function public.get_ui_template(), public.set_ui_template(text) to authenticated;
