-- D230 (spec/93): مزامنة الركيزة. المفتاح يُكتب ولا يُقرأ، والضبط لمن يملك settings.rakeeza، والتطبيق لـ service_role وحده؛
-- الشعب (ربط بالاسم وحلقة تحفيظ لكل شعبة بمحفّظها)، والطلاب (الهوية آلياً، والشبيه للمراجعة، والجديد يُنشأ)، والنقل والفصل، والحضور (الركيزة تغلب).
begin;
select plan(46);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal1', 'role', 'authenticated')::text, true)
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('b2300000-0000-0000-0000-000000000001', 'مدرسة الاختبار', 'TRK', 'EG', 'EGP', 'UTC');
update private.rakeeza_settings set center_id = 'b2300000-0000-0000-0000-000000000001';
insert into public.profiles (id, full_name, username, account_kind) values
  ('b2300000-0000-0000-0000-0000000000a1', 'مدير', 'test.rk.admin', 'staff'),
  ('b2300000-0000-0000-0000-0000000000a2', 'سكرتير', 'test.rk.sec', 'staff'),
  ('b2300000-0000-0000-0000-0000000000a3', 'محفظ الاختبار', 'test.rk.teacher', 'staff');
insert into public.user_global_roles (user_id, role) values
  ('b2300000-0000-0000-0000-0000000000a1', 'admin'),
  ('b2300000-0000-0000-0000-0000000000a2', 'secretary');
insert into public.staff_details (user_id, whatsapp) values ('b2300000-0000-0000-0000-0000000000a3', '0501234567');
insert into public.circles (id, center_id, name, type) values
  ('b2300000-0000-0000-0000-000000000c01', 'b2300000-0000-0000-0000-000000000001', 'اللغة العربية - الأول أ', 'course'),
  ('b2300000-0000-0000-0000-000000000c04', 'b2300000-0000-0000-0000-000000000001', 'اللغة العربية - الرابع', 'course');
-- طالبان قائمان (من الاستيراد اليدوي): الأول بهوية، والثاني بلا هوية
insert into public.profiles (id, full_name, username, account_kind, national_id_hash) values
  ('b2300000-0000-0000-0000-0000000000b1', 'محمد علي', 'test.rk.s1', 'student', repeat('a', 64)),
  ('b2300000-0000-0000-0000-0000000000b2', 'أحمد سالم', 'test.rk.s2', 'student', null);
insert into public.students (id, profile_id, home_center_id) values
  ('b2300000-0000-0000-0000-0000000000d1', 'b2300000-0000-0000-0000-0000000000b1', 'b2300000-0000-0000-0000-000000000001'),
  ('b2300000-0000-0000-0000-0000000000d2', 'b2300000-0000-0000-0000-0000000000b2', 'b2300000-0000-0000-0000-000000000001');
insert into public.enrollments (student_id, circle_id, start_date) values
  ('b2300000-0000-0000-0000-0000000000d1', 'b2300000-0000-0000-0000-000000000c01', '2026-10-15');

-- ── الإعداد ──
select pg_temp.login('b2300000-0000-0000-0000-0000000000a2');
set local role authenticated;
select throws_ok($$select public.get_rakeeza_settings()$$, 'P0001', 'forbidden', 'بلا settings.rakeeza: لا يرى الإعداد');
select throws_ok($$select public.set_rakeeza_key('v1:a:b:c', 'abcd')$$, 'P0001', 'forbidden', 'ولا يضبط المفتاح');
select throws_ok($$select * from private.rakeeza_settings$$, '42501', null, 'ولا يقرأ الجدول');
reset role;

select pg_temp.login('b2300000-0000-0000-0000-0000000000a1');
set local role authenticated;
select is(public.get_rakeeza_settings() -> 'has_key', 'false'::jsonb, 'المدير يرى الإعداد: لا مفتاح بعد');
select throws_ok($$select public.set_rakeeza_settings(true, 'https://abc.supabase.co', 'eyJhbGciOiJIUzI1NiJ9.e30.sig_abc_def', 'b2300000-0000-0000-0000-000000000001')$$,
  'P0001', 'invalid_state', 'لا تفعيل بلا مفتاح');
