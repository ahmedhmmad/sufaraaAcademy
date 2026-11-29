-- مراجعة 2026-10-31: تغيير المستخدم كلمته (POST /me/password) يُنهي جلساته الأخرى ويُبقي الحالية، والدالة لـ service_role فقط.
-- (التحقق من الكلمة الحالية وشرط aal2 لمن فعّل MFA في app/api/v1/me/password/route.test.ts)
begin;
select plan(6);

insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-000000000001', 'sessions-owner@example.test'),
  ('a0000000-0000-0000-0000-000000000002', 'sessions-other@example.test');

insert into auth.sessions (id, user_id) values
  ('5e000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000001'),
  ('5e000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000001'),
  ('5e000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000001'),
  ('5e000000-0000-0000-0000-000000000009', 'a0000000-0000-0000-0000-000000000002');

set local role authenticated;
select throws_ok($$select public.admin_revoke_other_sessions('a0000000-0000-0000-0000-000000000001', null)$$,
  '42501', null, 'المستخدم لا يستدعيها مباشرة');
reset role;

set local role service_role;
select is(public.admin_revoke_other_sessions('a0000000-0000-0000-0000-000000000001', '5e000000-0000-0000-0000-000000000001'), 2,
  'تُنهى الجلستان الأخريان');
reset role;
select is((select array_agg(id::text) from auth.sessions where user_id = 'a0000000-0000-0000-0000-000000000001'),
  array['5e000000-0000-0000-0000-000000000001'], 'وتبقى الجلسة الحالية');
select is((select count(*)::int from auth.sessions where user_id = 'a0000000-0000-0000-0000-000000000002'), 1, 'ولا تُمس جلسات غيره');

-- بلا معرّف جلسة (توكن قديم بلا session_id): تُنهى كلها احتياطاً
set local role service_role;
select is(public.admin_revoke_other_sessions('a0000000-0000-0000-0000-000000000001', null), 1, 'بلا معرّف جلسة: تُنهى كل جلساته');
reset role;
select is((select count(*)::int from auth.sessions where user_id = 'a0000000-0000-0000-0000-000000000001'), 0, 'لا جلسات باقية');

select * from finish();
rollback;
