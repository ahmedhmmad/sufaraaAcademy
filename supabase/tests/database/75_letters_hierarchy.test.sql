-- D155 (spec/64 §8.1): دور «مدير الأكاديمية»، والكتب الرسمية بالتسلسل الإداري: كل مستوى يخاطب الأعلى منه مباشرة ومن تحته في نطاقه
begin;
select plan(34);

create function pg_temp.login(p uuid, p_aal text default 'aal2') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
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
-- كتاب صادر من المستخدم الحالي باسمه موقِّعاً (يُصدَر مباشرة: الرسم PDF خارج الاختبار)
create function pg_temp.issued(p_kind text default 'letter') returns uuid language plpgsql as $$
declare v uuid;
begin
  v := (public.save_letter(null, p_kind, 'كتاب', null, null, null, '[{"t":"p","x":"نص"}]', null, null,
        jsonb_build_array(jsonb_build_object('user_id', (select auth.uid()), 'title', 'الصفة')), null) ->> 'id')::uuid;
  update public.letters set status = 'issued', ref_number = '2026-ع999', issued_on = current_date where id = v;
  return v;
end
$$;
-- إرسال إلى أشخاص بأسمائهم
create function pg_temp.send(p_to text) returns text language sql as $$
  select pg_temp.err(format('select public.send_letter(%L, %L::uuid[], false, array[%L]::uuid[])', pg_temp.issued(), '{}', p_to))
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'المدير', 'adm.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'مدير الأكاديمية', 'dir.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'مشرف التحفيظ', 'hs.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'مشرف الدورات', 'cs.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000005', 'أمير المجموعة', 'amir.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000006', 'مشرف أ', 'sup.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000007', 'مشرف ب', 'sup.b', 'staff'),
  ('a0000000-0000-0000-0000-000000000008', 'معلم تحفيظ أ', 'tch.ah', 'staff'),
  ('a0000000-0000-0000-0000-000000000009', 'معلم دورة أ', 'tch.ac', 'staff'),
  ('a0000000-0000-0000-0000-000000000010', 'معلم ب', 'tch.b', 'staff'),
  ('a0000000-0000-0000-0000-000000000011', 'المشرف العام', 'gs.one', 'staff');
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'),
  ('a0000000-0000-0000-0000-000000000003', 'hifz_supervisor'),
  ('a0000000-0000-0000-0000-000000000004', 'courses_supervisor'),
  ('a0000000-0000-0000-0000-000000000011', 'general_supervisor');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000006', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000007', 'c0000000-0000-0000-0000-00000000000b', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000008', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000009', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000010', 'c0000000-0000-0000-0000-00000000000b', 'teacher');
insert into public.circles (id, center_id, name, type, gender) values
  ('c1000000-0000-0000-0000-00000000000a', 'c0000000-0000-0000-0000-00000000000a', 'حلقة أ', 'hifz', 'mixed'),
  ('c1000000-0000-0000-0000-00000000000c', 'c0000000-0000-0000-0000-00000000000a', 'دورة أ', 'course', 'mixed');
insert into public.circle_teachers (circle_id, user_id, kind, valid_from) values
  ('c1000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-000000000008', 'main', current_date - 30),
  ('c1000000-0000-0000-0000-00000000000c', 'a0000000-0000-0000-0000-000000000009', 'main', current_date - 30);
insert into public.center_groups (id, name) values ('d0000000-0000-0000-0000-000000000001', 'الدرداء');
insert into public.center_group_members (group_id, center_id) values ('d0000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000a');
insert into public.center_group_amirs (group_id, user_id) values ('d0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000005');

-- ===== الدور الجديد =====
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select lives_ok($$ select public.set_global_role('a0000000-0000-0000-0000-000000000002', 'academy_director', true) $$, 'المدير يمنح دور «مدير الأكاديمية»');
select ok((select bool_and(exists (select 1 from public.role_permissions d where d.role = 'academy_director' and d.permission = g.permission and d.scope = g.scope))
           from public.role_permissions g where g.role = 'general_supervisor'), 'وصلاحياته صلاحيات المشرف العام كلها');
select ok(private.has_permission_for('a0000000-0000-0000-0000-000000000002', 'settings.manage', null, 'aal2'), 'فيدير الإعدادات مثلاً');
select is(private.actor_title('a0000000-0000-0000-0000-000000000002'), 'مدير الأكاديمية', 'وصفته «مدير الأكاديمية»');
select is(private.user_rank('a0000000-0000-0000-0000-000000000002'), 5, 'ورتبته رتبة الإدارة العليا');

-- ===== المعلم =====
select pg_temp.login('a0000000-0000-0000-0000-000000000008');
select ok((public.letters_counts('circulars') ->> 'can_write')::boolean, 'المعلم يكتب كتاباً رسمياً');
select ok(not (public.letters_counts('minutes') ->> 'can_write')::boolean, 'ولا يكتب محضراً');
select ok((public.letters_counts('circulars') ->> 'hierarchy_only')::boolean, 'ومخاطبته بالتسلسل');
select is(pg_temp.err($$ select public.save_letter(null, 'letter', 'كتاب', null, null, null, '[{"t":"p","x":"نص"}]', null, null,
  '[{"user_id":"a0000000-0000-0000-0000-000000000006","title":"مشرف"}]', null) $$), 'forbidden|signers_self_only', 'ويوقّع كتابه بنفسه فقط');
