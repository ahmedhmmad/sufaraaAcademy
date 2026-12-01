-- spec/96: حذف حلقة أنشأتها مزامنة الركيزة يفكّ ربط شعبتها، فتُنشئها المزامنة التالية من جديد ويُسجَّل طلابها فيها،
-- ولا تُفعَّل المحذوفة ولا تفشل المزامنة بها؛ والاستعادة قبل المزامنة تعيد الربط، وبعدها تُرفض إن أُخذ الاسم؛
-- وطالب الشعبة التي تنتظر قرار المدير لا يُعلَّم «غادر».
begin;
select plan(18);

create function pg_temp.login(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', 'aal2', 'role', 'authenticated')::text, true)
$$;
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
declare v_detail text;
begin
  execute p_sql;
  return 'no_error';
exception when others then
  get stacked diagnostics v_detail = pg_exception_detail;
  return sqlerrm || coalesce('|' || (case when v_detail like '{%' then v_detail::jsonb ->> 'reason' end), '');
end
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('b2400000-0000-0000-0000-000000000001', 'مدرسة الاختبار', 'TRD', 'EG', 'EGP', 'UTC');
update private.rakeeza_settings set center_id = 'b2400000-0000-0000-0000-000000000001';
insert into public.profiles (id, full_name, username, account_kind) values
  ('b2400000-0000-0000-0000-0000000000a1', 'مدير', 'test.rd.admin', 'staff'),
  ('b2400000-0000-0000-0000-0000000000b1', 'طالب الحلقة', 'test.rd.s1', 'student'),
  ('b2400000-0000-0000-0000-0000000000b2', 'طالب الدورة', 'test.rd.s2', 'student');
insert into public.user_global_roles (user_id, role) values ('b2400000-0000-0000-0000-0000000000a1', 'admin');
insert into public.students (id, profile_id, home_center_id) values
  ('b2400000-0000-0000-0000-0000000000d1', 'b2400000-0000-0000-0000-0000000000b1', 'b2400000-0000-0000-0000-000000000001'),
  ('b2400000-0000-0000-0000-0000000000d2', 'b2400000-0000-0000-0000-0000000000b2', 'b2400000-0000-0000-0000-000000000001');
-- حلقتا تحفيظ أنشأتهما المزامنة، ودورة قراءة عربية مربوطة، ودورة أخرى غير مربوطة في المركز
insert into public.circles (id, center_id, name, type) values
  ('b2400000-0000-0000-0000-000000000c01', 'b2400000-0000-0000-0000-000000000001', 'تحفيظ - الأول', 'hifz'),
  ('b2400000-0000-0000-0000-000000000c02', 'b2400000-0000-0000-0000-000000000001', 'تحفيظ - الثاني', 'hifz'),
  ('b2400000-0000-0000-0000-000000000c03', 'b2400000-0000-0000-0000-000000000001', 'قراءة عربية - الخامس', 'course'),
  ('b2400000-0000-0000-0000-000000000c04', 'b2400000-0000-0000-0000-000000000001', 'دورة التجويد', 'course');
insert into public.enrollments (id, student_id, circle_id, start_date) values
  ('b2400000-0000-0000-0000-0000000000e1', 'b2400000-0000-0000-0000-0000000000d1', 'b2400000-0000-0000-0000-000000000c01', current_date - 10),
  ('b2400000-0000-0000-0000-0000000000e2', 'b2400000-0000-0000-0000-0000000000d2', 'b2400000-0000-0000-0000-000000000c03', current_date - 10);
insert into private.rakeeza_links (kind, rakeeza_id, sufraa_id, status, data) values
  ('section', 'b2400000-0000-0000-0000-00000000ad01', 'b2400000-0000-0000-0000-000000000c01', 'linked', '{"applied":{"name":"تحفيظ - الأول"}}'),
  ('section', 'b2400000-0000-0000-0000-00000000ad02', 'b2400000-0000-0000-0000-000000000c02', 'linked', '{"applied":{"name":"تحفيظ - الثاني"}}'),
  ('section', 'b2400000-0000-0000-0000-00000000ac05', 'b2400000-0000-0000-0000-000000000c03', 'linked', '{"applied":{"name":"قراءة عربية - الخامس"},"created":true}'),
  ('student', 'b2400000-0000-0000-0000-00000000ae01', 'b2400000-0000-0000-0000-0000000000d1', 'linked', '{"applied":{"full_name":"طالب الحلقة"}}'),
  ('student', 'b2400000-0000-0000-0000-00000000ae02', 'b2400000-0000-0000-0000-0000000000d2', 'linked', '{"applied":{"full_name":"طالب الدورة"}}'),
  ('enrollment', 'b2400000-0000-0000-0000-00000000af01', 'b2400000-0000-0000-0000-0000000000e1', 'linked', '{}'),
  ('enrollment', 'b2400000-0000-0000-0000-00000000af02', 'b2400000-0000-0000-0000-0000000000e2', 'linked', '{}');

-- ── المدير يحذف حلقة التحفيظ الأولى ودورة القراءة (جماعياً) ──
select pg_temp.login('b2400000-0000-0000-0000-0000000000a1');
set local role authenticated;
select public.soft_delete_circles(array['b2400000-0000-0000-0000-000000000c01', 'b2400000-0000-0000-0000-000000000c03']::uuid[], 'مشاكل التسجيل');
reset role;
select is((select status || '|' || coalesce(sufraa_id::text, 'null') || '|' || (data ->> 'unlinked_circle')
             from private.rakeeza_links where kind = 'section' and rakeeza_id = 'b2400000-0000-0000-0000-00000000ad01'),
  'review|null|b2400000-0000-0000-0000-000000000c01', 'الحذف يفكّ ربط الشعبة (مراجعة بلا حلقة، وتُحفظ الحلقة القديمة)');

-- ── الاستعادة قبل أي مزامنة تعيد الربط ──
select pg_temp.login('b2400000-0000-0000-0000-0000000000a1');
set local role authenticated;
select public.soft_delete_circle('b2400000-0000-0000-0000-000000000c02', 'خطأ');
select public.restore_deleted_circle('b2400000-0000-0000-0000-000000000c02');
reset role;
select is((select status || '|' || sufraa_id::text || '|' || (data ? 'unlinked_circle')::text
             from private.rakeeza_links where kind = 'section' and rakeeza_id = 'b2400000-0000-0000-0000-00000000ad02'),
  'linked|b2400000-0000-0000-0000-000000000c02|false', 'الاستعادة قبل المزامنة تعيد ربط الشعبة بحلقتها');

-- ── المزامنة: الشعب ──
set local role service_role;
select lives_ok($$select public.admin_rakeeza_programs('b2400000-0000-0000-0000-0000000000a1', $j$[
  {"id":"b2400000-0000-0000-0000-00000000ab02","kind":"hifz_circle","name":"تحفيظ القرآن الكريم","deleted":false,"sections":[
     {"id":"b2400000-0000-0000-0000-00000000ad01","name":"الأول","teacher_id":null,"days":["sun"],"active":true,"deleted":false},
     {"id":"b2400000-0000-0000-0000-00000000ad02","name":"الثاني","teacher_id":null,"days":["sun"],"active":true,"deleted":false}]},
  {"id":"b2400000-0000-0000-0000-00000000ab01","kind":"arabic_reading","name":"قراءة عربية","deleted":false,"sections":[
     {"id":"b2400000-0000-0000-0000-00000000ac05","name":"السادس","teacher_id":null,"days":["mon"],"active":true,"deleted":false}]}
]$j$)$$, 'خطوة الشعب لا تفشل بالحلقات المحذوفة');
reset role;
select ok((select deleted_at is not null and not active and archived_at is not null from public.circles where id = 'b2400000-0000-0000-0000-000000000c01'),
  'المحذوفة تبقى محذوفة موقوفة');
select is((select count(*)::int from public.circles where center_id = 'b2400000-0000-0000-0000-000000000001' and name = 'تحفيظ - الأول' and deleted_at is null), 1,
  'وتُنشأ حلقة جديدة باسمها');
select ok((select l.status = 'linked' and l.sufraa_id <> 'b2400000-0000-0000-0000-000000000c01'
             from private.rakeeza_links l where l.kind = 'section' and l.rakeeza_id = 'b2400000-0000-0000-0000-00000000ad01'),
  'والشعبة تُربط بالجديدة');
select is((select status from private.rakeeza_links where kind = 'section' and rakeeza_id = 'b2400000-0000-0000-0000-00000000ac05'), 'review',
  'شعبة القراءة بلا مطابقة والمركز فيه دورة غير مربوطة: مراجعة');
select is((select sufraa_id from private.rakeeza_links where kind = 'section' and rakeeza_id = 'b2400000-0000-0000-0000-00000000ad02'),
  'b2400000-0000-0000-0000-000000000c02'::uuid, 'والحلقة المستعادة تبقى مربوطة بشعبتها');

-- ── المزامنة: الطلاب ──
set local role service_role;
create temp table st as select public.admin_rakeeza_students('b2400000-0000-0000-0000-0000000000a1', $j$[
  {"id":"b2400000-0000-0000-0000-00000000ae01","full_name":"طالب الحلقة","gender":"male","id_hash":null,"username":null,
   "enrollments":[{"id":"b2400000-0000-0000-0000-00000000af01","section_id":"b2400000-0000-0000-0000-00000000ad01","status":"active","enrolled_at":"2026-09-01T06:00:00+00:00"}],
   "deleted":false},
  {"id":"b2400000-0000-0000-0000-00000000ae02","full_name":"طالب الدورة","gender":"male","id_hash":null,"username":null,
   "enrollments":[{"id":"b2400000-0000-0000-0000-00000000af02","section_id":"b2400000-0000-0000-0000-00000000ac05","status":"active","enrolled_at":"2026-09-01T06:00:00+00:00"}],
   "deleted":false}
]$j$) as r;
reset role;
select is((select r -> 'errors' from st), '[]'::jsonb, 'خطوة الطلاب بلا أخطاء');
select is((select count(*)::int from public.enrollments e join public.circles c on c.id = e.circle_id
            where e.student_id = 'b2400000-0000-0000-0000-0000000000d1' and e.status = 'active' and c.name = 'تحفيظ - الأول' and c.deleted_at is null), 1,
  'طالب الحلقة يُسجَّل في الحلقة الجديدة');
select is((select count(*)::int from public.enrollments where circle_id = 'b2400000-0000-0000-0000-000000000c01' and status = 'active'), 0,
  'ولا تسجيل نشط في المحذوفة');
select is((select sufraa_id from private.rakeeza_links where kind = 'enrollment' and rakeeza_id = 'b2400000-0000-0000-0000-00000000af01'),
  (select e.id from public.enrollments e where e.student_id = 'b2400000-0000-0000-0000-0000000000d1' and e.status = 'active'),
  'وربط تسجيله ينتقل إلى الجديد');
select is((select status from public.students where id = 'b2400000-0000-0000-0000-0000000000d2'), 'active',
  'طالب شعبة تنتظر قرار المدير يبقى نشطاً (لا «غادر»)');
select is((select status from public.students where id = 'b2400000-0000-0000-0000-0000000000d1'), 'active', 'وطالب الحلقة نشط');

-- ── الاستعادة بعد المزامنة ──
select pg_temp.login('b2400000-0000-0000-0000-0000000000a1');
set local role authenticated;
select is(pg_temp.err($$select public.restore_deleted_circle('b2400000-0000-0000-0000-000000000c01')$$),
  'invalid_state|circle_restore_name_taken', 'استعادة حلقة أُنشئت بعدها حلقة باسمها تُرفض برسالة');
select is(public.restore_deleted_circle('b2400000-0000-0000-0000-000000000c03') ->> 'deleted_at', null, 'والدورة (بلا تفرّد اسم) تُستعاد');
reset role;
select is((select status || '|' || coalesce(sufraa_id::text, 'null') from private.rakeeza_links where kind = 'section' and rakeeza_id = 'b2400000-0000-0000-0000-00000000ac05'),
  'linked|b2400000-0000-0000-0000-000000000c03', 'وشعبتها (ما زالت للمراجعة) تعود مربوطة بها');

-- ── المزامنة لا تفعّل حلقة محذوفة حتى لو بقي رابطها (حماية) ──
update private.rakeeza_links set status = 'linked', sufraa_id = 'b2400000-0000-0000-0000-000000000c01', data = '{"applied":{"name":"تحفيظ - الأول"}}'
 where kind = 'section' and rakeeza_id = 'b2400000-0000-0000-0000-00000000ad02';
set local role service_role;
select lives_ok($$select public.admin_rakeeza_programs('b2400000-0000-0000-0000-0000000000a1', $j$[
  {"id":"b2400000-0000-0000-0000-00000000ab02","kind":"hifz_circle","name":"تحفيظ القرآن الكريم","deleted":false,"sections":[
     {"id":"b2400000-0000-0000-0000-00000000ad02","name":"الأول","teacher_id":null,"days":[],"active":true,"deleted":false}]}
]$j$)$$, 'رابط بقي على حلقة محذوفة لا يُفشل المزامنة');
reset role;

select * from finish();
rollback;
