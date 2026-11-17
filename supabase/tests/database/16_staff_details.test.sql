-- مراجعة 2026-10-31: بيانات الطاقم. رقم الهوية المقنَّع لا يمحو الحقيقي، وقيد الرتبة، والعضوية النشطة، وتعارض الجوال
begin;
select plan(21);

create function pg_temp.login(p uuid, p_aal text default 'aal1') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'aal', p_aal, 'role', 'authenticated')::text, true)
$$;
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
declare v_detail text;
begin
  execute p_sql;
  return 'no_error';
exception when others then
  get stacked diagnostics v_detail = pg_exception_detail;
  return sqlerrm || coalesce('|' || (case when v_detail like '{%' then coalesce(v_detail::jsonb ->> 'reason', v_detail::jsonb ->> 'field') end), '');
end
$$;
-- تعديل بالحد الأدنى من الحقول (الاسم والجوال ورقم الهوية)
create function pg_temp.save(p_user uuid, p_national_id text, p_phone text default null) returns jsonb language sql as $$
  select public.set_staff_details(p_user => p_user, p_full_name => null, p_phone => p_phone, p_national_id => p_national_id)
$$;
create function pg_temp.stored_id(p_user uuid) returns text language sql security definer as $$
  select national_id_last4 from public.profiles where id = p_user
$$;

insert into public.centers (id, name, code, country_code, currency, timezone, settings) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC', '{"allow_supervisor_manage": true}'),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز ب', 'CB', 'EG', 'EGP', 'UTC', '{"allow_supervisor_manage": true}');
insert into public.profiles (id, full_name, username, account_kind, phone) values
  ('a0000000-0000-0000-0000-000000000001', 'مدير', 'admin.one', 'staff', null),
  ('a0000000-0000-0000-0000-000000000002', 'مشرف أ', 'sup.a', 'staff', '+201000000002'),
  ('a0000000-0000-0000-0000-000000000003', 'معلم أ', 'teacher.a', 'staff', '+201000000003'),
  ('a0000000-0000-0000-0000-000000000005', 'مشرف ب', 'sup.b', 'staff', null),
  ('a0000000-0000-0000-0000-000000000006', 'مشرف تحفيظ ثانٍ', 'sup.a2', 'staff', null),
  ('a0000000-0000-0000-0000-000000000007', 'معلم سابق', 'teacher.old', 'staff', null),
  ('a0000000-0000-0000-0000-000000000008', 'مشرف التحفيظ', 'hifz.sup', 'staff', null),
  ('a0000000-0000-0000-0000-000000000009', 'سكرتير', 'secretary.one', 'staff', '+201000000009');
insert into public.user_global_roles (user_id, role) values
  ('a0000000-0000-0000-0000-000000000001', 'admin'),
  ('a0000000-0000-0000-0000-000000000008', 'hifz_supervisor'),
  ('a0000000-0000-0000-0000-000000000009', 'secretary'),
  ('a0000000-0000-0000-0000-000000000006', 'hifz_supervisor');
insert into public.center_memberships (user_id, center_id, role, active) values
  ('a0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000a', 'center_supervisor', true),
  ('a0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000a', 'teacher', true),
  ('a0000000-0000-0000-0000-000000000005', 'c0000000-0000-0000-0000-00000000000b', 'center_supervisor', true),
  ('a0000000-0000-0000-0000-000000000006', 'c0000000-0000-0000-0000-00000000000a', 'staff', true),
  ('a0000000-0000-0000-0000-000000000007', 'c0000000-0000-0000-0000-00000000000a', 'teacher', false);
update public.profiles set national_id_enc = convert_to('v1:a:b:c', 'UTF8'), national_id_last4 = right(id::text, 4)
 where id in ('a0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000007', 'a0000000-0000-0000-0000-000000000009');

-- ======================= رقم الهوية المقنَّع =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(public.get_staff_details('a0000000-0000-0000-0000-000000000003') ->> 'national_id', '******0003', 'مشرف المركز يرى الرقم مقنَّعاً');
select is((public.get_staff_details('a0000000-0000-0000-0000-000000000003') ->> 'pii')::boolean, false, 'ويُعلَم العميل أنه مقنَّع (pii = false)');
select pg_temp.save('a0000000-0000-0000-0000-000000000003', '******0003');
select is(pg_temp.stored_id('a0000000-0000-0000-0000-000000000003'), '0003', 'حفظ النموذج بالقيمة المقنَّعة لا يمحو الرقم الحقيقي');
select pg_temp.save('a0000000-0000-0000-0000-000000000003', null);
select is(pg_temp.stored_id('a0000000-0000-0000-0000-000000000003'), '0003', 'وترك الحقل فارغاً يُبقيه (لمن لا يراه كاملاً)');
select pg_temp.save('a0000000-0000-0000-0000-000000000003', '  ');
select is(pg_temp.stored_id('a0000000-0000-0000-0000-000000000003'), '0003', 'والمسافات وحدها فراغ');
select pg_temp.save('a0000000-0000-0000-0000-000000000003', '1112223334');
select is(pg_temp.stored_id('a0000000-0000-0000-0000-000000000003'), '0003', 'D82: set_staff_details لم تعد تكتب رقم الهوية (المسار المشفّر وحده)');

reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is(public.get_staff_details('a0000000-0000-0000-0000-000000000003') ->> 'national_id', '******0003', 'المدير أيضاً مقنَّع هنا (الكامل يُفك في الخادم عبر المسار المشفّر)');
select is((public.get_staff_details('a0000000-0000-0000-0000-000000000003') ->> 'pii')::boolean, true, 'و pii = true');
select pg_temp.save('a0000000-0000-0000-0000-000000000003', '****2233');
select is(pg_temp.stored_id('a0000000-0000-0000-0000-000000000003'), '0003', 'قيمة فيها * لا تُحفظ لأي فاعل');
select pg_temp.save('a0000000-0000-0000-0000-000000000003', null);
select is(pg_temp.stored_id('a0000000-0000-0000-0000-000000000003'), '0003', 'D82: ولا يمسحه إرسال فراغ (المسح عبر المسار المشفّر)');

-- ======================= قيد الرتبة =======================
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.err($$select pg_temp.save('a0000000-0000-0000-0000-000000000006', null)$$), 'forbidden|forbidden:rank', 'مشرف المركز لا يعدّل بيانات من رتبته مثله (D101: لمركز مشرف واحد، فالنظير مشرف تحفيظ عضو في مركزه)');
select is(pg_temp.save('a0000000-0000-0000-0000-000000000002', null) ->> 'saved', 'true', 'ويعدّل بياناته هو');
select is(pg_temp.save('a0000000-0000-0000-0000-000000000003', null, '+201000000003') ->> 'saved', 'true', 'ويعدّل بيانات معلم مركزه');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000009');
set local role authenticated;
select is(public.set_staff_details(p_user => 'a0000000-0000-0000-0000-000000000001', p_full_name => 'تغيير') ->> 'saved', 'true', 'D87: السكرتير بمرتبة المدير فيعدّل بياناته');
reset role;
select is((select full_name from public.profiles where id = 'a0000000-0000-0000-0000-000000000001'), 'تغيير', 'وتغيّر الاسم');

-- ======================= تعارض الجوال =======================
select pg_temp.login('a0000000-0000-0000-0000-000000000002');
set local role authenticated;
select is(pg_temp.err($$select pg_temp.save('a0000000-0000-0000-0000-000000000003', null, '+201000000009')$$), 'conflict|phone', 'جوال مستخدم آخر: conflict لا خطأ داخلي');

-- ======================= القراءة: عضوية نشطة فقط =======================
select is(pg_temp.err($$select public.get_staff_details('a0000000-0000-0000-0000-000000000007')$$), 'forbidden', 'العضوية المنتهية لا تمنح قراءة بيانات المعلم السابق');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000005');
set local role authenticated;
select is(pg_temp.err($$select public.get_staff_details('a0000000-0000-0000-0000-000000000003')$$), 'forbidden', 'مشرف مركز آخر لا يقرأ');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000008');
set local role authenticated;
-- D110: رئيس القسم لا يقرأ موظفاً خارج حلقات قسمه (كان يقرأ الجميع)
select is(pg_temp.err($$select public.get_staff_details('a0000000-0000-0000-0000-000000000009')$$), 'forbidden', 'D110: مشرف التحفيظ لا يقرأ من ليس معلماً في قسمه');
reset role;
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is(public.get_staff_details('a0000000-0000-0000-0000-000000000009') ->> 'national_id', '******0009', 'صلاحية القراءة العامة تقرأ من لا عضوية له (مقنَّعاً)');
reset role;
update public.profiles set must_change_password = true where id = 'a0000000-0000-0000-0000-000000000001';
select pg_temp.login('a0000000-0000-0000-0000-000000000001');
set local role authenticated;
select is(pg_temp.err($$select public.get_staff_details('a0000000-0000-0000-0000-000000000009')$$), 'forbidden', 'مدير بكلمة مؤقتة: لا يقرأ بيانات الطاقم');

select * from finish();
rollback;