select is(pg_temp.err($$ select public.save_letter(null, 'minutes', 'محضر', null, null, null, '[{"t":"p","x":"نص"}]', null, null,
  '[{"user_id":"a0000000-0000-0000-0000-000000000008","title":"معلم"}]', null) $$), 'forbidden|kind_not_allowed', 'ولا محضر');
select is((select string_agg(x ->> 'id', ',') from jsonb_array_elements(public.letter_signer_options()) x), 'a0000000-0000-0000-0000-000000000008', 'وقائمة الموقّعين نفسه');
-- D161 ب-6، ب-7: لا تعميم للمعلم (سُحبت circulars.send من دوره في شاشة الصلاحيات)، وكتابه بلا «جهة إصدار»
select ok(not (public.letters_counts('circulars') ->> 'can_circular')::boolean, 'المعلم لا يصدر تعميماً');
select is(pg_temp.err($$ select public.save_letter(null, 'circular', 'تعميم', null, null, null, '[{"t":"p","x":"نص"}]', null, null,
  '[{"user_id":"a0000000-0000-0000-0000-000000000008","title":"معلم"}]', null) $$), 'forbidden', 'والخادم يرفضه (circulars.send)');
select is((public.save_letter(null, 'letter', 'كتاب', null, null, null, '[{"t":"p","x":"نص"}]', null, 'جهة إصدار مكتوبة',
  '[{"user_id":"a0000000-0000-0000-0000-000000000008","title":"معلم"}]', null) ->> 'issuer_line'), null, 'وكتابه بلا جهة إصدار: المُصدِر هو المعلم');
select is((select string_agg(x ->> 'id', ',') from jsonb_array_elements(public.letter_recipient_options()) x), 'a0000000-0000-0000-0000-000000000006', 'ومستلموه مشرف مركزه وحده');
select is(pg_temp.send('a0000000-0000-0000-0000-000000000006'), 'no_error', 'يخاطب مشرف مركزه');
select is(pg_temp.send('a0000000-0000-0000-0000-000000000007'), 'forbidden|recipient_out_of_hierarchy', 'لا مشرف مركز آخر');
select is(pg_temp.send('a0000000-0000-0000-0000-000000000003'), 'forbidden|recipient_out_of_hierarchy', 'ولا رئيس القسم مباشرة');
select is(pg_temp.err(format('select public.send_letter(%L, %L::uuid[], true, %L::uuid[])', pg_temp.issued(), '{}', '{}')), 'forbidden|recipient_out_of_hierarchy', 'ولا الإدارة');

-- ===== مشرف المركز =====
select pg_temp.login('a0000000-0000-0000-0000-000000000006');
select is(pg_temp.send('a0000000-0000-0000-0000-000000000003'), 'no_error', 'مشرف المركز يخاطب مشرف التحفيظ');
select is(pg_temp.send('a0000000-0000-0000-0000-000000000004'), 'no_error', 'ومشرف الدورات');
select is(pg_temp.send('a0000000-0000-0000-0000-000000000005'), 'no_error', 'وأمير مجموعته');
select is(pg_temp.send('a0000000-0000-0000-0000-000000000009'), 'no_error', 'ومعلمي مركزه');
select is(pg_temp.send('a0000000-0000-0000-0000-000000000002'), 'forbidden|recipient_out_of_hierarchy', 'لا الإدارة العليا مباشرة');
select is(pg_temp.err(format('select public.send_letter(%L, %L::uuid[], false, %L::uuid[])', pg_temp.issued(), '{c0000000-0000-0000-0000-00000000000b}', '{}')),
  'forbidden|recipient_out_of_hierarchy', 'ولا مشرفي المراكز الأخرى');

-- ===== الإدارة الوسطى =====
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select is(pg_temp.send('a0000000-0000-0000-0000-000000000002'), 'no_error', 'مشرف التحفيظ يخاطب الإدارة العليا');
select is(pg_temp.send('a0000000-0000-0000-0000-000000000007'), 'no_error', 'ومشرفي المراكز');
select is(pg_temp.send('a0000000-0000-0000-0000-000000000008'), 'no_error', 'ومعلمي التحفيظ');
select is(pg_temp.send('a0000000-0000-0000-0000-000000000009'), 'forbidden|recipient_out_of_hierarchy', 'لا معلمي الدورات');
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
select is(pg_temp.send('a0000000-0000-0000-0000-000000000008'), 'no_error', 'أمير المراكز يخاطب معلمي مجموعته');
select is(pg_temp.send('a0000000-0000-0000-0000-000000000010'), 'forbidden|recipient_out_of_hierarchy', 'لا معلمي مركز خارجها');

-- ===== الإدارة العليا =====
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
select is(pg_temp.send('a0000000-0000-0000-0000-000000000010'), 'no_error', 'مدير الأكاديمية يخاطب الجميع');
select ok(not (public.letters_counts('circulars') ->> 'hierarchy_only')::boolean, 'بلا حصر');
select ok((public.letters_counts('circulars') ->> 'can_circular')::boolean, 'ومدير الأكاديمية يصدر تعميماً');

select * from finish();
rollback;
