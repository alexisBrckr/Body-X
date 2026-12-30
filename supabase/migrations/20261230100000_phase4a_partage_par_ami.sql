-- Body X, phase 4a : partage choisi ami par ami (statistiques et carte) et bio de profil.
--
-- Règles de confidentialité :
-- - rien n'est partagé par défaut : une ligne de `share_grants` est nécessaire pour chaque ami ;
-- - le filtrage est fait ICI, côté serveur : un ami ne peut lire que ce que son propre droit autorise ;
-- - la carte partagée contient uniquement : position, type de rencontre (body / kiss / preli),
--   mois et ville. Jamais de prénom, de note, de photo, d'adresse précise ni de texte libre ;
-- - le journal reste chiffré de bout en bout (phase 2) : il n'est jamais concerné.
--
-- Compatibilité 2.1 : les anciennes versions lisaient `shared_stats` directement. Cette lecture
-- directe est retirée volontairement (sinon le choix par ami serait contournable) ; les amis encore
-- en 2.1 ne voient plus les statistiques tant qu'ils n'ont pas mis à jour. Les requêtes de la 2.1
-- sur `profiles` (colonnes explicites) ne sont pas affectées par la nouvelle colonne `bio`.

-- ── Bio ─────────────────────────────────────────────────────────────────────
alter table public.profiles
  add column bio text check (bio is null or char_length(bio) <= 160);

-- ── Droits de partage par ami ───────────────────────────────────────────────
create table public.share_grants (
  owner_id    uuid not null references public.profiles (user_id) on delete cascade,
  viewer_id   uuid not null references public.profiles (user_id) on delete cascade,
  stats       text[] not null default '{}',
  map         boolean not null default false,
  updated_at  timestamptz not null default now(),
  primary key (owner_id, viewer_id),
  check (owner_id <> viewer_id)
);
create index share_grants_viewer_idx on public.share_grants (viewer_id);

create function public.share_grants_validate()
returns trigger
language plpgsql
set search_path = ''
as $$
declare k text;
begin
  if cardinality(new.stats) > 20 then raise exception 'droits invalides'; end if;
  foreach k in array new.stats loop
    if k not in ('body_count', 'kiss_count', 'preli_count', 'year_count', 'avg_rating',
                 'total_count', 'people_count', 'month_count', 'per_month',
                 'best_month_count', 'repeat_people', 'longest_gap_days', 'meet_again_pct') then
      raise exception 'statistique non autorisée : %', k;
    end if;
  end loop;
  new.stats := (select coalesce(array_agg(distinct s order by s), '{}') from unnest(new.stats) s);
  new.updated_at := now();
  return new;
end;
$$;
revoke execute on function public.share_grants_validate() from public, anon, authenticated;

create trigger share_grants_validate
before insert or update on public.share_grants
for each row execute function public.share_grants_validate();

alter table public.share_grants enable row level security;
revoke all on public.share_grants from anon, authenticated;
grant select, insert, update, delete on public.share_grants to authenticated;

create policy share_grants_select on public.share_grants
  for select to authenticated using (owner_id = (select auth.uid()));
-- On ne peut accorder un droit qu'à une personne qui nous suit (demande acceptée).
create policy share_grants_insert on public.share_grants
  for insert to authenticated
  with check (
    owner_id = (select auth.uid())
    and exists (select 1 from public.follows f
                where f.follower_id = share_grants.viewer_id
                  and f.followee_id = share_grants.owner_id
                  and f.status = 'accepted')
  );
create policy share_grants_update on public.share_grants
  for update to authenticated
  using (owner_id = (select auth.uid())) with check (owner_id = (select auth.uid()));
create policy share_grants_delete on public.share_grants
  for delete to authenticated using (owner_id = (select auth.uid()));

-- Une relation qui disparaît (désabonnement, retrait, blocage) emporte les droits :
-- une nouvelle demande ne retrouve jamais d'anciens accès.
create function public.follows_drop_grants()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.share_grants
   where owner_id = old.followee_id and viewer_id = old.follower_id;
  return old;
end;
$$;
revoke execute on function public.follows_drop_grants() from public, anon, authenticated;

create trigger follows_drop_grants
after delete on public.follows
for each row execute function public.follows_drop_grants();

-- ── Statistiques : lecture uniquement via friend_stats ──────────────────────
drop policy shared_stats_select on public.shared_stats;
create policy shared_stats_select on public.shared_stats
  for select to authenticated using (user_id = (select auth.uid()));

-- Pour chaque personne que je suis (relation acceptée) et qui m'a accordé un droit :
-- les seules statistiques autorisées, et si une carte est partagée avec moi.
create function public.friend_stats(ids uuid[])
returns table (user_id uuid, stats jsonb, updated_at timestamptz, has_map boolean)
language sql
security definer
stable
set search_path = ''
as $$
  select g.owner_id,
         coalesce((select jsonb_object_agg(e.key, e.value)
                   from jsonb_each(coalesce(s.stats, '{}'::jsonb)) e
                   where e.key = any (g.stats)), '{}'::jsonb),
         s.updated_at,
         g.map
  from public.share_grants g
  join public.follows f
    on f.follower_id = g.viewer_id and f.followee_id = g.owner_id and f.status = 'accepted'
  left join public.shared_stats s on s.user_id = g.owner_id
  where g.viewer_id = (select auth.uid())
    and g.owner_id = any (ids);
