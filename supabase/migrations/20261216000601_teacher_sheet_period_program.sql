-- تقرير المعلم لشهر مضى (بلاغ المالك 2026-12-14): طالب تغيّر برنامجه في شهر لاحق كان يُقارن ملفه ببرنامجه اليوم،
-- فيظهر «سيتغير البرنامج» ويُعاد برنامجه الحالي إلى برنامج الملف. البيانات القديمة لا تمس الجديدة:
-- (1) teacher_sheet_context: برنامج الطالب في آخر يوم من شهر التقرير (D237 enrollment_program_at) لا برنامجه اليوم،
--     ومعه program_now وpast_month وcan_backdate_program (settings.manage، كتغيير البرنامج بتاريخ ماضٍ في D237).
-- (2) import_teacher_month_sheet: يقارن برنامج الملف ببرنامج الطالب في الشهر ويقيس العمل به. وإن اختلف في شهر مضى
--     تُسجَّل فترة برنامج من أول الشهر (للإدارة وحدها، كـD237) وتبقى الفترات اللاحقة وبرنامجه الحالي كما هي؛
--     والشهر الجاري كما كان. يُستبدل كل مقطع من التعريف الحالي ويُتحقق من وجوده مرة واحدة.
do $patch$
declare
  v_def text;
  v_a text := '''program'', e.program,';
  v_b text := '''can_change_program'', private.has_permission(''enrollments.manage'', c.center_id),';
begin
  v_def := pg_get_functiondef('private.teacher_sheet_context(uuid, date)'::regprocedure);
  if (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a) <> 1
     or (length(v_def) - length(replace(v_def, v_b, ''))) / length(v_b) <> 1 then
    raise exception 'teacher_sheet_context: المقطع المتوقع غير موجود أو مكرر';
  end if;
  v_def := replace(v_def, v_a, '''program'', private.enrollment_program_at(e.id, least(v_end - 1, current_date)), ''program_now'', e.program,');
  v_def := replace(v_def, v_b, v_b || '
    ''past_month'', v_end <= date_trunc(''month'', current_date)::date,
    ''can_backdate_program'', private.has_permission(''settings.manage'', null),');
  execute v_def;
end
$patch$;

do $patch$
declare
  v_def text;
  v_a text := 'if v_program is not null and v_program is distinct from e.program then';
  v_b text := 'update public.enrollments set program = v_program where id = e.id;';
  v_c text := 'v_measure := coalesce(private.program_measure(coalesce(v_program, e.program)), ''quran'');';
begin
  v_def := pg_get_functiondef('private.import_teacher_month_sheet(uuid, date, text, text, text, jsonb)'::regprocedure);
  if (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a) <> 1
     or (length(v_def) - length(replace(v_def, v_b, ''))) / length(v_b) <> 1
     or (length(v_def) - length(replace(v_def, v_c, ''))) / length(v_c) <> 1 then
    raise exception 'import_teacher_month_sheet: المقطع المتوقع غير موجود أو مكرر';
  end if;
  v_def := replace(v_def, v_a, 'if v_program is not null and v_program is distinct from private.enrollment_program_at(e.id, v_date) then');
  v_def := replace(v_def, v_b, $new$if v_end > date_trunc('month', current_date)::date then
        update public.enrollments set program = v_program where id = e.id;
      else
        -- شهر مضى: فترة برنامج من أول الشهر فقط، ولا يمس ما بعدها (D237: التاريخ الماضي للإدارة)
        if not private.has_permission('settings.manage', null) then
          perform private.raise_error('forbidden', jsonb_build_object('permission', 'settings.manage', 'reason', 'backdated_program', 'row', v_n));
        end if;
        if exists (select 1 from public.enrollment_program_periods pp
                    where pp.enrollment_id = e.id and pp.valid_from > greatest(v_start, e.start_date) and pp.valid_from <= v_date) then
          perform private.raise_error('invalid_state', jsonb_build_object('reason', 'program_changed_within_month', 'row', v_n));
        end if;
        -- ما بعد الشهر يبقى على برنامجه قبل الرفع (فترة من أول الشهر التالي إن لم تكن)
        insert into public.enrollment_program_periods (enrollment_id, valid_from, program, course_program_id, student_id, set_by)
        values (e.id, v_end, private.enrollment_program_at(e.id, v_end), e.course_program_id, e.student_id, v_actor)
        on conflict (enrollment_id, valid_from) do nothing;
        insert into public.enrollment_program_periods (enrollment_id, valid_from, program, course_program_id, student_id, set_by)
        values (e.id, greatest(v_start, e.start_date), v_program, e.course_program_id, e.student_id, v_actor)
        on conflict (enrollment_id, valid_from) do update set program = excluded.program, set_by = excluded.set_by, set_at = now();
        perform private.sync_enrollment_program(e.id);
      end if;$new$);
  v_def := replace(v_def, v_c, 'v_measure := coalesce(private.program_measure(coalesce(v_program, private.enrollment_program_at(e.id, v_date))), ''quran'');');
  execute v_def;
end
$patch$;
