-- D121: أرشيف الحلقات والدورات (بطلب المالك 2026-11-18): الأرشفة تُخفي الحلقة أو الدورة من القوائم والكشوف والتقارير وبنود
-- الرواتب (كلها تقرأ الحلقات النشطة)، ويبقى طلابها وتسجيلاتهم وتقدمهم كما هي دون أي تعديل؛ والاستعادة تعيدها كما كانت.
-- الفرق عن «الإيقاف» القائم: الأرشفة لا تشترط تفريغها من الطلاب. الصلاحية: circles.manage لمركزها ونوعها.
create function private.archive_circle(p_circle uuid, p_archive boolean) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare c public.circles;
begin
  select * into c from public.circles where id = p_circle for update;
  if not found then perform private.raise_error('not_found'); end if;
  perform private.require_perm('circles.manage', c.center_id, c.type);
  if p_archive then
    if c.archived_at is not null then return to_jsonb(c); end if;
    update public.circles set active = false, archived_at = now() where id = c.id returning * into c;
  else
    if c.archived_at is null then return to_jsonb(c); end if;
    if not exists (select 1 from public.centers where id = c.center_id and active) then
      perform private.raise_error('invalid_state', jsonb_build_object('reason', 'center_is_not_active'));
    end if;
    update public.circles set active = true, archived_at = null where id = c.id returning * into c;
  end if;
  return to_jsonb(c);
end
$$;
create function public.archive_circle(p_circle uuid, p_archive boolean) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.archive_circle(p_circle, p_archive) $$;
revoke all on function private.archive_circle(uuid, boolean), public.archive_circle(uuid, boolean) from public, anon;
grant execute on function private.archive_circle(uuid, boolean), public.archive_circle(uuid, boolean) to authenticated;
