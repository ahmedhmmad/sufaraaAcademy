-- تعديل D244 (مراجعة 2): طالب متوقف أو منقطع لا يُفشل العملية الجماعية كلها.
-- 1) رفع تقرير الشهر (D225): عمل المتوقف يُتخطّى ويُبلَّغ عنه تحذيراً برقم السطر في skipped (كتحذير progress_needs_permission).
-- 2) الحضور الأسبوعي (D245): المتوقف يُتخطّى ويُعاد في skipped بمعرّفه، بدل رفض الأسبوع للحلقة كلها.
-- 3) منع الرصد بصلاحية المستدعي (لا حاجة لـ DEFINER: الدوال المستدعية DEFINER أصلاً).
--    تنبيه: يعتمد على أن الكاتب يرى enrollments؛ كل كاتب اليوم دالة DEFINER. إن سُمح لدور بالإدراج مباشرة
--    وأخفت RLS عنه التسجيل، يمر المنع بصمت: أعِده DEFINER حينها.
-- 4) حضور الطالب اليومي: المتخطَّى بمُشغِّل D244 يُعاد في skipped (مراجعة 3)، فيعلّم التطبيق العملية للمراجعة
--    إن رُفضت إعادة المتقطّع «مسجّلاً» قبلها، بدل أن تُعدّ مطبَّقة بصمت.

create or replace function private.work_refuse_inactive_state() returns trigger
language plpgsql security invoker set search_path = ''
as $$
begin
  if exists (
    select 1 from public.enrollments e
     where e.student_id = new.student_id and e.circle_id = new.circle_id and e.status = 'active'
       and e.attendance_state in ('lapsed', 'paused')
       and new.work_date >= coalesce(e.state_since, e.start_date)
  ) then
    -- عمل من رفع ملف: يُتخطّى بصمت، ودالة الرفع تقرأ العلامة وتحذّر برقم السطر
    if new.import_job_id is not null then
      perform set_config('sufraa.work_skipped', '1', true);
      return null;
    end if;
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'enrollment_not_regular'));
  end if;
  return new;
end
$$;

do $patch$
declare
  v_def text;
  v_a text := 'v_n := (v_row ->> ''row'')::int;';
  v_b text := 'perform private.recompute_student_progress(v_student);';
  v_c text := '''student_not_enrolled_on_date'', ''student_id'', v_student));' || E'\n' || '    end if;';
  v_d text := '''duplicate'', false);';
  v_e text := 'v_out jsonb := ''[]'';';
begin
  v_def := pg_get_functiondef('private.import_teacher_month_sheet(uuid, date, text, text, text, jsonb)'::regprocedure);
  if (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a) <> 1
     or (length(v_def) - length(replace(v_def, v_b, ''))) / length(v_b) <> 1 then
    raise exception 'D244-م2: نص غير متوقع في import_teacher_month_sheet';
  end if;
  v_def := replace(v_def, v_a, v_a || ' perform set_config(''sufraa.work_skipped'', '''', true);');
  v_def := replace(v_def, v_b,
    'if current_setting(''sufraa.work_skipped'', true) = ''1'' then' || E'\n'
    || '      v_skipped := v_skipped || jsonb_build_object(''row'', v_n, ''reason'', ''enrollment_not_regular'');' || E'\n'
    || '    end if;' || E'\n    ' || v_b);
  execute v_def;

  v_def := pg_get_functiondef('private.record_weekly_attendance(uuid, date, jsonb, uuid)'::regprocedure);
  if (length(v_def) - length(replace(v_def, v_c, ''))) / length(v_c) <> 1
     or (length(v_def) - length(replace(v_def, v_d, ''))) / length(v_d) <> 1
     or (length(v_def) - length(replace(v_def, v_e, ''))) / length(v_e) <> 1 then
    raise exception 'D244-م2: نص غير متوقع في record_weekly_attendance';
  end if;
  v_def := replace(v_def, v_e, v_e || E'\n' || '  v_skip jsonb := ''[]'';');
  v_def := replace(v_def, v_c, v_c || E'\n'
    || '    if exists (select 1 from public.enrollments e where e.student_id = v_student and e.circle_id = p_circle and e.status = ''active''' || E'\n'
    || '               and e.attendance_state in (''lapsed'', ''paused'') and v_end >= coalesce(e.state_since, e.start_date)) then' || E'\n'
    || '      v_skip := v_skip || jsonb_build_array(jsonb_build_object(''student_id'', v_student, ''reason'', ''enrollment_not_regular''));' || E'\n'
    || '      continue;' || E'\n'
    || '    end if;');
  v_def := replace(v_def, v_d, '''duplicate'', false, ''skipped'', v_skip);');
  execute v_def;

  -- 4) record_student_attendance: الإدراج المتخطَّى (لا صف) يُجمع في skipped ولا يدخل items
  v_def := pg_get_functiondef('private.record_student_attendance(uuid, date, jsonb, uuid)'::regprocedure);
  v_a := 'returning * into r;' || E'\n' || '    end if;' || E'\n' || '    v_out := v_out ||';
  if (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a) <> 1
     or (length(v_def) - length(replace(v_def, v_d, ''))) / length(v_d) <> 1
     or (length(v_def) - length(replace(v_def, v_e, ''))) / length(v_e) <> 1 then
    raise exception 'D244-م3: نص غير متوقع في record_student_attendance';
  end if;
  v_def := replace(v_def, v_e, v_e || E'\n' || '  v_skip jsonb := ''[]'';');
  v_def := replace(v_def, v_a, 'returning * into r;' || E'\n'
    || '      if not found then' || E'\n'
    || '        v_skip := v_skip || jsonb_build_array(v_student);' || E'\n'
    || '        continue;' || E'\n'
    || '      end if;' || E'\n'
    || '    end if;' || E'\n' || '    v_out := v_out ||');
  v_def := replace(v_def, v_d, '''duplicate'', false, ''skipped'', v_skip);');
  execute v_def;
end
$patch$;
