-- D229: كل برامج التحفيظ النشطة مسموحة في كل حلقة تحفيظ (يعدّل D104 (1))
begin;
select plan(9);

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('b9290000-0000-0000-0000-000000000001', 'مركز البرامج', 'TAP', 'EG', 'EGP', 'UTC');
insert into public.circles (id, center_id, name, type, programs) values
  ('b9290000-0000-0000-0000-000000000021', 'b9290000-0000-0000-0000-000000000001', 'حلقة تحفيظ', 'hifz', '{hifz}');

select is((select programs from public.circles where id = 'b9290000-0000-0000-0000-000000000021'), private.hifz_circle_programs(),
  'حلقة تحفيظ جديدة بـ{hifz} تأخذ كل برامج التحفيظ');
select ok((select array['hifz', 'tathbeet', 'arabic_reading'] <@ programs from public.circles where id = 'b9290000-0000-0000-0000-000000000021'),
  'ومنها التحفيظ والتثبيت والقراءة العربية');
select ok(not exists (select 1 from public.hifz_programs h where h.code = any (private.hifz_circle_programs())
                        and (not h.active or h.course_program_id is not null)),
  'ولا برنامج موقوفاً ولا كتاب دورة فيها');

update public.circles set programs = '{hifz}' where id = 'b9290000-0000-0000-0000-000000000021';
select is((select programs from public.circles where id = 'b9290000-0000-0000-0000-000000000021'), private.hifz_circle_programs(),
  'تضييق برامج الحلقة لا يسري: تعود القائمة كاملة');

insert into public.hifz_programs (code, name, measure, position) values ('t_d229', 'برنامج تجربة', 'pages', 50);
select ok((select 't_d229' = any (programs) from public.circles where id = 'b9290000-0000-0000-0000-000000000021'),
  'برنامج تحفيظ جديد يُضاف إلى كل حلقات التحفيظ');
update public.hifz_programs set active = false where code = 't_d229';
select ok((select not ('t_d229' = any (programs)) from public.circles where id = 'b9290000-0000-0000-0000-000000000021'),
  'وإيقافه يزيله منها');

select is((select count(*)::int from public.circles where type = 'hifz' and programs is distinct from private.hifz_circle_programs()), 0,
  'كل حلقات التحفيظ القائمة على القائمة الكاملة');

-- تسجيل طالب ببرنامج «تثبيت» في حلقة كانت على {hifz} وحده
insert into public.profiles (id, full_name, username, account_kind) values
  ('b9290000-0000-0000-0000-000000000004', 'طالب التثبيت', 'test.tap.s', 'student');
insert into public.students (id, profile_id, home_center_id) values
  ('b9290000-0000-0000-0000-000000000014', 'b9290000-0000-0000-0000-000000000004', 'b9290000-0000-0000-0000-000000000001');
select lives_ok($$ insert into public.enrollments (student_id, circle_id, start_date, program) values
  ('b9290000-0000-0000-0000-000000000014', 'b9290000-0000-0000-0000-000000000021', '2026-09-01', 'tathbeet') $$,
  'التسجيل ببرنامج «تثبيت» مقبول');
insert into public.circles (id, center_id, name, type, programs) values
  ('b9290000-0000-0000-0000-000000000022', 'b9290000-0000-0000-0000-000000000001', 'دورة', 'course', '{}');
select is((select programs from public.circles where id = 'b9290000-0000-0000-0000-000000000022'), '{}'::text[],
  'الدورة لا يمسها الضبط');

select * from finish();
rollback;
