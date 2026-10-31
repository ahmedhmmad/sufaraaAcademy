-- مراجعة 2026-10-31: create_document تتحقق من بيانات الملف بنفسها (قابلة للاستدعاء مباشرة لا عبر مسار الرفع فقط)
begin;
select plan(12);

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
  return sqlerrm || coalesce('|' || (case when v_detail like '{%' then v_detail::jsonb -> 'fields' ->> 0 end), '');
end
$$;
-- مستند صالح، ويُغيَّر منه حقل واحد في كل حالة
create function pg_temp.doc(p_key text default null, p_name text default 'محضر.pdf', p_size int default 1000,
                            p_mime text default 'application/pdf', p_audience text default 'all_staff',
                            p_tags text[] default '{}', p_center uuid default null) returns jsonb language sql as $$
  select public.create_document('circular', 'تعميم', null, null, p_tags, p_audience, p_center,
    coalesce(p_key, gen_random_uuid()::text || '.pdf'), p_name, p_size, p_mime)
$$;

insert into public.centers (id, name, code, country_code, currency, timezone, active) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP', 'UTC', true),
  ('c0000000-0000-0000-0000-00000000000b', 'مركز موقوف', 'CB', 'EG', 'EGP', 'UTC', false);
insert into public.profiles (id, full_name, username, account_kind) values
  ('a0000000-0000-0000-0000-000000000009', 'سكرتير', 'secretary.one', 'staff');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000009', 'secretary');

select pg_temp.login('a0000000-0000-0000-0000-000000000009');
set local role authenticated;

select is(pg_temp.doc() ->> 'file_mime', 'application/pdf', 'المستند الصالح يُنشأ');
select is(pg_temp.err($$select pg_temp.doc(p_key => '../../etc/passwd')$$), 'validation_failed|file', 'مفتاح بغير صيغة التخزين');
select is(pg_temp.err($$select pg_temp.doc(p_key => gen_random_uuid()::text || '.html', p_name => 'x.html', p_mime => 'text/html')$$),
  'validation_failed|file', 'امتداد غير مسموح (html)');
select is(pg_temp.err($$select pg_temp.doc(p_mime => 'text/html')$$), 'validation_failed|file', 'نوع محتوى لا يطابق الامتداد');
select is(pg_temp.err($$select pg_temp.doc(p_name => 'محضر.docx')$$), 'validation_failed|file', 'اسم الملف بامتداد غير امتداد المفتاح');
select is(pg_temp.err($$select pg_temp.doc(p_name => '../محضر.pdf')$$), 'validation_failed|file', 'اسم بفاصل مسار');
select is(pg_temp.err($$select pg_temp.doc(p_name => e'محضر\n.pdf')$$), 'validation_failed|file', 'اسم بمحرف تحكم');
select is(pg_temp.err($$select pg_temp.doc(p_size => 16 * 1024 * 1024)$$), 'validation_failed|file', 'أكبر من 15 م.ب');
select is(pg_temp.err($$select pg_temp.doc(p_size => 0)$$), 'validation_failed|file', 'حجم صفر');
select is(pg_temp.err($$select pg_temp.doc(p_audience => 'everyone')$$), 'validation_failed|audience', 'جمهور غير معروف');
select is(pg_temp.err($$select pg_temp.doc(p_tags => array['أ','ب','ج','د','ه','و','ز','ح','ط','ي','ك'])$$), 'validation_failed|tags', 'أكثر من 10 وسوم');
select is(pg_temp.err($$select pg_temp.doc(p_center => 'c0000000-0000-0000-0000-00000000000b')$$), 'not_found', 'مركز موقوف');

select * from finish();
rollback;