$$;
revoke execute on function public.friend_stats(uuid[]) from public, anon;
grant execute on function public.friend_stats(uuid[]) to authenticated;

-- Quand plus aucun droit ne contient de statistique, la ligne publiée est supprimée.
create function public.share_grants_cleanup()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare v_owner uuid := coalesce(old.owner_id, new.owner_id);
begin
  if not exists (select 1 from public.share_grants g where g.owner_id = v_owner and cardinality(g.stats) > 0) then
    delete from public.shared_stats where user_id = v_owner;
  end if;
  if not exists (select 1 from public.share_grants g where g.owner_id = v_owner and g.map) then
    delete from public.shared_map where owner_id = v_owner;
  end if;
  return null;
end;
$$;
revoke execute on function public.share_grants_cleanup() from public, anon, authenticated;

-- ── Carte partagée ──────────────────────────────────────────────────────────
-- points : [{ "lat": 48.85, "lon": 2.35, "t": ["body"], "m": "2026-11", "c": "Paris" }, ...]
create table public.shared_map (
  owner_id    uuid primary key references public.profiles (user_id) on delete cascade,
  points      jsonb not null default '[]'::jsonb,
  updated_at  timestamptz not null default now()
);

create function public.shared_map_validate()
returns trigger
language plpgsql
set search_path = ''
as $$
declare p jsonb; k text; t jsonb;
begin
  if jsonb_typeof(new.points) <> 'array'
     or jsonb_array_length(new.points) > 3000
     or pg_column_size(new.points) > 600000 then
    raise exception 'carte invalide';
  end if;
  for p in select value from jsonb_array_elements(new.points) loop
    if jsonb_typeof(p) <> 'object' then raise exception 'carte invalide'; end if;
    for k in select jsonb_object_keys(p) loop
      if k not in ('lat', 'lon', 't', 'm', 'c') then
        raise exception 'champ non autorisé : %', k;
      end if;
    end loop;
    if jsonb_typeof(p -> 'lat') <> 'number' or jsonb_typeof(p -> 'lon') <> 'number'
       or (p ->> 'lat')::numeric not between -90 and 90
       or (p ->> 'lon')::numeric not between -180 and 180 then
      raise exception 'position invalide';
    end if;
    if jsonb_typeof(p -> 't') <> 'array' or jsonb_array_length(p -> 't') not between 1 and 3 then
      raise exception 'type invalide';
    end if;
    for t in select value from jsonb_array_elements(p -> 't') loop
      if t #>> '{}' not in ('body', 'kiss', 'preli') then raise exception 'type invalide'; end if;
    end loop;
    if p ? 'm' and (jsonb_typeof(p -> 'm') <> 'string' or (p ->> 'm') !~ '^[0-9]{4}-[0-9]{2}$') then
      raise exception 'mois invalide';
    end if;
    if p ? 'c' and (jsonb_typeof(p -> 'c') <> 'string' or char_length(p ->> 'c') > 80) then
      raise exception 'ville invalide';
    end if;
  end loop;
  new.updated_at := now();
  return new;
end;
$$;
revoke execute on function public.shared_map_validate() from public, anon, authenticated;

create trigger shared_map_validate
before insert or update on public.shared_map
for each row execute function public.shared_map_validate();

alter table public.shared_map enable row level security;
revoke all on public.shared_map from anon, authenticated;
grant select, insert, update, delete on public.shared_map to authenticated;

-- Seul le propriétaire accède à la table ; les amis passent par friend_map().
create policy shared_map_owner on public.shared_map
  for all to authenticated
  using (owner_id = (select auth.uid())) with check (owner_id = (select auth.uid()));

-- Ne publier la carte que si au moins un ami y a droit.
create function public.shared_map_requires_grant()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (select 1 from public.share_grants g where g.owner_id = new.owner_id and g.map) then
    raise exception 'aucun partage de carte';
  end if;
  return new;
end;
$$;
revoke execute on function public.shared_map_requires_grant() from public, anon, authenticated;

create trigger shared_map_requires_grant
before insert or update on public.shared_map
for each row execute function public.shared_map_requires_grant();

create trigger share_grants_cleanup
after update or delete on public.share_grants
for each row execute function public.share_grants_cleanup();

-- La carte d'une personne, uniquement si elle l'a partagée avec moi.
create function public.friend_map(target uuid)
returns table (points jsonb, updated_at timestamptz)
language sql
security definer
stable
set search_path = ''
as $$
  select m.points, m.updated_at
  from public.shared_map m
  join public.share_grants g on g.owner_id = m.owner_id and g.viewer_id = (select auth.uid()) and g.map
  join public.follows f
    on f.follower_id = g.viewer_id and f.followee_id = g.owner_id and f.status = 'accepted'
  where m.owner_id = target;
$$;
revoke execute on function public.friend_map(uuid) from public, anon;
grant execute on function public.friend_map(uuid) to authenticated;
