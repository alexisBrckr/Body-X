-- Body X, phase 3d : la recherche trouve aussi par nom affiché (préfixe, sans casse).
-- Mêmes garde-fous qu'avant : 3 caractères minimum, 10 résultats, soi-même exclu,
-- les correspondances sur le pseudo passent en premier. Aucune photo n'est renvoyée.
create or replace function public.search_profiles(prefix text)
returns table (user_id uuid, username text, display_name text)
language sql
security definer
stable
set search_path = ''
as $$
  with q as (
    select replace(replace(replace(lower(prefix), '\', '\\'), '%', '\%'), '_', '\_') || '%' as pat
  )
  select p.user_id, p.username, p.display_name
  from public.profiles p, q
  where char_length(prefix) >= 3
    and (p.username like q.pat or lower(p.display_name) like q.pat)
    and p.user_id <> (select auth.uid())
  order by (p.username like q.pat) desc, p.username
  limit 10;
$$;
revoke execute on function public.search_profiles(text) from public, anon;
grant execute on function public.search_profiles(text) to authenticated;
