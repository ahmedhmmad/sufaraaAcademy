-- مراجعة 2026-10-31: صاحب كلمة المرور المؤقتة مقيَّد في كل الوحدات (spec/11 §3)، ولا يرى إلا ملفه وأدواره وعضوياته
-- (me() وبوابة التغيير). والحساب المعطَّل لا يعيد تقديم طلبية.
begin;
select plan(28);

create function pg_temp.login(p uuid, p_aal text default 'aal1') returns void language sql as $$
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

insert into public.centers (id, name, code, country_code, currency, timezone) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC');
insert into public.profiles (id, full_name, username, account_kind, must_change_password, active) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير بكلمة مؤقتة', 'admin.temp', 'staff', true, true),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف بكلمة مؤقتة', 'sup.temp', 'staff', true, true),
  ('a0000000-0000-0000-0000-000000000003', 'معلم', 'teacher.one', 'staff', false, true),
  ('a0000000-0000-0000-0000-000000000004', 'معلم معطَّل', 'teacher.off', 'staff', false, false),
  ('a0000000-0000-0000-0000-000000000009', 'سكرتير', 'secretary.one', 'staff', false, true);
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'),
  ('a0000000-0000-0000-0000-000000000009', 'secretary');
insert into public.center_memberships (user_id, center_id, role) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor'),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher'),
  ('a0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-00000000000a', 'teacher');

-- وثيقة لكل الطاقم، ومحادثة فيها رسالة غير مقروءة للمشرف، وبرنامج، وطلبية مُعادة لمقدِّم معطَّل
insert into public.archive_documents (category, doc_year, seq, ref_number, title, audience, file_key, file_name, file_size, file_mime) values
  ('circular', 2026, 1, '2026-ع001', 'تعميم عام', 'all_staff', '11111111-1111-1111-1111-111111111111.pdf', 'x.pdf', 10, 'application/pdf');
insert into public.conversations (id, subject, created_by) values
  ('d0000000-0000-0000-0000-000000000001', 'سؤال', 'a0000000-0000-0000-0000-000000000003');
insert into public.conversation_participants (conversation_id, user_id) values
  ('d0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000002'),
  ('d0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000003');
insert into public.messages (conversation_id, sender_id, body) values
  ('d0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000003', 'السلام عليكم');
insert into public.programs (name, type) values ('برنامج', 'hifz');
insert into public.requests (id, req_year, seq, number, center_id, requester_id, title, status) values
  ('e0000000-0000-0000-0000-000000000001', 2026, 1, 'REQ-2026-0001', 'c0000000-0000-0000-0000-00000000000a',
   'a0000000-0000-0000-0000-000000000004', 'مصاحف', 'returned');

-- ======================= مشرف بكلمة مؤقتة =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select isnt(public.me() -> 'profile', 'null'::jsonb, 'me(): يرى ملفه (تحتاجه بوابة تغيير الكلمة)');
select is(jsonb_array_length(public.me() -> 'memberships'), 1, 'ويرى عضويته');
select is((public.me() -> 'profile' ->> 'must_change_password')::boolean, true, 'ويُعلَم بوجوب التغيير');
select is((select count(*)::int from public.profiles), 1, 'لا يرى ملفات طاقم مركزه (نفسه فقط)');
select is((select count(*)::int from public.center_memberships), 1, 'ولا عضويات غيره');
select is((select count(*)::int from public.archive_documents), 0, 'الأرشيف محجوب');
select is(pg_temp.err($$select public.list_conversations()$$), 'forbidden', 'المراسلات محجوبة');
select is(pg_temp.err($$select public.get_conversation('d0000000-0000-0000-0000-000000000001')$$), 'not_found', 'ولا يفتح محادثته');
select is(pg_temp.err($$select public.send_message('d0000000-0000-0000-0000-000000000001', 'رد')$$), 'not_found', 'ولا يرسل فيها');
select is(pg_temp.err($$select public.start_conversation(array['a0000000-0000-0000-0000-000000000003'::uuid], null, 'مرحباً')$$), 'forbidden', 'ولا يبدأ محادثة');
select is(pg_temp.err($$select public.list_message_recipients()$$), 'forbidden', 'ولا يعدّد المستلمين');
select is(public.unread_message_count(), 0, 'عدّاد غير المقروء صفر');
select is(public.messages_signal() ->> 'latest', null, 'وإشارة المراسلات لا تكشف شيئاً');
select is(pg_temp.err($$select public.create_request('c0000000-0000-0000-0000-00000000000a', 'طلبية', null, null, 'normal', '[{"name": "أقلام", "quantity": 3}]'::jsonb)$$), 'forbidden', 'لا ينشئ طلبية');
select is((select count(*)::int from public.requests), 0, 'ولا يرى طلبيات مركزه');
select is((select count(*)::int from public.programs), 0, 'ولا كتالوج البرامج');

-- ======================= مدير بكلمة مؤقتة =======================
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is(public.can_manage_documents('minutes'), false, 'المدير بكلمة مؤقتة لا يدير الأرشيف');
select is(pg_temp.err($$select public.create_document('circular', 'تعميم', null, null, '{}', 'all_staff', null,
  '22222222-2222-2222-2222-222222222222.pdf', 'y.pdf', 10, 'application/pdf')$$), 'forbidden', 'ولا يرفع وثيقة');
select is(pg_temp.err($$select public.decide_request('e0000000-0000-0000-0000-000000000001', 'approved')$$), 'forbidden', 'ولا يعتمد طلبية');
select is((select count(*)::int from public.user_global_roles), 1, 'يرى دوره هو فقط');
select is(pg_temp.err($$select public.authorize_admin_action('users.disable', null,
  jsonb_build_object('user_id', 'a0000000-0000-0000-0000-000000000003', 'reason', 'اختبار'), '10000000-0000-0000-0000-000000000001')$$),
  'forbidden', 'ولا يُفوَّض بعمليات Admin');

-- ======================= بعد تغيير الكلمة تعود الصلاحيات =======================
reset role;
select private.clear_must_change_password('a0000000-0000-0000-0000-000000000002');
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is((select count(*)::int from public.archive_documents), 1, 'بعد التغيير: يرى التعميم');
select is(jsonb_array_length(public.list_conversations()), 1, 'ومحادثته');
select is(public.unread_message_count(), 1, 'وعدّاد غير المقروء');
select ok((select count(*) from public.profiles) > 1, 'وطاقم مركزه');
select is((select count(*)::int from public.requests), 1, 'وطلبيات مركزه');

-- ======================= الحساب المعطَّل =======================
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000004');
set local role authenticated;
select is(pg_temp.err($$select public.resubmit_request('e0000000-0000-0000-0000-000000000001', 'مصاحف', null, null, '[{"name": "مصحف", "quantity": 5}]'::jsonb)$$),
  'forbidden', 'المعطَّل لا يعيد تقديم طلبيته');
select is(public.me() -> 'profile', 'null'::jsonb, 'ولا يرى ملفه (كما كان)');

select * from finish();
rollback;
