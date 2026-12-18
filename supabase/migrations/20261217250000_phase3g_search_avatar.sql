-- Body X, phase 3g : la recherche renvoie aussi la photo de profil (avatar), pour l'afficher dans les résultats.
-- Le type de retour change : il faut recréer la fonction. Mêmes garde-fous que phase3d.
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
  order by (p.username like q.pat) desc, p.username
  limit 10;
$$;

revoke execute on function public.search_profiles(text) from public, anon;
grant execute on function public.search_profiles(text) to authenticated;
