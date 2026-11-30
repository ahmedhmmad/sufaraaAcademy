-- D225 م-4: الرفع الجماعي لتقارير المعلمين (الإدارة والمشرف): حلقات التحفيظ النشطة التي يملك المستخدم رفع تقاريرها،
-- بمركزها ومعلميها الحاليين، ليُطابَق كل ملف بحلقته من اسم المحفظ والمركز في ترويسته.
create function private.teacher_sheet_circles() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', c.id, 'name', c.name, 'center_id', c.center_id, 'center', ce.name,
           'teachers', coalesce((select jsonb_agg(p.full_name order by (ct.kind = 'main') desc, p.full_name)
                                   from public.circle_teachers ct join public.profiles p on p.id = ct.user_id
                                  where ct.circle_id = c.id and ct.valid_to is null), '[]'::jsonb))
           order by ce.name, c.name), '[]'::jsonb)
  from public.circles c join public.centers ce on ce.id = c.center_id
  where c.type = 'hifz' and c.active and private.has_circle_perm('reports.import_teacher_sheet', c.id)
$$;
revoke all on function private.teacher_sheet_circles() from public, anon, authenticated;
grant execute on function private.teacher_sheet_circles() to authenticated;
create function public.teacher_sheet_circles() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.teacher_sheet_circles() $$;
revoke all on function public.teacher_sheet_circles() from public, anon;
grant execute on function public.teacher_sheet_circles() to authenticated;
