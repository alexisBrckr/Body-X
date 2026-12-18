-- Body X, phase 1 (comptes) : base de départ.
--
-- Phase 1 n'utilise que Supabase Auth (schéma `auth`, géré par Supabase).
-- Aucune table n'est créée dans `public` : rien n'est exposé par l'API.
--
-- Garde-fou pour les phases suivantes : les futures tables de `public` ne
-- doivent pas être lisibles par défaut par un client non connecté (rôle anon).
-- Chaque future table devra aussi activer la RLS avec une politique explicite,
-- par exemple : using (auth.uid() = user_id).

alter default privileges in schema public revoke all on tables from anon;
alter default privileges in schema public revoke all on sequences from anon;
alter default privileges in schema public revoke all on functions from anon;
