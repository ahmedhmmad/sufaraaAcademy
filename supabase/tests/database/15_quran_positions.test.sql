-- الموضع القرآني (السورة والآية) وحدّ الجزء الأخير: 114 سورة، 6236 آية، الجزء 30 = 24 صفحة (96 ربعاً)
begin;
select plan(11);

select is((select count(*)::int from ref.surahs), 114, 'المرجع يحوي 114 سورة');
select is((select sum(ayah_count)::int from ref.surahs), 6236, 'ومجموع الآيات 6236');
select is((select count(*)::int from ref.surahs s where s.last_index - s.first_index + 1 <> s.ayah_count), 0, 'حدود كل سورة متسقة مع عدد آياتها');
select is((select last_index::int from ref.surahs where number = 114), 6236, 'آخر فهرس هو آخر آية في الناس');
select is((select count(*)::int from ref.surahs a join ref.surahs b on b.number = a.number + 1 where b.first_index <> a.last_index + 1), 0, 'الفهارس متصلة بين السور');

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'PS', 'ILS', 'UTC');
insert into public.profiles (id, full_name, username, account_kind, gender) values
  ('a0000000-0000-0000-0000-000000000011', 'طالب 1', 'student.one', 'student', 'm');
insert into public.students (id, profile_id, home_center_id, joined_at) values
  ('51000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000011', 'c0000000-0000-0000-0000-00000000000a', current_date - 60);

select is(public.quran_index(2, 1), 8, 'أول آية في البقرة فهرسها 8');
select is(public.quran_index(2, 287), null::int, 'آية خارج السورة: null');

select private.recompute_student_progress('51000000-0000-0000-0000-000000000001');
select is((select juz_limit_quarters from public.student_progress where student_id = '51000000-0000-0000-0000-000000000001'), 80::numeric, 'الجزء العادي: 20 صفحة (80 ربعاً)');

update public.student_progress set start_juz = 30 where student_id = '51000000-0000-0000-0000-000000000001';
select private.recompute_student_progress('51000000-0000-0000-0000-000000000001');
select is((select juz_limit_quarters from public.student_progress where student_id = '51000000-0000-0000-0000-000000000001'), 96::numeric, 'الجزء الأخير: 24 صفحة (96 ربعاً)');

update public.centers set settings = '{"juz_quarters": 8, "last_juz_quarters": 12}' where id = 'c0000000-0000-0000-0000-00000000000a';
select private.recompute_student_progress('51000000-0000-0000-0000-000000000001');
select is((select juz_limit_quarters from public.student_progress where student_id = '51000000-0000-0000-0000-000000000001'), 12::numeric, 'وحدّ الجزء الأخير قابل للضبط لكل مركز');

update public.student_progress set start_juz = 1 where student_id = '51000000-0000-0000-0000-000000000001';
select private.recompute_student_progress('51000000-0000-0000-0000-000000000001');
select is((select juz_limit_quarters from public.student_progress where student_id = '51000000-0000-0000-0000-000000000001'), 8::numeric, 'وغير الأخير يتبع juz_quarters');

select * from finish();
rollback;
