-- 3A: المرجع القرآني (المخطط ref، للقراءة فقط). spec/02 §3 وخطة المرحلة 3 (14) البند 3A.
-- *** البيانات المحمَّلة هنا اختبارية وموسومة (ref.mushaf_meta.is_test) ***: ترخيص بيانات تخطيط المصحف وطبعته لم يُحسما
-- (D5-a). لا يُعدّ المرجع مكتملاً ولا يُنشر على أنه كذلك، واختبار الاكتمال في pgTAP موسوم TODO حتى تُحمَّل البيانات المرخّصة.
-- لا يعتمد تسجيل الأعمال على هذا المرجع: الموضع القرآني اختياري في سجلات الطلاب (خطة v2).

create table ref.surahs (
  number smallint primary key check (number between 1 and 114),
  name_ar text not null,
  ayah_count smallint not null check (ayah_count > 0),
  first_index smallint not null,
  last_index smallint not null,
  revelation text check (revelation in ('meccan', 'medinan')),
  check (last_index - first_index + 1 = ayah_count)
);

create table ref.ayahs (
  idx smallint primary key check (idx between 1 and 6236),
  surah smallint not null references ref.surahs (number),
  ayah smallint not null check (ayah > 0),
  page smallint not null check (page between 1 and 604),
  juz smallint not null check (juz between 1 and 30),
  hizb smallint not null check (hizb between 1 and 60),
  rub smallint not null check (rub between 1 and 240),
  unique (surah, ayah)
);
create index ayahs_page_idx on ref.ayahs (page);

create table ref.juz (
  number smallint primary key check (number between 1 and 30),
  first_index smallint not null,
  last_index smallint not null,
  check (last_index >= first_index)
);

create table ref.words (
  word_id int primary key,
  ayah_idx smallint not null references ref.ayahs (idx),
  position smallint not null check (position > 0),
  unique (ayah_idx, position)
);

create table ref.mushaf_lines (
  page smallint not null check (page between 1 and 604),
  line_no smallint not null check (line_no between 1 and 15),
  line_type text not null check (line_type in ('ayah', 'surah_name', 'basmalah')),
  first_word_id int,
  last_word_id int,
  primary key (page, line_no)
);

-- مشتق (يُملأ عند تحميل بيانات الأسطر): حصة كل آية من أسطر صفحتها، لخيار الاقتراح التلقائي لاحقاً (3B)
create table ref.page_ayah_lines (
  page smallint not null,
  ayah_idx smallint not null references ref.ayahs (idx),
  line_weight numeric(6, 4) not null check (line_weight > 0 and line_weight <= 1),
  primary key (page, ayah_idx)
);

create table ref.mushaf_meta (
  edition text primary key,
  source text not null,
  license text,
  checksum text,
  is_test boolean not null default true,
  complete boolean not null default false,
  loaded_at timestamptz not null default now()
);

do $$
declare t text;
begin
  foreach t in array array['surahs', 'ayahs', 'juz', 'words', 'mushaf_lines', 'page_ayah_lines', 'mushaf_meta'] loop
    execute format('alter table ref.%I enable row level security', t);
    execute format('alter table ref.%I force row level security', t);
    execute format('create policy %I on ref.%I for select to authenticated using (true)', t || '_read', t);
    execute format('grant select on ref.%I to authenticated', t);
  end loop;
end $$;

-- بيانات اختبارية موسومة: الفاتحة، وأول 16 آية من البقرة (صفحات 2 و3 من مصحف المدينة، الأمثلة EX-2.5 في spec/06)
insert into ref.mushaf_meta (edition, source, license, checksum, is_test, complete)
values ('madinah-15-lines-hafs', 'TEST DATA ONLY: بيانات اختبارية يدوية صغيرة، لا مصدر مرخّص بعد (D5-a)', null, null, true, false);

insert into ref.surahs (number, name_ar, ayah_count, first_index, last_index, revelation) values
  (1, 'الفاتحة', 7, 1, 7, 'meccan'),
  (2, 'البقرة', 286, 8, 293, 'medinan');

insert into ref.ayahs (idx, surah, ayah, page, juz, hizb, rub)
select i, 1, i, 1, 1, 1, 1 from generate_series(1, 7) i;
insert into ref.ayahs (idx, surah, ayah, page, juz, hizb, rub)
select 7 + a, 2, a, case when a <= 5 then 2 else 3 end, 1, 1, 1 from generate_series(1, 16) a;

insert into ref.juz (number, first_index, last_index) values (1, 1, 148);
