-- D185 (9) (بطلب المالك 2026-11-26): «المقارنات يمكن تفعيل/تعطيل مثلاً القراءة العربية من الأكثر اجتهاداً والأكثر حفظاً والأكثر
-- مراجعة والأكثر تسميعاً وهكذا»، و«ضع checkboxes لتفعيل أو تعطيل احتساب برنامج/برامج».
-- إعداد عام: لكل مقارنة البرامج المعطَّلة فيها. البرنامج المعطَّل لا يدخل تلك المقارنة ويبقى في غيرها وفي الترتيب الكامل.
-- get_leaderboard يعيده (programs_off) فيطبّقه الويب والتطبيق والتصدير بالطريقة نفسها.
-- المقارنات: score (الأكثر اجتهاداً)، sessions (تسميعاً)، new_pages (حفظاً)، review_pages (مراجعة)، reading_pages (قراءة عربية)، tathbeet_pages (تثبيتاً).

insert into public.app_settings (key, value) values ('leaderboard_programs', '{"off": {}}') on conflict (key) do nothing;

create function private.leaderboard_programs_off() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce((select value -> 'off' from public.app_settings where key = 'leaderboard_programs'), '{}'::jsonb)
$$;

create function private.set_leaderboard_programs(p_off jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  k text;
  v jsonb;
  v_clean jsonb := '{}';
begin
  if not private.has_permission('settings.manage', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'settings.manage'));
  end if;
  if p_off is null or jsonb_typeof(p_off) <> 'object' then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('off')));
  end if;
  for k, v in select * from jsonb_each(p_off) loop
    if k not in ('score', 'sessions', 'new_pages', 'review_pages', 'reading_pages', 'tathbeet_pages') or jsonb_typeof(v) <> 'array'
       or exists (select 1 from jsonb_array_elements_text(v) c where not exists (select 1 from public.hifz_programs h where h.code = c)) then
      perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('off'), 'category', k));
    end if;
    if jsonb_array_length(v) > 0 then
      v_clean := v_clean || jsonb_build_object(k, (select jsonb_agg(distinct c order by c) from jsonb_array_elements_text(v) c));
    end if;
  end loop;
  insert into public.app_settings (key, value, updated_at, updated_by)
  values ('leaderboard_programs', jsonb_build_object('off', v_clean), now(), (select auth.uid()))
  on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = (select auth.uid());
  return v_clean;
end
$$;

revoke all on function private.leaderboard_programs_off(), private.set_leaderboard_programs(jsonb) from public, anon;
grant execute on function private.leaderboard_programs_off(), private.set_leaderboard_programs(jsonb) to authenticated;
create function public.set_leaderboard_programs(p_off jsonb) returns jsonb
language sql security invoker set search_path = '' as $$ select private.set_leaderboard_programs(p_off) $$;
revoke all on function public.set_leaderboard_programs(jsonb) from public, anon;
grant execute on function public.set_leaderboard_programs(jsonb) to authenticated;

-- get_leaderboard يحمل الإعداد في مخرجه (موضعا الإرجاع كلاهما)
do $patch$
declare
  v_def text;
  v_n int;
  r record;
begin
  select pg_get_functiondef(p.oid) into v_def
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where p.proname = 'get_leaderboard' and n.nspname = 'private';
  if v_def is null then raise exception 'D185: private.get_leaderboard غير موجودة'; end if;
  for r in select * from (values
      ('''circles'', v_circles, ''circle'', null)', '''circles'', v_circles, ''circle'', null, ''programs_off'', private.leaderboard_programs_off())'),
      ('''circles'', v_circles, ''circle'', v_circle)', '''circles'', v_circles, ''circle'', v_circle, ''programs_off'', private.leaderboard_programs_off())')
    ) x(pat, rep) loop
    v_n := (length(v_def) - length(replace(v_def, r.pat, ''))) / length(r.pat);
    if v_n <> 1 then raise exception 'D185: get_leaderboard فيها % موضعاً للنمط %، والمتوقع 1', v_n, r.pat; end if;
    v_def := replace(v_def, r.pat, r.rep);
  end loop;
  execute v_def;
end
$patch$;
