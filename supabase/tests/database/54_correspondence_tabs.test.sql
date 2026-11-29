-- spec/43: محاضر الاجتماعات كالكتب (ترقيم «م»، وحقول المحضر، والإرسال للحاضرين)، وقوائم التبويبات بصفحات وأعدادها
begin;
select plan(15);
create function pg_temp.login(p uuid, p_aal text default 'aal2') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;
insert into public.centers (id, name, code, country_code, currency, timezone) values ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'LA', 'PS', 'ILS', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'المدير', 'adm.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'المشرف العام', 'gs.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'مشرف أ', 'sup.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000004', 'معلم', 'tch.a', 'staff');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin'), ('a0000000-0000-0000-0000-000000000002', 'general_supervisor');
insert into public.center_memberships (user_id, center_id, role) values ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor');

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
create temp table m as select (public.save_letter(null, 'minutes', 'محضر اجتماع', 'اجتماع المشرفين', null, null, '[{"t":"p","x":"نوقشت البنود"}]', null, null,
  '[{"user_id":"a0000000-0000-0000-0000-000000000002","title":"رئيس الاجتماع"}]',
  '{"meeting_date":"2026-11-18","attendees":[{"name":"مشرف أ","user_id":"a0000000-0000-0000-0000-000000000003"},{"name":"ضيف"}],"decisions":[{"x":"قرار"}]}') ->> 'id')::uuid id;
select is((select meta -> 'decisions' -> 0 ->> 'x' from public.letters where id = (select id from m)), 'قرار', 'حقول المحضر محفوظة');
select is((select count(*)::int from public.notifications where user_id = 'a0000000-0000-0000-0000-000000000002' and kind = 'letter_sign' and link like '/correspondence/minutes?tab=drafts'), 0, 'D204: الحفظ لا يُشعر الموقّع');
select lives_ok($$ select public.request_letter_signing((select id from m)) $$, 'إرسال المحضر للتوقيع');
select is((select count(*)::int from public.notifications where user_id = 'a0000000-0000-0000-0000-000000000002' and kind = 'letter_sign' and link like '/correspondence/minutes?tab=drafts'), 1, 'الموقّع يُبلَّغ عند الإرسال');
select is((public.letters_page('minutes', 'drafts', null, 20, 0) -> 'items' -> 0 ->> 'meeting_date'), '2026-11-18', 'المسودة في تبويب مسودات المحاضر');
select is(jsonb_array_length(public.letters_page('letters', 'drafts', null, 20, 0) -> 'items'), 0, 'ولا تظهر مع الكتب');

select pg_temp.login('a0000000-0000-0000-0000-000000000002');
select is((public.letters_counts('minutes') ->> 'to_sign')::int, 1, 'عدد ما ينتظر توقيعي');
select is(jsonb_array_length(public.letters_page('minutes', 'drafts', null, 20, 0) -> 'items'), 1, 'الموقّع يرى المسودة');

select pg_temp.login('a0000000-0000-0000-0000-000000000001');
select is((public.letter_begin_issue((select id from m)) ->> 'ref_number'), extract(year from (now() at time zone 'Asia/Gaza'))::int || '-م001', 'رقم المحاضر «م»');
select is((select category from public.archive_documents where id = (select archive_id from public.letters where id = (select id from m))), 'minutes', 'في أرشيف المحاضر');
select private.finalize_letter((select id from m), 'f0000000-0000-4000-8000-000000000002.pdf', 1000, repeat('a', 64), 'seal', 'k1', now(), '8 جمادى الآخرة 1448هـ');
select is((public.send_letter((select id from m), '{}'::uuid[], false, array['a0000000-0000-0000-0000-000000000003']::uuid[]) ->> 'sent')::int, 1, 'الإرسال للحاضرين من الطاقم');

select pg_temp.login('a0000000-0000-0000-0000-000000000003');
select is((public.letters_counts('minutes') ->> 'inbox_unread')::int, 1, 'غير المقروء للحاضر');
select is((public.letters_page('minutes', 'issued', null, 20, 0) -> 'items' -> 0 ->> 'to_me')::boolean, true, 'المحضر في تبويب المحاضر للحاضر');
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
select is(jsonb_array_length(public.letters_page('minutes', 'issued', null, 20, 0) -> 'items'), 0, 'وغير المستلم لا يراه');

-- الصفحات: 25 تعميماً صادراً → 20 مع has_more ثم 5
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
insert into public.letters (kind, title, body, status, created_by, ref_number, issued_on, issued_at)
select 'circular', 'تعميم ' || g, '[{"t":"p","x":"x"}]', 'issued', 'a0000000-0000-0000-0000-000000000001', 'T' || g, current_date, now() - g * interval '1 minute' from generate_series(1, 25) g;
select ok((public.letters_page('letters', 'outbox', null, 20, 0) ->> 'has_more')::boolean
  and jsonb_array_length(public.letters_page('letters', 'outbox', null, 20, 20) -> 'items') = 5, 'صفحات من 20 مع «المزيد»');

select * from finish();
rollback;
