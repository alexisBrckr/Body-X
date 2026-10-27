# Body X

Body X est une application iOS SwiftUI de journal personnel. Les données privées restent disponibles hors ligne dans un stockage local chiffré. Une synchronisation Firebase chiffrée de bout en bout peut être activée volontairement pour retrouver le même journal sur plusieurs appareils connectés au même compte.

## Fonctionnalités actuelles

- Onboarding avec création de compte, connexion ou utilisation locale sans compte.
- Authentification Firebase par e-mail et Google.
- Journal de rencontres : ajout, modification, suppression, personnes associées, photos, notes, catégories, carte et statistiques.
- Stockage local chiffré, migration des anciennes données et sauvegardes de récupération.
- Synchronisation chiffrée des personnes et rencontres entre appareils.
- Clé partagée automatiquement par le Trousseau iCloud ; code de récupération facultatif.
- Pseudonyme public unique, profil social, demandes d’abonnement, blocage et signalement.
- Statistiques partagées uniquement selon les choix explicites de confidentialité.
- Suppression de compte orchestrée par une Cloud Function.

Avec la configuration Firebase Spark actuelle, les photos restent locales à chaque appareil. L’adaptateur de pièces jointes chiffrées existe et est testé, mais son activation en production nécessite Firebase Storage et donc le forfait Blaze. Il n’existe pas de système générique pour des fichiers arbitraires.

## Confidentialité et synchronisation

Le journal local est chiffré avant écriture sur l’appareil. La synchronisation :

- utilise une clé aléatoire de 256 bits ;
- chiffre chaque enregistrement avant Firebase ;
- utilise des identifiants distants opaques dérivés par HMAC ;
- conserve et partage la clé entre les appareils du même compte Apple grâce au Trousseau iCloud ;
- propose un code de récupération PBKDF2-HMAC-SHA256 facultatif ;
- isole les données par UID Firebase ;
- refuse de mélanger automatiquement les journaux lors d’un changement de compte ;
- utilise des révisions transactionnelles et arrête la synchronisation en cas de conflit concurrent.

Le code de récupération n’est ni stocké en clair dans Firebase, ni journalisé. Le Trousseau iCloud permet normalement au second appareil de récupérer automatiquement la clé lorsque les deux appareils utilisent le même compte Apple.

La synchronisation est déclenchée à la connexion, au lancement lorsqu’elle est déjà activée, après une modification locale, manuellement, puis périodiquement. Une panne réseau affiche « Hors ligne » et déclenche des tentatives progressives. Les erreurs d’authentification et de permissions sont affichées séparément.

## Firebase

Le projet utilise :

- Firebase Authentication ;
- Cloud Firestore ;
- adaptateur Cloud Storage pour les photos chiffrées, désactivé dans la configuration Spark actuelle ;
- Cloud Functions dans la région `europe-west1` ;
- App Check : fournisseur de débogage en Debug et DeviceCheck en Release.

Les règles Firestore et Storage refusent les accès inter-comptes, les documents non conformes et les pièces jointes qui ne respectent pas le format chiffré attendu. Ne jamais ouvrir les règles publiquement pour contourner une erreur.

Le fichier `GoogleService-Info.plist` doit correspondre au Bundle Identifier `com.alexisbrucker.Body-X`.

## Développement local

Prérequis :

- Xcode avec le SDK iOS du projet ;
- Node.js 20 pour les Cloud Functions ;
- Java pour les émulateurs Firestore et Storage ;
- Firebase CLI.

La connexion aux émulateurs est désactivée par défaut. Pour une exécution Debug locale, ajouter à l’environnement du scheme :

```
BODYX_USE_FIREBASE_EMULATORS=1
BODYX_FIREBASE_EMULATOR_HOST=127.0.0.1
```

Ports par défaut : Auth `9099`, Firestore `8080`, Functions `5001`, Storage `9199`. Ils peuvent être remplacés avec `BODYX_AUTH_EMULATOR_PORT`, `BODYX_FIRESTORE_EMULATOR_PORT`, `BODYX_FUNCTIONS_EMULATOR_PORT` et `BODYX_STORAGE_EMULATOR_PORT`.

## Tests

Dans Xcode :

- scheme `Body X` : tests unitaires et scénario local de synchronisation à deux appareils ;
- scheme `Body XUITests` : onboarding, inscription, connexion, pseudonyme et accès social ;
- le test UI Firebase complet nécessite Emulator Suite et `BODYX_RUN_FIREBASE_UI_TESTS=1`.

Depuis le dossier du projet :

```sh
cd FirebaseRulesTests
npm test
npm run test:integration
```

`npm test` valide les règles Firestore et Storage. `npm run test:integration` compile les Cloud Functions et vérifie le parcours abonnement, statistiques partagées, révocation et refus d’un appel non authentifié.

Aucune commande de test ne déploie Firebase. Un déploiement des règles, index, Storage ou Functions doit rester une action explicite et autorisée.

## Test manuel iPhone et iPad

1. Installer la même version de Body X sur les deux appareils.
2. Connecter les deux appareils au même compte Firebase.
3. Vérifier que le Trousseau iCloud est activé avec le même compte Apple sur les deux appareils.
4. Sur le premier appareil, activer la synchronisation ; le code de récupération affiché est facultatif.
5. Sur le second, ouvrir le même compte Firebase et vérifier la récupération automatique des données existantes. Les photos ne sont pas transférées avec le forfait Spark.
6. Ajouter une fiche sur l’iPhone, puis vérifier son apparition sur l’iPad.
7. Modifier la fiche sur l’iPad, puis vérifier l’iPhone. La photo propre à chaque appareil doit rester inchangée.
8. Supprimer la fiche sur un appareil, puis vérifier sa disparition sur l’autre.
9. Fermer et rouvrir les deux applications pour confirmer la persistance.
10. Couper le réseau, faire une modification, rétablir le réseau et vérifier la reconnexion sans doublon ni perte.
