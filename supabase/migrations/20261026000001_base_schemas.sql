-- 01: المخططات والإضافات والامتيازات الافتراضية (spec/01 §2، spec/04 §1)

create extension if not exists pgcrypto with schema extensions;
create extension if not exists citext with schema extensions;
create extension if not exists pg_trgm with schema extensions;

create schema if not exists private;
create schema if not exists audit;
create schema if not exists ref;

-- private و audit: غير معرَّضين للـ API. authenticated يحتاج USAGE على private
-- فقط ليستدعي دوال الصلاحيات من داخل سياسات RLS، ولا امتياز على أي جدول فيه.
revoke all on schema private, audit, ref from public, anon, authenticated;
grant usage on schema private to authenticated, service_role;
grant usage on schema ref to authenticated;

-- الامتيازات الافتراضية لـ anon و authenticated على الجداول والتسلسلات تُسحب هنا (تعمل فعلاً لأن صورة
-- Supabase تمنحها بأمر مماثل داخل المخطط). **تنبيه**: سحب EXECUTE على الدوال من PUBLIC بهذه الطريقة
-- لا يعمل: PostgreSQL يمنح PUBLIC تنفيذ كل دالة جديدة افتراضياً، وأمر داخل المخطط يضيف إلى الافتراض ولا يزيله.
-- لذلك **كل دالة جديدة يجب أن تنتهي بـ REVOKE صريح** من public و anon و authenticated، ثم GRANT لما يلزم.
-- الحارس: supabase/tests/database/01_rls_coverage.test.sql يفشل إن بقيت دالة قابلة للتنفيذ من anon.
alter default privileges for role postgres in schema public
  revoke all on tables from public, anon, authenticated;
alter default privileges for role postgres in schema public
  revoke all on sequences from public, anon, authenticated;
alter default privileges for role postgres in schema public
  revoke all on functions from public, anon, authenticated;
alter default privileges for role postgres in schema private
  revoke all on functions from public, anon, authenticated;
alter default privileges for role postgres in schema audit
  revoke all on functions from public, anon, authenticated;

-- دالة ختم الأعمدة القياسية (spec/01 §4)
create function private.stamp() returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    new.created_at := coalesce(new.created_at, now());
    new.created_by := coalesce(new.created_by, auth.uid());
    new.version := 1;
  else
    new.created_at := old.created_at;
    new.created_by := old.created_by;
    new.version := old.version + 1;
  end if;
  new.updated_at := now();
  new.updated_by := auth.uid();
  return new;
end
$$;

-- رفع خطأ بصيغة الأخطاء الموحدة (spec/01 §5)
create function private.raise_error(p_code text, p_details jsonb default '{}'::jsonb)
returns void
language plpgsql
set search_path = ''
as $$
begin
  raise exception using errcode = 'P0001', message = p_code, detail = p_details::text;
end
$$;

-- عدادات بلا فجوات (spec/01 §4)
create table private.counters (
  scope text not null,
  year int not null,
  value bigint not null default 0,
  primary key (scope, year)
);

create function private.next_counter(p_scope text, p_year int default extract(year from now())::int)
returns bigint
language plpgsql
set search_path = ''
as $$
declare v bigint;
begin
  insert into private.counters (scope, year, value) values (p_scope, p_year, 1)
  on conflict (scope, year) do update set value = private.counters.value + 1
  returning value into v;
  return v;
end
$$;
