-- D185 (8) (بطلب المالك 2026-11-26: «اعمل إعادة احتساب للجميع بخصوص الأجزاء»)؛ ينفّذ بند D174-م «إعادة حساب الإنجازات لكل الطلاب».
-- الجزء الحالي وما أُتمّ من الأجزاء يُعادان من آخر موضع للطالب (الآية والسورة واتجاهه، D174) لكل طالب نشط في حلقة تحفيظ،
-- مرة واحدة عند النشر (والنسخة الاحتياطية قبل النشر من إجرائه). من أتمّ الثلاثين لا تُمسّ إتماماته، وبلا موضع: المحرك القديم بالأرباع.
-- والتقارير المعتمدة والإجماليات المستوردة ولوحة الأوائل لا يمسّها الحساب (D174 (3)).
do $$
declare
  r record;
  v_pos int := 0;
  v_q int := 0;
  v_moved int := 0;
  v_before int;
begin
  for r in
    select distinct e.student_id from public.enrollments e join public.circles c on c.id = e.circle_id
     where e.status = 'active' and c.active and c.type = 'hifz'
  loop
    select current_juz into v_before from public.student_progress where student_id = r.student_id;
    if private.student_last_idx(r.student_id) is null then v_q := v_q + 1; else v_pos := v_pos + 1; end if;
    perform private.recompute_student_progress(r.student_id);
    if (select current_juz from public.student_progress where student_id = r.student_id) is distinct from v_before then
      v_moved := v_moved + 1;
    end if;
  end loop;
  perform audit.log('progress_recomputed_all', 'circles', 'all', null, array['student_progress'],
                    jsonb_build_object('by_position', v_pos, 'by_quarters', v_q, 'current_juz_changed', v_moved, 'decision', 'D185'));
  raise notice 'D185: أُعيد حساب % طالباً من الموضع و% بالأرباع، وتغيّر الجزء الحالي لـ %', v_pos, v_q, v_moved;
end
$$;
