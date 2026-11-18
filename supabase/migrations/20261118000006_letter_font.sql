-- D124 (تتمة، طلب المالك 2026-11-18): خط الكتب الرسمية يُرفع من الإعدادات (عادي وعريض اختياري). الملف على قرص الخادم في
-- مجلد التوقيعات (لا يقرؤه أي مسار عام)، والإعداد يحفظ مفتاحه واسمه وامتداده. بلا خط مرفوع: Times New Roman ثم Amiri.
create function private.set_letter_font(p_weight int, p_key text, p_name text, p_ext text) returns text
language plpgsql security definer set search_path = ''
as $$
declare v_slot text := case p_weight when 700 then 'bold' else 'regular' end; v_cur jsonb; v_old text;
begin
  if not private.has_permission('settings.manage', null) then perform private.raise_error('forbidden', jsonb_build_object('permission', 'settings.manage')); end if;
  if p_key is not null and (p_key !~ '^[0-9a-f-]{36}\.(ttf|otf|woff2?)$' or p_ext !~ '^(ttf|otf|woff2?)$' or char_length(coalesce(p_name, '')) not between 1 and 120) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('file')));
  end if;
  select value into v_cur from public.app_settings where key = 'letter_font' for update;
  v_old := v_cur -> v_slot ->> 'key';
  v_cur := coalesce(v_cur, '{}'::jsonb) - v_slot
           || case when p_key is null then '{}'::jsonb else jsonb_build_object(v_slot, jsonb_build_object('key', p_key, 'name', p_name, 'ext', p_ext)) end;
  insert into public.app_settings (key, value, updated_at, updated_by) values ('letter_font', v_cur, now(), (select auth.uid()))
  on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = (select auth.uid());
  return v_old;
end
$$;
-- أسماء الخطين للعرض في الإعدادات (لا المفاتيح)
create function private.letter_font_names() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select case when private.has_permission('settings.manage', null) then
    jsonb_build_object('regular', (select value -> 'regular' ->> 'name' from public.app_settings where key = 'letter_font'),
                       'bold', (select value -> 'bold' ->> 'name' from public.app_settings where key = 'letter_font')) end
$$;
create function private.letter_font() returns jsonb
language sql stable security definer set search_path = ''
as $$ select value from public.app_settings where key = 'letter_font' $$;

create function public.set_letter_font(p_weight int, p_key text, p_name text, p_ext text) returns text
language sql volatile security invoker set search_path = '' as $$ select private.set_letter_font(p_weight, p_key, p_name, p_ext) $$;
create function public.letter_font_names() returns jsonb language sql stable security invoker set search_path = '' as $$ select private.letter_font_names() $$;
create function public.admin_letter_font() returns jsonb language sql stable security invoker set search_path = '' as $$ select private.letter_font() $$;
revoke all on function private.set_letter_font(int, text, text, text), private.letter_font_names(), private.letter_font(),
  public.set_letter_font(int, text, text, text), public.letter_font_names(), public.admin_letter_font() from public, anon, authenticated;
grant execute on function private.set_letter_font(int, text, text, text), private.letter_font_names(),
  public.set_letter_font(int, text, text, text), public.letter_font_names() to authenticated;
grant execute on function private.letter_font(), public.admin_letter_font() to service_role;
