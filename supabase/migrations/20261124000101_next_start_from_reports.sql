-- D161 (ملاحظة المالك 2026-11-24): طالبة آخر نطاقها «من البقرة 231 إلى آل عمران 15» في تقرير أكتوبر المستورد، والتطبيق يقترح
-- الفاتحة 1 لأن الموضع التالي في الخادم كان من الأعمال المسجلة وحدها (والويب يقرأ ملاحظات التقرير بنفسه).
-- الآن: بلا عمل مسجَّل بموضع، يُؤخذ آخر نطاق من التقارير المستوردة، فيتفق الويب والتطبيق (آل عمران 16).
CREATE OR REPLACE FUNCTION private.next_work_start(p_student uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_dir text;
  v_start_juz int;
  v_last int;
  v_idx int;
begin
  if not private.has_student_perm('recitation.read', p_student) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'recitation.read'));
  end if;
  select sp.direction, sp.start_juz into v_dir, v_start_juz from public.student_progress sp where sp.student_id = p_student;
  -- آخر نطاق معروف: المسجَّل في النظام أو المقروء من تقرير شهري مستورد («من البقرة 231 إلى آل عمران 15»)، الأحدث أولاً
  select w.end_idx into v_last from public.student_work w
   where w.student_id = p_student and w.kind = 'new_memorization' and w.voided_at is null and w.end_idx is not null
   order by w.work_date desc, w.created_at desc limit 1;
  if v_last is null then
    select q.e into v_last from private.quran_map_ranges(p_student) q where q.src = 'imported' order by q.d desc limit 1;
  end if;
  v_idx := coalesce(private.next_ayah_idx(v_last, coalesce(v_dir, 'asc')), private.juz_entry_idx(coalesce(v_start_juz, case when v_dir = 'desc' then 30 else 1 end), coalesce(v_dir, 'asc')));
  return jsonb_build_object('start_idx', v_idx, 'juz', private.juz_of_idx(v_idx), 'direction', coalesce(v_dir, 'asc'), 'last_end_idx', v_last);
end
$function$

;
