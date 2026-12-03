# ملاحظات الخطة 101 — الرصد الأسبوعي (D245)

> الإغلاق: 2026-12-03. **منشورة** (PR #172 = main `65f68ee`، الإصدار 20261203072525، والتطبيق 1.4.0+5018 في صفحة التنزيل)، والنسخة الاحتياطية `/root/before-d245.dump`.

## ما نُفِّذ
- **القاعدة** (`20261203000201/202/203`): `circles.recording_mode` (يومي افتراضياً)، وجدول `weekly_attendance`، والدوال `set_circle_recording_mode` و`circle_week_status` و`record_weekly_attendance` و`my_weekly_due`. والتعديل بالاستبدال في النص القائم (كما في D243) لـ`list_circle_day` و`teacher_offline_snapshot` و`create_work_core` و`sync_dispatch`/`sync_op_scope` و`get_circle_month_export` و`build_monthly_report` و`teacher_app_home` و`enrollment_state_tick`، و`erase_student` يمسح الحضور الأسبوعي.
- **الإنجاز** يبقى في `student_work` بتاريخ نهاية الأسبوع، فحساب الصفحات والأجزاء والمقارنات والتقرير الشهري بلا تغيير.
- **الويب**: مفتاح «رصد يومي / رصد أسبوعي» في ترويسة الحلقة لمن له الصلاحية؛ وشاشة «رصد الأسبوع» هي شاشة الرصد نفسها بمربع «حضور الأسبوع» (عددان) بدل حاضر/غائب، وبلا «لم يحفظ»؛ وبطاقة تذكير في «يومي».
- **التطبيق 1.4.0+5018**: قسم «الرصد الأسبوعي» في «يومي»، وشاشة الحلقة بعدد الأيام و«حضور كامل للجميع»، وشاشة الرصد بلا حضور يومي، وتذكير في الرئيسية، والحفظ دون اتصال بعملية `weekly_attendance.record`.

## الاختبارات
- pgTAP `131_weekly_recording` (27) ناجحة، و`118_student_erase` محدَّث. والفاشلان `08_work` و`71_guardian_wa_summary` فاشلان على main نفسه قبل هذا العمل.
- Vitest: `permission-labels` ناجح؛ و`error-dictionary` يفشل بأسباب سابقة على main (`circle`، `student_not_in_center`، `active_in_other_circle`، `not_a_completed_student`)، لا بأسباب هذا العمل.
- Flutter: `flutter analyze` بلا ملاحظات، و`flutter test` كلها ناجحة (121) ومنها `weekly_recording_test`.

## لم يُتحقَّق منه
- الويب لم يُجرَّب في المتصفح (لا بيئة Supabase محلية كاملة). وتحقق النشر: صفحة الدخول 200، والهجرات الثلاث مطبَّقة، والصلاحية لستة أدوار، والحلقات الـ83 يومية كما كانت.
- البنود المؤجلة في `decisions.md` القسم 4 (D245).
