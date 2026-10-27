# Backend social Body X

Ces fonctions sont le périmètre de confiance du système social. Elles utilisent Firebase Admin uniquement côté serveur.

Fonctions préparées :

- `searchSocialProfiles` : recherche privée, paginée et limitée par préfixe de pseudonyme.
- `sendFollowRequest` : validation, blocages, doublons, cooldown et limite horaire.
- `manageSocialBlock` : blocage/déblocage et révocation atomique des relations et demandes.
- `reportSocialProfile` : signalement privé avec limite quotidienne.
- `moderateReport` : traitement réservé aux comptes portant le custom claim `moderator: true`.
- `maintainFollowCooldown` : délai de 24 h après refus ou annulation.
- `maintainSocialCounters` : recalcul exact des compteurs depuis les relations acceptées.
- `deleteBodyXAccount` : suppression idempotente des données sociales, `privateSync`, pièces jointes chiffrées, puis Firebase Auth.

## Validation locale

```sh
npm install
npm run build
firebase emulators:start --only auth,firestore,storage,functions
```

## Déploiement

Le déploiement n'est pas automatique. Il nécessite un projet Firebase configuré, App Check activé pour l'application iOS et le forfait Blaze pour Cloud Functions/Cloud Storage. Après validation :

```sh
firebase deploy --only functions
firebase deploy --only firestore:rules,firestore:indexes,storage
```

La suppression de compte exige une authentification datant de moins de dix minutes. En cas d'erreur `recent-authentication-required`, l'utilisateur doit se reconnecter puis réessayer.

Les logs ne doivent contenir ni rencontre, ni statistique, ni motif de signalement. Les actions de modération nécessitent un custom claim attribué depuis un environnement administratif séparé.
