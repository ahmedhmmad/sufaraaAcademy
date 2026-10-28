-- مسح البيانات التشغيلية كلها (مراكز، حلقات، طلاب، أعمال، حضور، اختبارات، طاقم) مع إبقاء: المدير وأدواره العامة،
-- والصلاحيات والإعدادات وسجل التدقيق. للاستعمال قبل استيراد بيانات حقيقية. خذ نسخة احتياطية قبله!
--   docker compose exec -T db psql -U postgres -v ON_ERROR_STOP=1 < scripts/reset-operational-data.sql
begin;
truncate
  public.student_work_revisions, public.student_work, public.student_juz_completions, public.student_progress,
  public.student_attendance, public.teacher_attendance, public.exam_reopen_log, public.exam_results, public.exam_candidates, public.exams,
  public.import_jobs, public.day_closures, public.circle_cancellations, public.circle_schedule_slots, public.circle_teachers,
  public.courses, public.enrollments, public.guardian_students, public.consents, public.students, public.circles,
  public.staff_details, public.center_memberships, public.centers
  cascade;
delete from public.user_permission_grants where user_id not in (select user_id from public.user_global_roles);
delete from public.devices where user_id not in (select user_id from public.user_global_roles);
delete from public.profiles where id not in (select user_id from public.user_global_roles);
delete from auth.users where id not in (select user_id from public.user_global_roles);
commit;
