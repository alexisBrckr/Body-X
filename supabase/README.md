# Supabase (Body X)

- Projet de développement : `bodyx-dev` (région eu-west-3, Paris). Aucune production sans accord explicite.
- Le schéma et les règles de sécurité vivent ici, en SQL versionné : `supabase/migrations/`.
- Phase 1 : authentification seule (Sign in with Apple, e-mail). Aucune table `public`.
- Règle : toute table de `public` active la RLS dès sa création, avec politique explicite par `auth.uid()`.
- Seule la clé publique (publishable/anon) peut figurer dans l'app. La clé `service_role` n'existe que côté serveur (Edge Functions), jamais dans l'app ni Git.

## Configuration iOS (étape manuelle sous Xcode, une seule fois)

`Config/Supabase.xcconfig` contient l'URL et la clé publishable du projet de dev. Pour qu'elles arrivent dans l'app :
1. Xcode > projet **Body X** > onglet **Info** > *Configurations* : choisir `Supabase` comme fichier de configuration (Debug et Release).
2. Cible **Body X** > onglet **Info** > ajouter deux clés personnalisées : `SupabaseURL` = `$(SUPABASE_URL)` et `SupabasePublishableKey` = `$(SUPABASE_PUBLISHABLE_KEY)`.

Sans cela, l'app reste 100 % locale (aucun compte proposé). Pour la production, utiliser un autre `.xcconfig` avec le projet de prod.
