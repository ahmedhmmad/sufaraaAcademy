-- D85: الإشعارات داخل التطبيق لمسار الاعتماد، والمصعَّد يعتمده المدير أيضاً
begin;
select plan(13);

create function pg_temp.login(p uuid, p_aal text default 'aal2') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
begin
  execute p_sql;
  return 'no_error';
exception when others then
  return sqlerrm;
end
$$;
create function pg_temp.n(p uuid, p_kind text default 'approval_pending') returns int language sql security definer as $$
  select count(*)::int from public.notifications where user_id = p and kind = p_kind
$$;

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff'),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف أ', 'sup.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000003', 'معلم أ', 'teacher.a', 'staff'),
  ('a0000000-0000-0000-0000-000000000008', 'مشرف عام', 'gen.sup', 'staff'),
  ('a0000000-0000-0000-0000-000000000009', 'سكرتير', 'secretary.one', 'staff');
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'),
  ('a0000000-0000-0000-0000-000000000008', 'general_supervisor'),
  ('a0000000-0000-0000-0000-000000000009', 'secretary');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher');

-- ======================= طلبية معلم: الخطوة 1 لمشرف المركز =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000003');
set local role authenticated;
create temp table t on commit drop as
  select (public.create_request('c0000000-0000-0000-0000-00000000000a', 'مصاحف', null, null, 'normal', '[{"name": "مصحف", "quantity": 5}]') ->> 'id')::uuid as id;
reset role;
select is(pg_temp.n('a0000000-0000-0000-0000-000000000002'), 1, 'مشرف المركز يُخطَر بالطلبية الجديدة');
select is(pg_temp.n('a0000000-0000-0000-0000-000000000009'), 0, 'والإدارة لا تُخطَر قبل خطوتها');
select is((select link from public.notifications where user_id = 'a0000000-0000-0000-0000-000000000002'), '/requests/' || (select id from t), 'والرابط إلى الطلبية');
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(public.unread_notification_count(), 1, 'عدّاد غير المقروء');
select is((public.messages_signal() ->> 'notifications')::int, 1, 'وإشارة التحديث الحي تحمله');
select is(jsonb_array_length(public.my_notifications()), 1, 'يقرأ إشعاراته');
select public.decide_request((select id from t), 'approved');
select is(public.mark_notifications_read(), 1, 'تعليمها مقروءة');
reset role;
select is(pg_temp.n('a0000000-0000-0000-0000-000000000009') + pg_temp.n('a0000000-0000-0000-0000-000000000001') + pg_temp.n('a0000000-0000-0000-0000-000000000008'), 3,
  'بعد الخطوة 1: تُخطَر الإدارة (السكرتير والمدير والمشرف العام)');
select pg_temp.login('a0000000-0000-0000-0000-000000000009');
set local role authenticated;
select is((select count(*)::int from public.notifications where user_id = 'a0000000-0000-0000-0000-000000000002'), 0, 'لا يرى إشعارات غيره');
select public.decide_request((select id from t), 'approved');
reset role;
select is(pg_temp.n('a0000000-0000-0000-0000-000000000003', 'approval_approved'), 1, 'صاحب الطلب يُخطَر بالاعتماد');

-- ======================= طلبية مشرف المركز: المصعَّد للمدير أيضاً (D85) =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
create temp table t2 on commit drop as
  select (public.create_request('c0000000-0000-0000-0000-00000000000a', 'سبورة', null, null, 'normal', '[{"name": "سبورة", "quantity": 1}]') ->> 'id')::uuid as id;
reset role;
select is((select title from public.notifications where user_id = 'a0000000-0000-0000-0000-000000000001' and entity_id = (select id from t2)), 'مُصعَّد إليك للاعتماد',
  'المدير يُخطَر بالمصعَّد');
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is((public.my_pending_approvals('request') -> 0 ->> 'escalated')::boolean, true, 'وتظهر في «بانتظار اعتمادي» للمدير');
select is(public.decide_request((select id from t2), 'approved') -> 'workflow' ->> 'current_step', '2', 'ويعتمد الخطوة المصعَّدة');

select * from finish();
rollback;
