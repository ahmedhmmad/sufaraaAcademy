-- بصمة بيانات لكل جدول: عدد الصفوف + md5 لنصوص الصفوف مرتبة. تُحفظ في النسخة (rows.json)
-- وتُقارن بعد الاستعادة (scripts/restore-verify.mjs). docs/ops/vps-migration.md §5-ب.
-- تشمل مخططاتي، وجداول auth (المستخدمون وكلمات المرور المجزأة والهويات وعوامل MFA)، و storage (البيانات الوصفية).
-- التشغيل:  psql -At -f scripts/row-checksums.sql
select jsonb_pretty(coalesce(jsonb_object_agg(tbl, jsonb_build_object('count', cnt, 'md5', md5) order by tbl), '{}'))
from (
  select
    format('%I.%I', schemaname, tablename) as tbl,
    (xpath('/row/c/text()', query_to_xml(
      format('select count(*) as c from %I.%I', schemaname, tablename), false, true, '')))[1]::text::bigint as cnt,
    (xpath('/row/m/text()', query_to_xml(
      format('select coalesce(md5(string_agg(r, ''|'' order by r)), ''empty'') as m from (select t::text as r from %I.%I t) x',
             schemaname, tablename), false, true, '')))[1]::text as md5
  from pg_tables
  where schemaname in ('public', 'private', 'audit', 'ref')
     or (schemaname = 'auth' and tablename in ('users', 'identities', 'mfa_factors'))
     or (schemaname = 'storage' and tablename in ('buckets', 'objects'))
) s;
