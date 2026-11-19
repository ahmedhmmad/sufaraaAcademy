-- D129 (spec/47): توحيد كتابة الأسماء للبحث والمطابقة؛ الأمثلة نفسها في lib/arabic.test.ts لتبقى الدالتان متطابقتين
begin;
select plan(10);
select is(private.norm_ar_name('إسلام'), 'اسلام', 'إ ← ا');
select is(private.norm_ar_name('أحمد'), 'احمد', 'أ ← ا');
select is(private.norm_ar_name('آمنة'), 'امنه', 'آ ← ا، ة ← ه');
select is(private.norm_ar_name('مُحَمَّد'), 'محمد', 'التشكيل يُحذف');
select is(private.norm_ar_name('محـــمد'), 'محمد', 'التطويل يُحذف');
select is(private.norm_ar_name('عبد الرحمن  أبو زعنونة'), 'عبدالرحمن ابوزعنونه', '«عبد» و«أبو» تلتصقان، والمسافات الزائدة');
select is(private.norm_ar_name('مؤمن هائل'), 'مومن هايل', 'ؤ ← و، ئ ← ي');
select is(private.norm_ar_name('مصطفى'), 'مصطفي', 'ى ← ي');
insert into public.profiles (id, full_name, username, account_kind) values ('a0000000-0000-0000-0000-000000000001', 'إسلام أبو زعنونة', 'isl.one', 'student');
select is((select name_norm from public.profiles where id = 'a0000000-0000-0000-0000-000000000001'), 'اسلام ابوزعنونه', 'الاسم الموحَّد محسوب، والاسم كما كُتب');
select ok(has_column_privilege('authenticated', 'public.profiles', 'name_norm', 'select'), 'الاسم الموحَّد يُقرأ للبحث');
select * from finish();
rollback;
