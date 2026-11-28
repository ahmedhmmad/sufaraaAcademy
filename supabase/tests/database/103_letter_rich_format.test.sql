-- D202 (spec/87): التنسيق المتقدم في نص الكتاب: الحقول الجديدة مقبولة بقيمها من القوائم الثابتة، وغيرها مرفوض، والكتب القديمة كما هي.
begin;
select plan(24);

-- الدالة نفسها مباشرة (كتلة واحدة)
select ok(private.letter_body_ok('[{"t":"p","x":"نص"}]'), 'كتلة قديمة مقبولة');
select ok(private.letter_body_ok('[{"t":"p","x":">> قديم","align":"center"},{"t":"tbl","rows":[["أ","ب"]]},{"t":"img","n":3}]'), 'كتاب قديم بتوسيط وجدول وصورة مقبول');
select ok(private.letter_body_ok($$[{"t":"p","x":"نص **عريض**","r":[{"x":"نص "},{"x":"عريض","b":1},{"x":" ملوّن","i":1,"s":1,"z":16,"c":"gold","hl":"goldSoft"}],"align":"justify","ind":2,"lh":1.5}]$$), 'قطع منسَّقة بحجم ولون وتظليل ومحاذاة وإزاحة وتباعد');
select ok(private.letter_body_ok('[{"t":"h","x":"عنوان","lv":1,"align":"right"},{"t":"li","x":"بند","ind":1},{"t":"ul","x":"نقطة","ind":4,"align":"left"}]'), 'مستوى العنوان والقوائم المتداخلة');
select ok(private.letter_body_ok('[{"t":"hr","x":""},{"t":"pb","x":""},{"t":"hr"}]'), 'خط فاصل وفاصل صفحة');
select ok(private.letter_body_ok($$[{"t":"tbl","rows":[["أ","","ج"],["د","هـ","و"]],"m":[[0,0,1,2]],"hd":0,"cs":[{"r":1,"c":2,"a":"left","bg":"goldSoft"},{"r":1,"c":0,"runs":[{"x":"د","i":1,"c":"navy"}]}]}]$$), 'جدول بدمج وبلا رأس وتنسيق خلايا');

select ok(not private.letter_body_ok('[{"t":"p","x":"س","z":15}]'), 'مفتاح غير معروف في الكتلة مرفوض');
select ok(not private.letter_body_ok('[{"t":"p","x":"س","r":[{"x":"س","z":15}]}]'), 'حجم خارج القائمة مرفوض');
select ok(not private.letter_body_ok('[{"t":"p","x":"س","r":[{"x":"س","c":"red"}]}]'), 'لون من خارج الهوية مرفوض');
select ok(not private.letter_body_ok('[{"t":"p","x":"س","r":[{"x":"س","c":null}]}]'), 'لون null مرفوض');
select ok(not private.letter_body_ok('[{"t":"p","x":"س","r":[{"x":"س","style":"color:red"}]}]'), 'مفتاح غير معروف في القطعة مرفوض');
select ok(not private.letter_body_ok('[{"t":"p","x":"س","r":[{"x":"س","b":true}]}]'), 'العريض بغير 1 مرفوض');
select ok(not private.letter_body_ok('[{"t":"p","x":"س","r":[]}]'), 'قطع فارغة مرفوضة');
select ok(not private.letter_body_ok(format('[{"t":"p","x":"س","r":[{"x":"%s"},{"x":"%s"}]}]', repeat('خ', 2500), repeat('خ', 2501))::jsonb), 'نص القطع فوق 4000 حرف مرفوض');
select ok(not private.letter_body_ok('[{"t":"p","x":"س","align":"top"}]'), 'محاذاة غير معروفة مرفوضة');
select ok(not private.letter_body_ok('[{"t":"p","x":"س","ind":5}]'), 'إزاحة فوق 4 مرفوضة');
select ok(not private.letter_body_ok('[{"t":"p","x":"س","ind":"2"}]'), 'إزاحة نصية مرفوضة');
select ok(not private.letter_body_ok('[{"t":"p","x":"س","lh":3}]'), 'تباعد خارج القائمة مرفوض');
select ok(not private.letter_body_ok('[{"t":"p","x":"س","lv":1}]'), 'مستوى العنوان لغير العنوان مرفوض');
select ok(not private.letter_body_ok('[{"t":"hr","x":"نص"}]'), 'خط فاصل بنص مرفوض');
select ok(not private.letter_body_ok('[{"t":"tbl","rows":[["أ"]],"m":[[0,0,1.5,2]]}]'), 'دمج بغير عدد صحيح مرفوض');
select ok(not private.letter_body_ok('[{"t":"tbl","rows":[["أ"]],"cs":[{"r":0,"c":0,"bg":"red"}]}]'), 'تظليل خلية من خارج القائمة مرفوض');
select ok(not private.letter_body_ok('[{"t":"tbl","rows":[["أ"]],"hd":1}]'), 'hd بغير 0 مرفوض');

-- عبر save_letter كما يحفظ المحرّر
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
begin
  execute p_sql;
  return 'no_error';
exception when others then
  return sqlerrm;
end
$$;
insert into public.profiles (id, full_name, username, account_kind) values ('a0000000-0000-0000-0000-000000000001', 'المدير', 'adm.one', 'staff');
insert into public.user_global_roles (user_id, role) values ('a0000000-0000-0000-0000-000000000001', 'admin');
set local role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-0000-0000-000000000001', 'aal', 'aal2', 'role', 'authenticated')::text, true);
select is(
  pg_temp.err($$ select public.save_letter(null, 'circular', 'منسَّق', null, null, null,
    '[{"t":"h","x":"عنوان","lv":1},{"t":"p","x":"نص","r":[{"x":"نص","z":18,"c":"navy"}],"align":"center"},{"t":"pb","x":""},{"t":"tbl","rows":[["أ",""]],"m":[[0,0,1,2]]}]'::jsonb,
    null, null, '[]', null) $$),
  'no_error', 'save_letter يحفظ كتاباً بالتنسيق المتقدم');

select * from finish();
rollback;
