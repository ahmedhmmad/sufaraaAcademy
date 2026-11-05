-- إصلاح (2026-11-05): صفحة «الاستيراد من Excel» تفشل للجميع («permission denied for function can_grade_course»).
-- سياسة قراءة import_jobs (هجرة 20261103000001، 4E) تستدعي private.can_grade_course، وتنفيذها مسحوب من authenticated
-- منذ 20261101000007. الدالة تُرجع منطقياً لصاحب الطلب فقط (auth.uid())، فمنحها آمن.
grant execute on function private.can_grade_course(uuid) to authenticated;