select throws_ok($$select public.set_rakeeza_key('rkz_plain_key_here', 'here')$$, 'P0001', 'validation_failed', 'المفتاح غير المشفَّر يُرفض');
select is(public.set_rakeeza_key('v1:aXY:dGFn:Y3Q', 'k9Z1') ->> 'key_last4', 'k9Z1', 'يُحفظ المشفَّر ويظهر آخر 4 أحرف');
select ok(not (public.get_rakeeza_settings() ? 'key_enc'), 'الحالة لا تحمل المفتاح المشفَّر');
select throws_ok($$select public.set_rakeeza_settings(false, 'http://evil.example.com', null, null)$$, 'P0001', 'validation_failed', 'رابط غير supabase.co يُرفض');
select is(public.set_rakeeza_settings(true, 'https://abc.supabase.co/', 'eyJhbGciOiJIUzI1NiJ9.e30.sig_abc_def', 'b2300000-0000-0000-0000-000000000001') ->> 'base_url',
  'https://abc.supabase.co', 'التفعيل بالرابط (بلا / أخيرة) والمفتاح العام والمركز');
select throws_ok($$select public.admin_rakeeza_runtime()$$, '42501', null, 'المستخدم لا يقرأ المفتاح المشفَّر');
select throws_ok($$select public.admin_rakeeza_students('b2300000-0000-0000-0000-0000000000a1', '[]')$$, '42501', null, 'ولا يطبّق المزامنة بنفسه');
reset role;

-- ── التشغيل ──
set local role service_role;
select ok((public.admin_rakeeza_runtime() ->> 'key_enc') = 'v1:aXY:dGFn:Y3Q', 'service_role يقرأ المشفَّر');
create temp table run as select public.admin_rakeeza_begin('manual', 'b2300000-0000-0000-0000-0000000000a1') as r;
select ok((select r ? 'run_id' from run), 'بداية تشغيل');
select throws_ok($$select public.admin_rakeeza_begin('timer', null)$$, 'P0001', 'conflict', 'لا تشغيلان معاً');

-- المحفّظون: الجوال 00966501234567 يطابق واتساب الموظف 0501234567 (آخر 9 أرقام)
select is(public.admin_rakeeza_teachers('b2300000-0000-0000-0000-0000000000a1',
  '[{"id":"b2300000-0000-0000-0000-00000000aa01","full_name":"الشيخ","phone":"00966501234567","active":true,"deleted":false},
    {"id":"b2300000-0000-0000-0000-00000000aa02","full_name":"مجهول","phone":null,"active":true,"deleted":false}]') ->> 'teachers_linked', '1',
  'محفّظ يُربط بالجوال، ومجهول الجوال للمراجعة');

select is(public.admin_rakeeza_programs('b2300000-0000-0000-0000-0000000000a1', $j$[
  {"id":"b2300000-0000-0000-0000-00000000ab01","kind":"course","name":"قراءة عربية","deleted":false,"sections":[
     {"id":"b2300000-0000-0000-0000-00000000ac01","name":"الأول أ","active":true,"deleted":false},
     {"id":"b2300000-0000-0000-0000-00000000ac04","name":"الرابع أ","active":true,"deleted":false},
     {"id":"b2300000-0000-0000-0000-00000000ac05","name":"الخامس أ","active":true,"deleted":false}]},
  {"id":"b2300000-0000-0000-0000-00000000ab02","kind":"hifz_circle","name":"تحفيظ القرآن الكريم","deleted":false,"sections":[
     {"id":"b2300000-0000-0000-0000-00000000ad01","name":"الأول أ","teacher_id":"b2300000-0000-0000-0000-00000000aa01","days":["sun","tue"],"active":true,"deleted":false}]}
]$j$) - 'sections', '{"hifz_created": 1, "hifz_updated": 0, "courses_linked": 2, "courses_review": 1, "courses_created": 0, "teachers_assigned": 1}'::jsonb,
  'شعبتان تُربطان بالاسم (والرابع أ بالصف وحده)، والخامس للمراجعة، وحلقة تحفيظ تُنشأ بمحفّظها');
reset role;
select is((select l.sufraa_id from private.rakeeza_links l where l.kind = 'section' and l.rakeeza_id = 'b2300000-0000-0000-0000-00000000ac04'),
  'b2300000-0000-0000-0000-000000000c04'::uuid, '«الرابع أ» ← «اللغة العربية - الرابع»');
