-- نحسب صلاحية القراءة العامة مرة لكل استعلام. تحققها يكفي في الدالة الأصلية لأي مركز،
-- ويضمن المفتاح الخارجي غير القابل لـ NULL وجود الطالب لكل تسجيل.
-- لغير أصحاب الصلاحية العامة يستمر فحص الطالب نفسه بجميع النطاقات الحالية.
alter policy students_select on public.students
  using (
    (select private.has_permission('students.read', null))
    or private.has_student_perm('students.read', id)
  );

alter policy enrollments_select on public.enrollments
  using (
    (select private.has_permission('students.read', null))
    or private.has_student_perm('students.read', student_id)
  );
