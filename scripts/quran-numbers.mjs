// بيانات ترقيم المصحف (D5-a محسوم، D174): أرقام فقط لكل آية من الآيات 6236 (السورة، الآية، الصفحة، الجزء، ربع الحزب)
// من AlQuran Cloud (https://api.alquran.cloud/v1) بترقيم مصحف المدينة 604 صفحات. بلا نص قرآني ولا ترجمة ولا صوت، وبلا مفتاح.
// يُشغَّل مرة واحدة ليكتب migration ثابتاً؛ فلا تعتمد القواعد الجديدة ولا الاختبارات على الشبكة.
//   node scripts/quran-numbers.mjs [path/to/out.sql]
// الشروط: https://alquran.cloud/terms-and-conditions (آخر تحديث 13 نوفمبر 2026).
import { writeFileSync } from 'node:fs';

const API = 'https://api.alquran.cloud/v1';
const OUT = process.argv[2] ?? 'supabase/migrations/20261125000701_quran_ayahs.sql';

async function get(path) {
  for (let attempt = 1; attempt <= 4; attempt++) {
    const res = await fetch(`${API}${path}`);
    if (res.ok) {
      const body = await res.json();
      if (body.code === 200 && body.data) return body.data;
    }
    await new Promise((r) => setTimeout(r, 1000 * attempt));
  }
  throw new Error(`تعذّر جلب ${path}`);
}

function assert(cond, msg) {
  if (!cond) throw new Error(`فشل التحقق: ${msg}`);
}

// طلب واحد لكل الآيات
const quran = await get('/quran/quran-uthmani');
const rows = [];
for (const s of quran.surahs) {
  for (const a of s.ayahs) {
    rows.push({ idx: a.number, surah: s.number, ayah: a.numberInSurah, page: a.page, juz: a.juz, hq: a.hizbQuarter });
  }
}
rows.sort((x, y) => x.idx - y.idx);

// التحقق
assert(rows.length === 6236, `عدد الآيات ${rows.length} لا 6236`);
assert(quran.surahs.length === 114, 'عدد السور');
rows.forEach((r, i) => assert(r.idx === i + 1, `الفهرس العام متصل عند ${i + 1}`));
const seen = new Set(rows.map((r) => `${r.surah}:${r.ayah}`));
assert(seen.size === 6236, 'تكرار (سورة، آية)');
const pages = new Set(rows.map((r) => r.page));
assert(pages.size === 604 && Math.min(...pages) === 1 && Math.max(...pages) === 604, 'الصفحات 1..604 كلها');
const juzs = new Set(rows.map((r) => r.juz));
assert(juzs.size === 30 && Math.min(...juzs) === 1 && Math.max(...juzs) === 30, 'الأجزاء 1..30 كلها');
assert(new Set(rows.map((r) => r.hq)).size === 240, 'أرباع الأحزاب 1..240 كلها');
for (let i = 1; i < rows.length; i++) {
  const p = rows[i - 1];
  const r = rows[i];
  assert(r.page === p.page || r.page === p.page + 1, `الصفحة متصلة عند الآية ${r.idx}`);
  assert(r.juz === p.juz || r.juz === p.juz + 1, `الجزء متصل عند الآية ${r.idx}`);
  assert(r.hq === p.hq || r.hq === p.hq + 1, `ربع الحزب متصل عند الآية ${r.idx}`);
  assert(r.surah > p.surah ? r.ayah === 1 : r.ayah === p.ayah + 1, `ترقيم الآيات داخل السورة عند ${r.idx}`);
}

// حدود الأجزاء تطابق /juz/{n}
for (let n = 1; n <= 30; n++) {
  const j = await get(`/juz/${n}/quran-uthmani`);
  const first = j.ayahs[0].number;
  const last = j.ayahs[j.ayahs.length - 1].number;
  const mine = rows.filter((r) => r.juz === n);
  assert(mine[0].idx === first && mine[mine.length - 1].idx === last && mine.length === j.ayahs.length, `حدود الجزء ${n} (${first}..${last})`);
}

const values = rows.map((r) => `(${r.idx},${r.surah},${r.ayah},${r.page},${r.juz},${r.hq})`);
const chunks = [];
for (let i = 0; i < values.length; i += 500) chunks.push(values.slice(i, i + 500).join(',\n'));
const sql = `-- ترقيم المصحف (D174، يحسم D5-a): أرقام كل آية من الآيات 6236 — الصفحة والجزء وربع الحزب بترقيم مصحف المدينة 604 صفحات.
-- *** ملف مولَّد: لا يُعدَّل يدوياً. المصدر: AlQuran Cloud (api.alquran.cloud/v1/quran/quran-uthmani) عبر node scripts/quran-numbers.mjs ***
-- أرقام فقط: لا نص قرآني ولا ترجمة ولا صوت. الشروط: https://alquran.cloud/terms-and-conditions (آخر تحديث 13 نوفمبر 2026).
-- تحقَّق المولّد: 6236 آية، و114 سورة، والصفحات 1..604 والأجزاء 1..30 وأرباع الأحزاب 1..240 متصلة، وحدود كل جزء تطابق /juz/{n}.

create table if not exists ref.quran_ayahs (
  idx smallint primary key check (idx between 1 and 6236),
  surah smallint not null check (surah between 1 and 114),
  ayah smallint not null check (ayah >= 1),
  page smallint not null check (page between 1 and 604),
  juz smallint not null check (juz between 1 and 30),
  hizb_quarter smallint not null check (hizb_quarter between 1 and 240),
  unique (surah, ayah)
);
create index if not exists quran_ayahs_juz_page on ref.quran_ayahs (juz, page);
-- كبقية جداول ref: قراءة لكل مستخدم، ولا كتابة من العميل
alter table ref.quran_ayahs enable row level security;
alter table ref.quran_ayahs force row level security;
drop policy if exists quran_ayahs_read on ref.quran_ayahs;
create policy quran_ayahs_read on ref.quran_ayahs for select to authenticated using (true);
grant select on ref.quran_ayahs to authenticated, service_role;

${chunks.map((c) => `insert into ref.quran_ayahs (idx, surah, ayah, page, juz, hizb_quarter) values\n${c}\non conflict (idx) do update set surah = excluded.surah, ayah = excluded.ayah, page = excluded.page, juz = excluded.juz, hizb_quarter = excluded.hizb_quarter;`).join('\n\n')}

do $$ begin
  if (select count(*) from ref.quran_ayahs) <> 6236 or (select count(distinct page) from ref.quran_ayahs) <> 604
     or (select count(distinct juz) from ref.quran_ayahs) <> 30 then
    raise exception 'D174: ترقيم المصحف ناقص';
  end if;
end $$;
`;
writeFileSync(OUT, sql);
console.log(`كُتب ${OUT}: ${rows.length} آية، ${pages.size} صفحة، ${juzs.size} جزءاً، والتحقق من حدود الأجزاء الثلاثين ناجح`);