create temp table hz as select l.sufraa_id as id from private.rakeeza_links l where l.kind = 'section' and l.rakeeza_id = 'b2300000-0000-0000-0000-00000000ad01';
select is((select c.name || '|' || c.type from public.circles c join hz on hz.id = c.id), 'تحفيظ - الأول أ|hifz', 'حلقة التحفيظ في مركز الركيزة');
select is((select t.user_id from public.circle_teachers t join hz on hz.id = t.circle_id where t.kind = 'main' and t.valid_to is null),
  'b2300000-0000-0000-0000-0000000000a3'::uuid, 'ومحفّظها الرئيسي من ربط الجوال');
select is((select array_agg(s.weekday order by s.weekday) from public.circle_schedule_slots s join hz on hz.id = s.circle_id where s.valid_to is null),
  array[2, 7]::smallint[], 'وأيامها الأحد والثلاثاء');

-- الطلاب
grant select on hz to service_role;
set local role service_role;
create temp table st as select public.admin_rakeeza_students('b2300000-0000-0000-0000-0000000000a1', $j$[
  {"id":"b2300000-0000-0000-0000-00000000ae01","full_name":"محمد علي حسن","birth_date":"2015-03-02","gender":"male","phone":"00201001234567",
   "guardian_name":"علي","guardian_phone":"00201009999999","id_hash":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","username":"12345678901230",
   "enrollments":[{"id":"b2300000-0000-0000-0000-00000000af01","section_id":"b2300000-0000-0000-0000-00000000ac01","status":"active","enrolled_at":"2026-09-01T06:00:00+00:00"},
                  {"id":"b2300000-0000-0000-0000-00000000af02","section_id":"b2300000-0000-0000-0000-00000000ad01","status":"active","enrolled_at":"2026-09-01T06:00:00+00:00"}],
   "extra":{"guardian_relation":"أب"},"deleted":false},
  {"id":"b2300000-0000-0000-0000-00000000ae02","full_name":"احمد سالم","gender":"male","id_hash":null,"username":null,
   "enrollments":[{"id":"b2300000-0000-0000-0000-00000000af03","section_id":"b2300000-0000-0000-0000-00000000ac01","status":"active"}],"deleted":false},
  {"id":"b2300000-0000-0000-0000-00000000ae03","full_name":"خالد عمر","gender":"male","id_hash":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
   "id_enc":"v1:aaa:bbb:ccc","id_last4":"1234","username":"98765432101234",
   "enrollments":[{"id":"b2300000-0000-0000-0000-00000000af04","section_id":"b2300000-0000-0000-0000-00000000ac04","status":"active"}],"deleted":false},
  {"id":"b2300000-0000-0000-0000-00000000ae04","full_name":"محذوف لا نعرفه","id_hash":null,"username":null,"enrollments":[],"deleted":true}
]$j$) as r;
select is((select r -> 'counts' ->> 'students_auto' || '|' || (r -> 'counts' ->> 'students_review') || '|' || jsonb_array_length(r -> 'create') from st),
  '1|1|1', 'الهوية ← ربط آلي، والشبيه بالاسم ← مراجعة، والجديد ← إنشاء، والمحذوف المجهول يُتجاهل');
select is((select r -> 'errors' from st), '[]'::jsonb, 'بلا أخطاء');
reset role;
select is((select full_name from public.profiles where id = 'b2300000-0000-0000-0000-0000000000b1'), 'محمد علي حسن', 'الركيزة تغلب في الاسم');
select is((select whatsapp || '|' || guardian_phone from public.student_details where student_id = 'b2300000-0000-0000-0000-0000000000d1'),
  '+201001234567|+201009999999', 'والجوالان بصيغة +');
select is((select count(*)::int from public.enrollments e where e.student_id = 'b2300000-0000-0000-0000-0000000000d1' and e.status = 'active'), 2,
  'تسجيل الدورة القائم يُربط ولا يتكرر، ويُضاف تسجيل حلقة التحفيظ');
select is((select e.program from public.enrollments e join hz on hz.id = e.circle_id where e.student_id = 'b2300000-0000-0000-0000-0000000000d1'), 'hifz',
  'بالبرنامج الافتراضي');
select ok((select l.data -> 'candidates' @> '[{"student_id":"b2300000-0000-0000-0000-0000000000d2"}]' from private.rakeeza_links l
            where l.kind = 'student' and l.rakeeza_id = 'b2300000-0000-0000-0000-00000000ae02'), 'المراجعة تقترح الطالب الشبيه');

