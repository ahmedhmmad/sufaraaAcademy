-- إعداد الذكاء الاصطناعي (OpenRouter) من «الإعدادات» (D225، spec/91 م-0؛ استثناء من D133 لهذا المفتاح وحده).
-- المفتاح يُشفَّر في خادم Next.js (AES-256-GCM بمفتاح فرعي من PII_ENCRYPTION_KEY الذي لا يدخل Postgres) ويُحفظ هنا نصاً مشفراً؛
-- لا تعيده أي دالة للمتصفح: الحالة (مضبوط أم لا وآخر 4 أحرف) لمن يملك settings.ai، والمشفَّر لـ service_role وحده (مسار الخادم).
-- الجدول في private (خارج PostgREST) وبلا مشغّل audit_row، فلا يقع النص المشفر في سجل التعديلات بقيمه (D197)؛
-- والتغييرات تُسجَّل بـ audit.log بأسماء الحقول فقط.
-- النموذج الأساسي مجاني (اسمه ينتهي بـ :free، بطلب المالك 2026-11-30)، ونموذج احتياطي مدفوع اختياري لا يُستعمل إلا إن فشل المجاني
-- في فهم الخلية (بطلب المالك في اليوم نفسه)؛ وبلا احتياطي لا طلب مدفوع أبداً.

create function private.ai_free_model_ok(p text) returns boolean
language sql immutable set search_path = ''
as $$ select p is not null and char_length(p) <= 120 and p ~ '^[a-z0-9][a-z0-9._-]*/[A-Za-z0-9._-]+:free$' $$;

create function private.ai_model_ok(p text) returns boolean
language sql immutable set search_path = ''
as $$ select p is not null and char_length(p) <= 120 and p ~ '^[a-z0-9][a-z0-9._-]*/[A-Za-z0-9._:-]+$' $$;

create table private.ai_settings (
  id boolean primary key default true check (id),
  enabled boolean not null default false,
  model text not null default 'meta-llama/llama-3.3-70b-instruct:free' check (private.ai_free_model_ok(model)),
  fallback_model text check (fallback_model is null or private.ai_model_ok(fallback_model)),
  monthly_limit int not null default 500 check (monthly_limit between 0 and 100000),
  key_enc text check (key_enc ~ '^v1:[A-Za-z0-9_-]+:[A-Za-z0-9_-]+:[A-Za-z0-9_-]+$'),
  key_last4 text check (key_last4 ~ '^[\x21-\x7e]{1,4}$'),
  key_set_at timestamptz,
  key_set_by uuid,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  check ((key_enc is null) = (key_last4 is null)),
  check (not enabled or key_enc is not null)
);
insert into private.ai_settings (id) values (true);
revoke all on private.ai_settings from public, anon, authenticated;

-- عدد الطلبات في كل شهر (الحد الشهري؛ يُستهلك في م-3)
create table private.ai_usage (
  period date primary key check (extract(day from period) = 1),
  requests int not null default 0 check (requests >= 0)
);
revoke all on private.ai_usage from public, anon, authenticated;

create function private.ai_settings_view() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'enabled', s.enabled,
    'model', s.model,
    'fallback_model', s.fallback_model,
    'monthly_limit', s.monthly_limit,
    'has_key', s.key_enc is not null,
    'key_last4', s.key_last4,
    'key_set_at', s.key_set_at,
    'key_set_by', (select p.full_name from public.profiles p where p.id = s.key_set_by),
    'used_this_month', coalesce((select u.requests from private.ai_usage u where u.period = date_trunc('month', now())::date), 0))
  from private.ai_settings s where s.id
$$;

create function private.require_settings_ai() returns void
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not private.has_permission('settings.ai', null) then
    perform private.raise_error('forbidden', jsonb_build_object('permission', 'settings.ai'));
  end if;
end
$$;

create function private.get_ai_settings() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  perform private.require_settings_ai();
  return private.ai_settings_view();
end
$$;

create function private.set_ai_settings(p_enabled boolean, p_model text, p_monthly_limit int, p_fallback_model text default null) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  s private.ai_settings;
  v_model text := btrim(coalesce(p_model, ''));
  v_fallback text := nullif(btrim(coalesce(p_fallback_model, '')), '');
  v_changed text[] := '{}';
