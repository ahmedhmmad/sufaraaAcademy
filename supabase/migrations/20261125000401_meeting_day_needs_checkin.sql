-- D171 (تصحيح، 2026-11-25): يوم الانعقاد في التقارير = يوم في جدول الحلقة، أو يوم أقرّ فيه معلم الحلقة بحضوره
-- وسُجّل فيه حضور طالب أو رصد للحلقة (نص المالك: «إذا أقرّ المعلم أنه حضر الحلقة وبدأ يُدخل أعمال الطلاب»).
-- كانت الصيغة الأولى تعدّ أي يوم فيه رصد، فصارت إجماليات الشهر المستوردة من تقارير المعلمين (مؤرخة بآخر الشهر،
-- بلا إقرار) «يوم دوام» و«يوم غياب» للمحفظ و«يوم حضور» لكل طالب في تقرير أكتوبر.
create or replace function private.circle_met_on(p_circle uuid, p_date date) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.circle_schedule_slots sl where sl.circle_id = p_circle and sl.weekday = extract(isodow from p_date)::smallint
                 and sl.valid_from <= p_date and (sl.valid_to is null or sl.valid_to >= p_date))
      or (exists (select 1 from public.teacher_attendance ta
                    join public.circle_teachers ct on ct.user_id = ta.user_id and ct.circle_id = p_circle
                     and ct.valid_from <= p_date and (ct.valid_to is null or ct.valid_to >= p_date)
                   where ta.work_date = p_date and ta.status = 'present')
          and (exists (select 1 from public.student_attendance sa where sa.circle_id = p_circle and sa.work_date = p_date)
               or exists (select 1 from public.student_work w where w.circle_id = p_circle and w.work_date = p_date and w.voided_at is null)))
$$;
