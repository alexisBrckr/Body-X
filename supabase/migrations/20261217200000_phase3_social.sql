-- Body X, phase 3 : abonnés / abonnements (profil privé, demande à accepter).
--
-- Règles de confidentialité :
-- - le journal n'est JAMAIS concerné (il reste chiffré de bout en bout, phase 2) ;
-- - seules les statistiques agrégées que l'utilisateur choisit de partager sont visibles,
--   et seulement par ses abonnés acceptés ;
-- - un profil n'expose que son pseudo et son nom affiché, et uniquement aux personnes
--   avec qui existe une relation (demande envoyée, reçue ou acceptée) ou par recherche exacte.

create table public.profiles (
  user_id       uuid primary key references auth.users (id) on delete cascade,
  username      text not null unique check (username ~ '^[a-z0-9_]{3,20}$'),
  display_name  text not null default '' check (char_length(display_name) <= 40),
  created_at    timestamptz not null default now()
);

create table public.follows (
  follower_id   uuid not null references public.profiles (user_id) on delete cascade,
  followee_id   uuid not null references public.profiles (user_id) on delete cascade,
  status        text not null default 'pending' check (status in ('pending', 'accepted')),
  created_at    timestamptz not null default now(),
  primary key (follower_id, followee_id),
  check (follower_id <> followee_id)
);
create index follows_followee_idx on public.follows (followee_id, status);

-- Statistiques partagées : un petit objet de nombres, rien d'autre.
create table public.shared_stats (
  user_id     uuid primary key references public.profiles (user_id) on delete cascade,
  stats       jsonb not null default '{}'::jsonb,
  updated_at  timestamptz not null default now()
);

create function public.shared_stats_validate()
returns trigger
language plpgsql
set search_path = ''
as $$
declare k text;
begin
  if jsonb_typeof(new.stats) <> 'object' or pg_column_size(new.stats) > 1024 then
    raise exception 'stats invalides';
  end if;
  for k in select jsonb_object_keys(new.stats) loop
    if k not in ('body_count', 'kiss_count', 'preli_count', 'year_count', 'avg_rating')
       or jsonb_typeof(new.stats -> k) <> 'number' then
      raise exception 'statistique non autorisée : %', k;
    end if;
  end loop;
  new.updated_at := now();
  return new;
end;
$$;
revoke execute on function public.shared_stats_validate() from public, anon, authenticated;

create trigger shared_stats_validate
before insert or update on public.shared_stats
for each row execute function public.shared_stats_validate();

-- Une demande ne peut qu'être créée « pending » par son auteur, puis acceptée par le destinataire ;
-- les identifiants ne changent jamais.
create function public.follows_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    new.status := 'pending';
    new.created_at := now();
  else
    if new.follower_id <> old.follower_id or new.followee_id <> old.followee_id
       or new.created_at <> old.created_at then
      raise exception 'modification interdite';
    end if;
  end if;
  return new;
end;
$$;
revoke execute on function public.follows_guard() from public, anon, authenticated;

create trigger follows_guard
before insert or update on public.follows
for each row execute function public.follows_guard();

-- Droits
alter table public.profiles     enable row level security;
alter table public.follows      enable row level security;
alter table public.shared_stats enable row level security;

revoke all on public.profiles, public.follows, public.shared_stats from anon, authenticated;
grant select, insert, update on public.profiles to authenticated;
grant select, insert, update, delete on public.follows to authenticated;
grant select, insert, update, delete on public.shared_stats to authenticated;

-- Profils : le sien, et ceux avec qui il existe une relation.
create policy profiles_select on public.profiles
  for select to authenticated
  using (
    user_id = (select auth.uid())
    or exists (
      select 1 from public.follows f
      where (f.follower_id = (select auth.uid()) and f.followee_id = profiles.user_id)
         or (f.followee_id = (select auth.uid()) and f.follower_id = profiles.user_id)
    )
  );
create policy profiles_insert on public.profiles
  for insert to authenticated with check (user_id = (select auth.uid()));
create policy profiles_update on public.profiles
  for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

-- Relations : visibles par les deux parties.
create policy follows_select on public.follows
  for select to authenticated
  using (follower_id = (select auth.uid()) or followee_id = (select auth.uid()));
create policy follows_insert on public.follows
  for insert to authenticated with check (follower_id = (select auth.uid()));
create policy follows_accept on public.follows
  for update to authenticated
  using (followee_id = (select auth.uid()))
  with check (followee_id = (select auth.uid()) and status = 'accepted');
create policy follows_delete on public.follows
  for delete to authenticated
  using (follower_id = (select auth.uid()) or followee_id = (select auth.uid()));

-- Statistiques : le propriétaire, et ses abonnés acceptés.
create policy shared_stats_select on public.shared_stats
  for select to authenticated
  using (
    user_id = (select auth.uid())
    or exists (
      select 1 from public.follows f
      where f.follower_id = (select auth.uid())
        and f.followee_id = shared_stats.user_id
        and f.status = 'accepted'
    )
  );
create policy shared_stats_write on public.shared_stats
  for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

-- Recherche par pseudo : préfixe d'au moins 3 caractères, 10 résultats au plus,
-- sans exposer la table (pas d'énumération).
create function public.search_profiles(prefix text)
returns table (user_id uuid, username text, display_name text)
language sql
security definer
stable
set search_path = ''
as $$
  select p.user_id, p.username, p.display_name
  from public.profiles p
  where char_length(prefix) >= 3
    and p.username like lower(replace(replace(replace(prefix, '\', '\\'), '%', '\%'), '_', '\_')) || '%'
    and p.user_id <> (select auth.uid())
  order by p.username
  limit 10;
$$;
revoke execute on function public.search_profiles(text) from public, anon;
grant execute on function public.search_profiles(text) to authenticated;