set local role service_role;
select is(public.admin_rakeeza_create_student('b2300000-0000-0000-0000-0000000000a1', 'b2300000-0000-0000-0000-0000000000b3', '98765432101234', $j$
  {"id":"b2300000-0000-0000-0000-00000000ae03","full_name":"خالد عمر","gender":"male","id_hash":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
   "id_enc":"v1:aaa:bbb:ccc","id_last4":"1234",
   "enrollments":[{"id":"b2300000-0000-0000-0000-00000000af04","section_id":"b2300000-0000-0000-0000-00000000ac04","status":"active"}],"deleted":false}$j$) ->> 'enrolled',
  '1', 'الطالب الجديد يُنشأ في مركز الركيزة ويُسجَّل في دورة شعبته');
select is((select p.username::text || '|' || p.must_change_password from public.profiles p where p.id = 'b2300000-0000-0000-0000-0000000000b3'),
  '98765432101234|true', 'باسم دخول = الهوية وتغيير الكلمة إلزامي');

-- النقل: التسجيل القديم يُغلق «منقولاً» ويُفتح الجديد
set local role service_role;
select is(public.admin_rakeeza_students('b2300000-0000-0000-0000-0000000000a1', $j$[
  {"id":"b2300000-0000-0000-0000-00000000ae01","full_name":"محمد علي حسن","id_hash":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
   "enrollments":[{"id":"b2300000-0000-0000-0000-00000000af01","section_id":"b2300000-0000-0000-0000-00000000ac01","status":"transferred","ended_at":"2026-11-10T08:12:00+00:00"},
                  {"id":"b2300000-0000-0000-0000-00000000af05","section_id":"b2300000-0000-0000-0000-00000000ac04","status":"active","enrolled_at":"2026-11-10T08:12:00+00:00"},
                  {"id":"b2300000-0000-0000-0000-00000000af02","section_id":"b2300000-0000-0000-0000-00000000ad01","status":"active"}],"deleted":false}
]$j$) -> 'counts' ->> 'ended', '1', 'نقل بين شعبتين');
reset role;
select is((select status || '|' || end_date from public.enrollments where student_id = 'b2300000-0000-0000-0000-0000000000d1' and circle_id = 'b2300000-0000-0000-0000-000000000c01'),
  'transferred|2026-11-10', 'القديم «منقول» بتاريخ النقل');
select ok(exists (select 1 from public.enrollments where student_id = 'b2300000-0000-0000-0000-0000000000d1' and circle_id = 'b2300000-0000-0000-0000-000000000c04' and status = 'active'),
  'والجديد نشط');

-- الفصل: ينتهي التسجيل وحالة الطالب «مفصول»
set local role service_role;
select is(public.admin_rakeeza_students('b2300000-0000-0000-0000-0000000000a1', $j$[
  {"id":"b2300000-0000-0000-0000-00000000ae03","full_name":"خالد عمر","id_hash":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
   "enrollments":[{"id":"b2300000-0000-0000-0000-00000000af04","section_id":"b2300000-0000-0000-0000-00000000ac04","status":"expelled","ended_at":"2026-11-20T00:00:00+03:00","reason":"تكرار الغياب"}],
   "extra":{"registration_status":"expelled"},"deleted":false}
]$j$) -> 'counts' ->> 'ended', '1', 'فصل الطالب');
reset role;
select is((select s.status from public.students s where s.profile_id = 'b2300000-0000-0000-0000-0000000000b3'), 'expelled', 'حالته «مفصول» (لا يُحذف)');

-- الدمج عندهم: السجل المكرر يُحذف «مدموجاً»، والباقي بالهوية نفسها يتسلّم الطالب نفسه
set local role service_role;
select is(public.admin_rakeeza_students('b2300000-0000-0000-0000-0000000000a1', $j$[
  {"id":"b2300000-0000-0000-0000-00000000ae01","full_name":"محمد علي حسن","id_hash":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
   "enrollments":[],"deleted":true,"delete_reason":"merged","merged_into":"b2300000-0000-0000-0000-00000000ae05"},
  {"id":"b2300000-0000-0000-0000-00000000ae05","full_name":"محمد علي حسن","id_hash":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
   "enrollments":[{"id":"b2300000-0000-0000-0000-00000000af06","section_id":"b2300000-0000-0000-0000-00000000ac04","status":"active"}],"deleted":false}
]$j$) -> 'counts' ->> 'students_auto', '1', 'السجل الباقي يُربط بالهوية رغم ربط المدموج');
reset role;
select is((select string_agg(l.rakeeza_id::text || ':' || l.status, ',' order by l.rakeeza_id) from private.rakeeza_links l
            where l.kind = 'student' and l.rakeeza_id in ('b2300000-0000-0000-0000-00000000ae01', 'b2300000-0000-0000-0000-00000000ae05')),
  'b2300000-0000-0000-0000-00000000ae01:skipped,b2300000-0000-0000-0000-00000000ae05:linked', 'والمدموج يسلّم ربطه');
