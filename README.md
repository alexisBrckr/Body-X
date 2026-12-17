# Body X

Application iOS (SwiftUI, iPhone et iPad) de journal personnel et confidentiel. Elle est **entièrement locale** : aucun compte, aucune connexion Internet requise, aucune donnée envoyée à un serveur.

## Fonctionnalités

- Journal de rencontres : personnes (prénom, âge, genre, photo ou emoji), plusieurs rencontres par personne, dates, lieux, catégories cumulables (Bodycount, Prelicount, Kisscount), contexte, évaluation, notes, green et red flags.
- Carte des rencontres (MapKit) et statistiques (personnes uniques, graphiques, filtres).
- Sécurité : stockage chiffré AES-GCM, clé dans le Keychain (`ThisDeviceOnly`), Face ID / Touch ID, code PIN, verrouillage automatique, mode discret, masquage de l'aperçu multitâche.
- Sauvegarde et restauration par fichier, français et anglais.

## Architecture

| Dossier | Rôle |
|---|---|
| `App/` | point d'entrée (`BodyXApp`) et écran principal avec verrouillage (`ContentView`) |
| `Models/` | `Encounter`, `Person`, `BodyXStoredData` (schéma v2) |
| `Services/` | `SecureStorage` (fichier `encounters.secure`, clé Keychain `com.bodyx.secure`), `DataMigrationManager`, `RateLimiter` |
| `ViewModels/` | `EncounterViewModel` (CRUD, statistiques) |
| `Views/` | Encounters, Map, Stats, Profile, Shared |

## Compatibilité des données

Le format de stockage (fichier, clé Keychain, schéma) n'a pas changé lors du retrait des comptes, de la synchronisation et du réseau social : un journal créé par une version précédente se relit tel quel. Ne jamais modifier le service/compte Keychain ni le nom du fichier sans migration.

## Historique

Les anciennes fonctionnalités (comptes Firebase, synchronisation chiffrée, réseau social, Cloud Functions, règles Firestore) restent consultables dans le tag Git `pre-local-cleanup` (commit `e319fae`). Elles seront reconstruites sur de nouvelles bases.
