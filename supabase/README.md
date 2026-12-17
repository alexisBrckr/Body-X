# Supabase (Body X)

- Projet de développement : `bodyx-dev` (région eu-west-3, Paris). Aucune production sans accord explicite.
- Le schéma et les règles de sécurité vivent ici, en SQL versionné : `supabase/migrations/`.
- Phase 1 : authentification seule (Sign in with Apple, e-mail). Aucune table `public`.
- Règle : toute table de `public` active la RLS dès sa création, avec politique explicite par `auth.uid()`.
- Seule la clé publique (publishable/anon) peut figurer dans l'app. La clé `service_role` n'existe que côté serveur (Edge Functions), jamais dans l'app ni Git.
