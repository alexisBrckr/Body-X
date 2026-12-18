-- Suppression de son propre compte (exigée par l'App Store).
-- Supprime l'utilisateur connecté ; ses données (clés, synchro, profil, abonnements,
-- statistiques partagées) partent en cascade. Le journal local n'est pas concerné.
create function public.delete_my_account()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (select auth.uid()) is null then
    raise exception 'non authentifié';
  end if;
  delete from auth.users where id = (select auth.uid());
end;
$$;

revoke execute on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;
