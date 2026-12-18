-- Body X, phase 3h : bloquer et signaler un profil (exigé par l'App Store pour les contenus d'autres utilisateurs).
-- - Bloquer : coupe toute relation dans les deux sens, masque le profil des résultats de recherche
--   et empêche toute nouvelle demande dans les deux sens, sans révéler le blocage à la personne bloquée.
-- - Signaler : enregistre un signalement lisible uniquement par l'administrateur (tableau de bord Supabase).

-- ── Blocages ────────────────────────────────────────────────────────────────
create table public.blocks (
  blocker_id uuid not null references public.profiles (user_id) on delete cascade,
  blocked_id uuid not null references public.profiles (user_id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  check (blocker_id <> blocked_id)
);
alter table public.blocks enable row level security;
revoke all on public.blocks from anon, authenticated;
grant select, delete on public.blocks to authenticated;   -- l'écriture passe uniquement par block_user()

create policy blocks_select on public.blocks
  for select to authenticated using (blocker_id = (select auth.uid()));
create policy blocks_delete on public.blocks
  for delete to authenticated using (blocker_id = (select auth.uid()));

-- Bloquer : supprime les relations dans les deux sens puis enregistre le blocage.
create function public.block_user(target uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare me uuid := (select auth.uid());
begin
  if me is null then raise exception 'non authentifié'; end if;
  if target is null or target = me then raise exception 'blocage impossible'; end if;
  if not exists (select 1 from public.profiles where user_id = target) then
    raise exception 'blocage impossible';
  end if;
  delete from public.follows
   where (follower_id = me and followee_id = target)
      or (follower_id = target and followee_id = me);
  insert into public.blocks (blocker_id, blocked_id) values (me, target)
  on conflict do nothing;
end;
$$;
revoke execute on function public.block_user(uuid) from public, anon;
grant execute on function public.block_user(uuid) to authenticated;

-- Aucune demande entre deux personnes dont l'une a bloqué l'autre (message volontairement neutre).
create function public.follows_block_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if exists (
    select 1 from public.blocks b
    where (b.blocker_id = new.follower_id and b.blocked_id = new.followee_id)
       or (b.blocker_id = new.followee_id and b.blocked_id = new.follower_id)
  ) then
    raise exception 'demande impossible';
  end if;
  return new;
end;
$$;
revoke execute on function public.follows_block_guard() from public, anon, authenticated;

create trigger follows_block_guard
before insert on public.follows
for each row execute function public.follows_block_guard();

-- La recherche ignore les profils bloqués ou qui nous ont bloqué.
drop function if exists public.search_profiles(text);
create function public.search_profiles(prefix text)
returns table (user_id uuid, username text, display_name text, avatar text)
language sql
security definer
stable
set search_path = ''
as $$
  with q as (
    select replace(replace(replace(lower(prefix), '\', '\\'), '%', '\%'), '_', '\_') || '%' as pat
  )
  select p.user_id, p.username, p.display_name, p.avatar
  from public.profiles p, q
  where char_length(prefix) >= 3
    and (p.username like q.pat or lower(p.display_name) like q.pat)
    and p.user_id <> (select auth.uid())
    and not exists (
      select 1 from public.blocks b
      where (b.blocker_id = (select auth.uid()) and b.blocked_id = p.user_id)
         or (b.blocked_id = (select auth.uid()) and b.blocker_id = p.user_id)
    )
  order by (p.username like q.pat) desc, p.username
  limit 10;
$$;
revoke execute on function public.search_profiles(text) from public, anon;
grant execute on function public.search_profiles(text) to authenticated;

-- ── Signalements ────────────────────────────────────────────────────────────
create table public.reports (
  id          uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references public.profiles (user_id) on delete cascade,
  reported_id uuid not null references public.profiles (user_id) on delete cascade,
  reason      text not null check (reason in ('inappropriate', 'harassment', 'impersonation', 'other')),
  created_at  timestamptz not null default now(),
  check (reporter_id <> reported_id)
);
alter table public.reports enable row level security;
revoke all on public.reports from anon, authenticated;
grant insert on public.reports to authenticated;           -- aucune lecture côté app

create policy reports_insert on public.reports
  for insert to authenticated with check (reporter_id = (select auth.uid()));

-- Anti-abus : 10 signalements par jour et par personne.
create function public.reports_limit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  new.created_at := now();
  if (select count(*) from public.reports
       where reporter_id = new.reporter_id and created_at > now() - interval '1 day') >= 10 then
    raise exception 'trop de signalements';
  end if;
  return new;
end;
$$;
revoke execute on function public.reports_limit() from public, anon, authenticated;

create trigger reports_limit
before insert on public.reports
for each row execute function public.reports_limit();
