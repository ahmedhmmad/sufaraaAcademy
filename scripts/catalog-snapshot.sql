-- لقطة catalog حتمية (JSON مرتب) لمقارنة المصدر بالهدف بعد الاستعادة أو الانتقال إلى VPS.
-- docs/ops/vps-migration.md §5-أ. تشمل مخططاتي فقط (public, private, audit, ref) + ما يعبر بينها:
-- الامتيازات، الإضافات، Realtime publication، إعدادات الـ buckets.
-- التشغيل (يجب -At لناتج JSON نظيف):  psql -At -f scripts/catalog-snapshot.sql

with
schemas as (select unnest(array['public', 'private', 'audit', 'ref']) as s),
cols as (
  select coalesce(jsonb_agg(jsonb_build_object(
    'table', table_schema || '.' || table_name, 'column', column_name, 'pos', ordinal_position,
    'type', data_type, 'udt', udt_name, 'nullable', is_nullable, 'default', column_default)
    order by table_schema, table_name, ordinal_position), '[]') as j
  from information_schema.columns where table_schema in (select s from schemas)
),
cons as (
  select coalesce(jsonb_agg(jsonb_build_object(
    'table', n.nspname || '.' || c.relname, 'name', k.conname, 'def', pg_get_constraintdef(k.oid))
    order by n.nspname, c.relname, k.conname), '[]') as j
  from pg_constraint k
  join pg_class c on c.oid = k.conrelid
  join pg_namespace n on n.oid = c.relnamespace
  where n.nspname in (select s from schemas)
),
idx as (
  select coalesce(jsonb_agg(jsonb_build_object('table', schemaname || '.' || tablename, 'name', indexname, 'def', indexdef)
    order by schemaname, tablename, indexname), '[]') as j
  from pg_indexes where schemaname in (select s from schemas)
),
funcs as (
  select coalesce(jsonb_agg(jsonb_build_object(
    'fn', n.nspname || '.' || p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')',
    'md5', md5(pg_get_functiondef(p.oid)), 'secdef', p.prosecdef, 'config', p.proconfig,
    'owner', pg_get_userbyid(p.proowner), 'volatility', p.provolatile)
    order by n.nspname, p.proname, pg_get_function_identity_arguments(p.oid)), '[]') as j
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname in (select s from schemas) and p.prokind in ('f', 'p')
),
trigs as (
  select coalesce(jsonb_agg(jsonb_build_object(
    'table', n.nspname || '.' || c.relname, 'name', t.tgname, 'enabled', t.tgenabled, 'def', pg_get_triggerdef(t.oid))
    order by n.nspname, c.relname, t.tgname), '[]') as j
  from pg_trigger t
  join pg_class c on c.oid = t.tgrelid
  join pg_namespace n on n.oid = c.relnamespace
  where not t.tgisinternal and n.nspname in (select s from schemas)
),
rls as (
  select coalesce(jsonb_agg(jsonb_build_object(
    'table', n.nspname || '.' || c.relname, 'rls', c.relrowsecurity, 'force', c.relforcerowsecurity, 'kind', c.relkind)
    order by n.nspname, c.relname), '[]') as j
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where n.nspname in (select s from schemas) and c.relkind in ('r', 'p', 'v', 'm')
),
pols as (
  select coalesce(jsonb_agg(jsonb_build_object(
    'table', schemaname || '.' || tablename, 'name', policyname, 'cmd', cmd, 'roles', roles,
    'permissive', permissive, 'qual', qual, 'check', with_check)
    order by schemaname, tablename, policyname), '[]') as j
  from pg_policies where schemaname in (select s from schemas)
),
views as (
  select coalesce(jsonb_agg(jsonb_build_object('view', n.nspname || '.' || c.relname, 'options', c.reloptions, 'kind', c.relkind)
    order by n.nspname, c.relname), '[]') as j
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where n.nspname in (select s from schemas) and c.relkind in ('v', 'm')
),
tgrants as (
  select coalesce(jsonb_agg(jsonb_build_object(
    'grantee', grantee, 'table', table_schema || '.' || table_name, 'priv', privilege_type)
    order by grantee, table_schema, table_name, privilege_type), '[]') as j
  from information_schema.role_table_grants
  where table_schema in (select s from schemas) and grantee in ('anon', 'authenticated', 'service_role', 'retention_job')
),
cgrants as (
  select coalesce(jsonb_agg(jsonb_build_object(
    'grantee', grantee, 'table', table_schema || '.' || table_name, 'column', column_name, 'priv', privilege_type)
    order by grantee, table_schema, table_name, column_name, privilege_type), '[]') as j
  from information_schema.column_privileges
  where table_schema in (select s from schemas) and grantee in ('anon', 'authenticated')
),
-- قوائم الصلاحيات النصية الكاملة (تشمل PUBLIC وكل دور). null = الافتراضي (PUBLIC ينفّذ الدوال).
-- لا نستخدم information_schema.routine_privileges: اسمها المحدَّد specific_name يحمل OID يختلف بين القواعد.
fgrants as (
  select coalesce(jsonb_agg(jsonb_build_object(
    'fn', n.nspname || '.' || p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')',
    'acl', coalesce(p.proacl::text, 'default'))
    order by n.nspname, p.proname, pg_get_function_identity_arguments(p.oid)), '[]') as j
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname in (select s from schemas) and p.prokind in ('f', 'p')
),
racl as (
  select coalesce(jsonb_agg(jsonb_build_object(
    'rel', n.nspname || '.' || c.relname, 'kind', c.relkind, 'acl', coalesce(c.relacl::text, 'default'))
    order by n.nspname, c.relname), '[]') as j
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where n.nspname in (select s from schemas) and c.relkind in ('r', 'p', 'v', 'm', 'S')
),
sgrants as (
  select coalesce(jsonb_agg(jsonb_build_object('role', r, 'schema', s, 'usage', has_schema_privilege(r, s, 'usage'))
    order by r, s), '[]') as j
  from schemas, unnest(array['anon', 'authenticated', 'service_role']) as r
),
defacl as (
  select coalesce(jsonb_agg(jsonb_build_object(
    'role', pg_get_userbyid(d.defaclrole), 'schema', n.nspname, 'type', d.defaclobjtype, 'acl', d.defaclacl::text)
    order by pg_get_userbyid(d.defaclrole), n.nspname, d.defaclobjtype), '[]') as j
  from pg_default_acl d left join pg_namespace n on n.oid = d.defaclnamespace
  where n.nspname in (select s from schemas)
),
exts as (
  select coalesce(jsonb_agg(jsonb_build_object('name', extname, 'version', extversion) order by extname), '[]') as j
  from pg_extension
),
pub as (
  select coalesce(jsonb_agg(jsonb_build_object('pub', pubname, 'table', schemaname || '.' || tablename)
    order by pubname, schemaname, tablename), '[]') as j
  from pg_publication_tables
),
buckets as (
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', id, 'public', public, 'size_limit', file_size_limit, 'mime', allowed_mime_types) order by id), '[]') as j
  from storage.buckets
),
roles as (
  select coalesce(jsonb_agg(jsonb_build_object('role', rolname, 'login', rolcanlogin, 'bypassrls', rolbypassrls, 'super', rolsuper)
    order by rolname), '[]') as j
  from pg_roles where rolname in ('anon', 'authenticated', 'service_role', 'retention_job')
)
select jsonb_pretty(jsonb_build_object(
  'columns', (select j from cols), 'constraints', (select j from cons), 'indexes', (select j from idx),
  'functions', (select j from funcs), 'triggers', (select j from trigs), 'tables_rls', (select j from rls),
  'policies', (select j from pols), 'views', (select j from views),
  'table_grants', (select j from tgrants), 'column_grants', (select j from cgrants),
  'function_acl', (select j from fgrants), 'relation_acl', (select j from racl), 'schema_usage', (select j from sgrants),
  'default_acl', (select j from defacl), 'extensions', (select j from exts),
  'realtime_publication', (select j from pub), 'buckets', (select j from buckets), 'roles', (select j from roles)
));
