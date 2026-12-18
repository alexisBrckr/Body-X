-- Body X, phase 3c : photo de profil et statistiques partageables supplémentaires.
--
-- Photo : une petite image JPEG (256 px, quelques Ko) encodée en base64 dans profiles.avatar.
-- Pas de Storage : aucune URL à signer, et elle suit exactement les règles RLS de profiles
-- (visible par soi-même et par les personnes avec qui il existe une relation).

alter table public.profiles
  add column avatar text check (avatar is null or char_length(avatar) <= 60000);

-- Statistiques : on ajoute des nombres agrégés, toujours rien de plus (jamais de lieu, de nom ni de date).
create or replace function public.shared_stats_validate()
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
    if k not in ('body_count', 'kiss_count', 'preli_count', 'year_count', 'avg_rating',
                 'total_count', 'people_count', 'month_count', 'per_month',
                 'best_month_count', 'repeat_people', 'longest_gap_days', 'meet_again_pct')
       or jsonb_typeof(new.stats -> k) <> 'number' then
      raise exception 'statistique non autorisée : %', k;
    end if;
  end loop;
  new.updated_at := now();
  return new;
end;
$$;
revoke execute on function public.shared_stats_validate() from public, anon, authenticated;