begin
  perform private.require_settings_ai();
  if p_enabled is null or p_monthly_limit is null or p_monthly_limit not between 0 and 100000 or not private.ai_free_model_ok(v_model) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('model', 'monthly_limit')));
  end if;
  if v_fallback is not null and not private.ai_model_ok(v_fallback) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('fallback_model')));
  end if;
  select * into s from private.ai_settings where id for update;
  if p_enabled and s.key_enc is null then
    perform private.raise_error('invalid_state', jsonb_build_object('reason', 'ai_no_key'));
  end if;
  if s.enabled is distinct from p_enabled then v_changed := v_changed || 'enabled'::text; end if;
  if s.model is distinct from v_model then v_changed := v_changed || 'model'::text; end if;
  if s.fallback_model is distinct from v_fallback then v_changed := v_changed || 'fallback_model'::text; end if;
  if s.monthly_limit is distinct from p_monthly_limit then v_changed := v_changed || 'monthly_limit'::text; end if;
  update private.ai_settings set enabled = p_enabled, model = v_model, fallback_model = v_fallback, monthly_limit = p_monthly_limit,
    updated_at = now(), updated_by = (select auth.uid()) where id;
  if cardinality(v_changed) > 0 then
    perform audit.log('ai_settings_updated', 'ai_settings', 'openrouter', null, v_changed,
      jsonb_build_object('enabled', p_enabled, 'model', v_model, 'fallback_model', v_fallback, 'monthly_limit', p_monthly_limit));
  end if;
  return private.ai_settings_view();
end
$$;

-- المفتاح المشفَّر من مسار الخادم (p_token صيغة v1 من lib/server/pii)؛ null يحذفه ويوقف الاستعمال
create function private.set_ai_key(p_token text, p_last4 text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
begin
  perform private.require_settings_ai();
  if (p_token is null) <> (p_last4 is null)
     or (p_token is not null and (p_token !~ '^v1:[A-Za-z0-9_-]+:[A-Za-z0-9_-]+:[A-Za-z0-9_-]+$' or p_last4 !~ '^[\x21-\x7e]{1,4}$')) then
    perform private.raise_error('validation_failed', jsonb_build_object('fields', jsonb_build_array('api_key')));
  end if;
  update private.ai_settings set key_enc = p_token, key_last4 = p_last4,
    key_set_at = case when p_token is null then null else now() end,
    key_set_by = case when p_token is null then null else (select auth.uid()) end,
    enabled = case when p_token is null then false else enabled end,
    updated_at = now(), updated_by = (select auth.uid())
  where id;
  perform audit.log(case when p_token is null then 'ai_key_cleared' else 'ai_key_set' end, 'ai_settings', 'openrouter', null, array['api_key'], '{}'::jsonb);
  return private.ai_settings_view();
end
$$;

-- لمسار الخادم وحده (service_role): الإعداد مع المفتاح المشفَّر ليُفك في Next.js
create function private.admin_ai_runtime() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select private.ai_settings_view() || jsonb_build_object('key_enc', s.key_enc)
  from private.ai_settings s where s.id
$$;

revoke all on function private.ai_free_model_ok(text), private.ai_model_ok(text), private.ai_settings_view(), private.require_settings_ai(), private.get_ai_settings(),
  private.set_ai_settings(boolean, text, int, text), private.set_ai_key(text, text), private.admin_ai_runtime() from public, anon, authenticated;
-- الأغلفة في public بصفة المستدعي (لا SECURITY DEFINER في public)، فتُمنح الدوال الخاصة المعرِّفة لمن يستدعيها
grant execute on function private.get_ai_settings(), private.set_ai_settings(boolean, text, int, text), private.set_ai_key(text, text) to authenticated;
grant execute on function private.admin_ai_runtime() to service_role;

create function public.get_ai_settings() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.get_ai_settings() $$;
create function public.set_ai_settings(p_enabled boolean, p_model text, p_monthly_limit int, p_fallback_model text default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.set_ai_settings(p_enabled, p_model, p_monthly_limit, p_fallback_model) $$;
create function public.set_ai_key(p_token text, p_last4 text) returns jsonb
language sql security invoker set search_path = '' as $$ select private.set_ai_key(p_token, p_last4) $$;
create function public.admin_ai_runtime() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.admin_ai_runtime() $$;

revoke all on function public.get_ai_settings(), public.set_ai_settings(boolean, text, int, text), public.set_ai_key(text, text),
  public.admin_ai_runtime() from public, anon, authenticated;
grant execute on function public.get_ai_settings(), public.set_ai_settings(boolean, text, int, text), public.set_ai_key(text, text) to authenticated;
grant execute on function public.admin_ai_runtime() to service_role;