select ok(exists (select 1 from public.enrollments where student_id = 'b2300000-0000-0000-0000-0000000000d1' and circle_id = 'b2300000-0000-0000-0000-000000000c04' and status = 'active'),
  'والطالب باقٍ في دورته');

-- قرار المدير في المراجعة
select pg_temp.login('b2300000-0000-0000-0000-0000000000a1');
set local role authenticated;
select is(public.rakeeza_link_set('student', 'b2300000-0000-0000-0000-00000000ae02', 'link', 'b2300000-0000-0000-0000-0000000000d2') ->> 'ok', 'true', 'المدير يربط الشبيه');
select throws_ok($$select public.rakeeza_link_set('student', 'b2300000-0000-0000-0000-00000000ae01', 'link', 'b2300000-0000-0000-0000-0000000000d2')$$,
  'P0001', 'conflict', 'ولا يُربط طالب واحد بسجلين في الركيزة');
select is(jsonb_array_length(public.rakeeza_links_list('section') -> 'options'), 2, 'قائمة الشعب تحمل دورات المركز للاختيار');
reset role;

-- الحضور: الركيزة تغلب، و«متأخر» حاضر بملاحظة، والمحذوف يُحذف، وغير المربوط يُتخطّى
insert into public.student_attendance (student_id, circle_id, center_id, work_date, status, entered_by) values
  ('b2300000-0000-0000-0000-0000000000d1', 'b2300000-0000-0000-0000-000000000c04', 'b2300000-0000-0000-0000-000000000001', '2026-11-29', 'absent', 'b2300000-0000-0000-0000-0000000000a2');
set local role service_role;
select is(public.admin_rakeeza_attendance('b2300000-0000-0000-0000-0000000000a1', $j$[
  {"id":"b2300000-0000-0000-0000-00000000ba01","student_id":"b2300000-0000-0000-0000-00000000ae05","section_id":"b2300000-0000-0000-0000-00000000ac04","date":"2026-11-29","status":"late","note":"عشر دقائق","deleted":false},
  {"id":"b2300000-0000-0000-0000-00000000ba02","student_id":"b2300000-0000-0000-0000-00000000ae09","section_id":"b2300000-0000-0000-0000-00000000ac04","date":"2026-11-29","status":"present","deleted":false}
]$j$) - 'attendance', '{"attendance_written": 1, "attendance_unchanged": 0, "attendance_deleted": 0, "attendance_unlinked": 1}'::jsonb, 'يوم مكتوب فوق القائم، وغير المربوط يُتخطّى');
reset role;
select is((select status || '|' || note from public.student_attendance where student_id = 'b2300000-0000-0000-0000-0000000000d1' and work_date = '2026-11-29'),
  'present|(الركيزة: متأخر) عشر دقائق', 'المتأخر حاضر والأصل في الملاحظة');
set local role service_role;
select is(public.admin_rakeeza_attendance('b2300000-0000-0000-0000-0000000000a1', $j$[
  {"id":"b2300000-0000-0000-0000-00000000ba01","student_id":"b2300000-0000-0000-0000-00000000ae05","section_id":"b2300000-0000-0000-0000-00000000ac04","date":"2026-11-29","status":"late","deleted":true}
]$j$) ->> 'attendance_deleted', '1', 'حذف اليوم عندهم يحذفه هنا');

select lives_ok($$select public.admin_rakeeza_finish((select (r ->> 'run_id')::uuid from run), true, '{"students":3}', '[]', '{"students":"2026-11-30T00:00:00Z"}', 1524)$$, 'نهاية التشغيل');
reset role;
select is((select last_seq::text || '|' || (cursors ->> 'students') || '|' || (running_since is null) from private.rakeeza_settings),
  '1524|2026-11-30T00:00:00Z|true', 'تُحفظ المؤشرات ويُفك القفل');

select * from finish();
rollback;
