-- D228 ن-2 (spec/92): سياق رفع التقرير يحمل can_create_student (صلاحية students.create_from_sheet على الحلقة)
-- وcenter_id (مركز الحلقة الذي يُنشأ فيه الطالب الجديد). يُستبدل السطر وحده من التعريف الحالي، ويُتحقق من وجوده.
do $patch$
declare
  v_def text;
  v_old text := '''can_change_program'', private.has_permission(''enrollments.manage'', c.center_id),';
begin
  v_def := pg_get_functiondef('private.teacher_sheet_context(uuid, date)'::regprocedure);
  if position(v_old in v_def) = 0 then raise exception 'teacher_sheet_context: السطر المتوقع غير موجود'; end if;
  v_def := replace(v_def, v_old, v_old || '
    ''can_create_student'', private.has_circle_perm(''students.create_from_sheet'', p_circle),
    ''center_id'', c.center_id,');
  execute v_def;
end
$patch$;
