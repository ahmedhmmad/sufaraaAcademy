-- تهيئة لمشغّل الاختبارات المحلي (scripts/db-test.sh) فوق صورة Postgres الخام من Supabase.
-- خارج supabase/tests عمداً: `supabase test db` يعامل كل ملف .sql هناك كاختبار.
-- في المشروع الحقيقي و CI (`supabase test db`) هذه العناصر تأتي من GoTrue والـ CLI، فلا يُستخدم هذا الملف.

create extension if not exists pgtap with schema extensions;

-- auth.uid() في Supabase الحقيقية يقرأ request.jwt.claim.sub ثم request.jwt.claims->>'sub'
create or replace function auth.uid() returns uuid
language sql stable
as $$
  select coalesce(
    nullif(current_setting('request.jwt.claim.sub', true), ''),
    (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')
  )::uuid
$$;

create or replace function auth.jwt() returns jsonb
language sql stable
as $$
  select coalesce(
    nullif(current_setting('request.jwt.claim', true), ''),
    nullif(current_setting('request.jwt.claims', true), '')
  )::jsonb
$$;

grant usage on schema auth, extensions to anon, authenticated, service_role;
grant execute on function auth.uid(), auth.jwt() to anon, authenticated, service_role;

-- جلسات Auth (يملكها GoTrue في المشروع الحقيقي): الأعمدة التي تلمسها revoke_user_sessions و revoke_other_user_sessions فقط
create table if not exists auth.sessions (id uuid primary key, user_id uuid not null);
grant all on auth.sessions to postgres, service_role;
