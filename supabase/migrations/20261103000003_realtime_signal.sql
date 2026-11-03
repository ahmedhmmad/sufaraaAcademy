-- 6-2 (spec/31، D97): التحديث الحي عبر Supabase Realtime بدل الاستطلاع وحده (D68).
-- لا يُبث محتوى: صف إشارة لكل مستخدم يتغير وقتُه عند رسالة أو إشعار جديد، ويشترك المتصفح في صفه وحده (RLS)،
-- ثم يقرأ messages_signal كما كان. الاستطلاع يبقى احتياطاً بفاصل أطول.

create table public.user_signals (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  changed_at timestamptz not null default now()
);
alter table public.user_signals enable row level security;
alter table public.user_signals force row level security;
create policy user_signals_select on public.user_signals for select to authenticated using (user_id = (select auth.uid()));
revoke all on public.user_signals from anon, authenticated;
grant select on public.user_signals to authenticated;

create function private.touch_signal(p_user uuid) returns void
language sql security definer set search_path = ''
as $$
  insert into public.user_signals (user_id, changed_at) select p_user, now()
   where exists (select 1 from public.profiles where id = p_user)
  on conflict (user_id) do update set changed_at = excluded.changed_at
$$;
revoke all on function private.touch_signal(uuid) from public, anon, authenticated;

create function private.signal_on_notification() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  perform private.touch_signal(new.user_id);
  return null;
end
$$;
revoke all on function private.signal_on_notification() from public, anon, authenticated;
create trigger trg_signal_notification after insert on public.notifications for each row execute function private.signal_on_notification();

create function private.signal_on_message() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  perform private.touch_signal(cp.user_id) from public.conversation_participants cp where cp.conversation_id = new.conversation_id;
  return null;
end
$$;
revoke all on function private.signal_on_message() from public, anon, authenticated;
create trigger trg_signal_message after insert on public.messages for each row execute function private.signal_on_message();

do $$
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    create publication supabase_realtime;
  end if;
end
$$;
alter publication supabase_realtime add table public.user_signals;
