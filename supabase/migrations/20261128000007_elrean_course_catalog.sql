create table private.learning_course_offers (
  program_id uuid primary key references public.programs(id) on delete cascade,
  draft jsonb not null,
  published jsonb,
  version int not null default 1,
  updated_at timestamptz not null default now(),
  updated_by uuid not null,
  published_at timestamptz
);
alter table private.learning_course_offers enable row level security;
revoke all on private.learning_course_offers from public,anon,authenticated,service_role;

create function public.learning_catalog() returns jsonb
language sql stable security definer set search_path='' as $$
  select coalesce(jsonb_agg(o.published || jsonb_build_object('code', p.code, 'title', p.name) order by p.code), '[]')
  from public.programs p join private.learning_course_offers o on o.program_id=p.id
  where p.active and p.type='course' and p.code is not null and o.published is not null;
$$;

create function public.learning_catalog_admin() returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
  if not private.current_user_active() or not coalesce(private.has_permission('settings.manage',null),false) then
    raise exception using errcode='42501',message='catalog_forbidden';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'code',p.code,'title',p.name,
    'draft',o.draft,'published',o.published is not null,
    'has_changes',o.published is distinct from o.draft,'version',coalesce(o.version,0),'published_at',o.published_at) order by p.code)
    from public.programs p left join private.learning_course_offers o on o.program_id=p.id
    where p.active and p.type='course' and p.code is not null), '[]');
end;
$$;

create function public.learning_catalog_save(p_program uuid,p_version integer,p_action text,p_offer jsonb) returns void
language plpgsql security definer set search_path='' as $$
declare
  v_current private.learning_course_offers;
  v_draft jsonb;
  v_ar text := btrim(coalesce(p_offer->>'description_ar',''));
  v_outline_ar text := btrim(coalesce(p_offer->>'outline_ar',''));
  v_title_en text := btrim(coalesce(p_offer->>'title_en',''));
  v_en text := btrim(coalesce(p_offer->>'description_en',''));
  v_outline_en text := btrim(coalesce(p_offer->>'outline_en',''));
  v_lang text := p_offer->>'language';
  v_mode text := p_offer->>'mode';
  v_price text := p_offer->>'pricing';
  v_amount text := p_offer->>'amount';
  v_currency text := p_offer->>'currency';
begin
  if not private.current_user_active() or not coalesce(private.has_permission('settings.manage',null),false) then
    raise exception using errcode='42501',message='catalog_forbidden';
  end if;
  if p_action is null or p_action not in ('save','publish','withdraw') then raise exception 'catalog_invalid'; end if;
  perform 1 from public.programs where id=p_program and active and type='course' and code is not null for update;
  if not found then raise exception 'catalog_invalid'; end if;
  select * into v_current from private.learning_course_offers where program_id=p_program;
  if p_version is distinct from coalesce(v_current.version,0) then raise exception 'catalog_conflict'; end if;

  if p_action='withdraw' then
    update private.learning_course_offers set published=null,published_at=null,version=version+1,
      updated_at=now(),updated_by=(select auth.uid()) where program_id=p_program and published is not null;
    return;
  end if;

  if coalesce(v_lang,'') not in ('ar','en','both') or coalesce(v_mode,'') not in ('live','self','mixed')
    or coalesce(v_price,'') not in ('free','monthly') or length(v_ar)>2500 or length(v_outline_ar)>4500
    or length(v_title_en)>160 or length(v_en)>2500 or length(v_outline_en)>4500 then raise exception 'catalog_invalid'; end if;
  if v_price='monthly' then
    if coalesce(v_amount,'') !~ '^[0-9]{1,6}([.][0-9]{1,2})?$'
      or coalesce(v_currency,'') not in ('EGP','USD','EUR','GBP','SAR','AED') then raise exception 'catalog_invalid_price'; end if;
    if v_amount::numeric<=0 then raise exception 'catalog_invalid_price'; end if;
  end if;
  if p_action='publish' and (v_ar='' or v_outline_ar='' or
    ((v_title_en<>'' or v_en<>'' or v_outline_en<>'') and (v_title_en='' or v_en='' or v_outline_en=''))) then
    raise exception 'catalog_incomplete';
  end if;

  v_draft := jsonb_build_object('description_ar',v_ar,'outline_ar',v_outline_ar,'title_en',v_title_en,
    'description_en',v_en,'outline_en',v_outline_en,'language',v_lang,'mode',v_mode,'pricing',v_price,
    'amount',case when v_price='monthly' then v_amount::numeric end,'currency',case when v_price='monthly' then v_currency end);
  insert into private.learning_course_offers(program_id,draft,published,published_at,updated_by)
  values(p_program,v_draft,case when p_action='publish' then v_draft end,case when p_action='publish' then now() end,(select auth.uid()))
  on conflict(program_id) do update set draft=excluded.draft,
    published=case when p_action='publish' then excluded.published else v_current.published end,
    published_at=case when p_action='publish' then excluded.published_at else v_current.published_at end,
    version=v_current.version+1,updated_at=now(),updated_by=excluded.updated_by;
end;
$$;

revoke all on function public.learning_catalog(),public.learning_catalog_admin(),
  public.learning_catalog_save(uuid,integer,text,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.learning_catalog() to anon,authenticated;
grant execute on function public.learning_catalog_admin(),public.learning_catalog_save(uuid,integer,text,jsonb) to authenticated;
notify pgrst,'reload schema';
