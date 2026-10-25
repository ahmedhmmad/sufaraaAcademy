-- سجل التدقيق: التسجيل، وعدم قبول التعديل والحذف، وكشف العبث بسلسلة الهاش (SEC-24)
begin;
select plan(11);

insert into public.centers (id, name, code, country_code, currency) values
  ('c0000000-0000-0000-0000-00000000000a', 'مركز أ', 'CA', 'EG', 'EGP');
update public.centers set name = 'مركز أ الجديد' where id = 'c0000000-0000-0000-0000-00000000000a';

-- كل الفحوص مقيدة بمعرف المركز: القاعدة قد تحوي بيانات من اختبارات أخرى
select is((select count(*)::int from audit.audit_log where entity_type = 'centers' and action = 'insert'
  and entity_id = 'c0000000-0000-0000-0000-00000000000a'), 1, 'الإدراج مسجَّل');
select is((select count(*)::int from audit.audit_log where entity_type = 'centers' and action = 'update'
  and entity_id = 'c0000000-0000-0000-0000-00000000000a'), 1, 'التعديل مسجَّل');
select ok((select 'name' = any(changed_fields) from audit.audit_log
  where entity_type = 'centers' and action = 'update'
    and entity_id = 'c0000000-0000-0000-0000-00000000000a'), 'يسجل اسم الحقل المتغير');
select ok((select not ('version' = any(changed_fields)) from audit.audit_log
  where entity_type = 'centers' and action = 'update'
    and entity_id = 'c0000000-0000-0000-0000-00000000000a'), 'ولا يسجل الأعمدة الإدارية');
select ok((select meta::text not like '%الجديد%' from audit.audit_log
  where entity_type = 'centers' and action = 'update'
    and entity_id = 'c0000000-0000-0000-0000-00000000000a'), 'لا قيم حقول في السجل');

select is(audit.verify_chain(), null::bigint, 'السلسلة سليمة');

select throws_ok($$update audit.audit_log set action = 'x'$$, 'P0001', 'forbidden', 'التعديل مرفوض');
select throws_ok($$delete from audit.audit_log$$, 'P0001', 'forbidden', 'الحذف مرفوض');

-- محاكاة عبث خارجي: تعطيل الـ trigger بصلاحية المالك ثم تعديل صف
alter table audit.audit_log disable trigger audit_log_immutable;
update audit.audit_log set meta = '{"tampered":true}'
  where id = (select min(id) from audit.audit_log);
alter table audit.audit_log enable trigger audit_log_immutable;
select is(audit.verify_chain(), (select min(id) from audit.audit_log), 'verify_chain يكشف الصف المعدَّل');

select has_table('audit', 'audit_log_default', 'القسم الافتراضي موجود (لا يفشل إدراج بلا قسم)');
select has_table('audit', 'audit_log_2026_10', 'قسم الشهر الحالي موجود');

select * from finish();
rollback;
