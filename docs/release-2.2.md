# Body X 2.2 (build 8) — brouillon de soumission

> Brouillon préparé le 30/12/2026. À relire et valider par Alexis avant toute saisie dans App Store Connect.
> Les réponses aux questionnaires d'Apple changent parfois : vérifier chaque libellé dans le formulaire.

## 1. Notes de version (« Nouveautés », 4000 caractères max)

**Français**

Nouveau dans Body X 2.2 :
- Partage choisi ami par ami : pour chaque abonné, tu décides des statistiques visibles et de ta carte. Rien n'est partagé par défaut. Un réglage « Même réglage pour tous » applique d'un coup la même chose à tous tes abonnés.
- Carte partagée : un ami peut voir ta carte interactive entière (si tu l'as décidé).
- Profil plus social : bio, fiche ami, carte d'un ami en plein écran.
- Photo de profil recadrable (zoom et déplacement).
- Carte : choisis ce que montrent les épingles (photos, initiales ou emoji du type).
- Changer de compte sur un même appareil : sauvegarde puis effacement du journal local, sans rien supprimer sur le serveur.
- Thème clair retravaillé, nouveau logo dans la liste et l'écran de connexion.
- Corrections et fiabilité accrue de la relecture des anciens journaux.

**English**

What's new in Body X 2.2:
- Share per friend: for each follower, choose which statistics and whether your map they can see. Nothing is shared by default. "Same setting for everyone" applies one setting to all your followers at once.
- Shared map: a friend can see your whole interactive map (if you choose to).
- A more social profile: bio, friend page, full-screen friend map.
- Crop your profile photo (zoom and move).
- Map: choose what pins show (photos, initials or type emoji).
- Switch account on the same device: back up, then erase the local journal, without deleting anything on the server.
- Reworked light theme, new logo in the list and sign-in screen.
- Fixes and a more reliable reading of older journals.

## 2. Politique de confidentialité

- Texte intégré à l'app mis à jour (Profil > Politique de confidentialité), daté du 30/12/2026 : section 4 renommée « Amis, statistiques et carte partagées » ; la carte partagée (position exacte des lieux, type, mois, ville, sans chiffrement de bout en bout) y est déclarée ; l'ancienne phrase « aucun lieu n'est jamais partagé » est supprimée car elle serait devenue fausse.
- **À faire par Alexis** : si la politique est aussi publiée sur une page web (l'URL demandée par App Store Connect), y reporter le même changement avant la soumission. Je n'ai pas trouvé de copie web dans le dépôt.

## 3. Confidentialité de l'app (« App Privacy » dans App Store Connect) — réponses proposées

Suivi (tracking) : **Non**. Aucune publicité, aucun SDK de suivi.

| Donnée | Collectée ? | Liée à l'identité ? | Finalité | Remarque |
|---|---|---|---|---|
| Adresse e-mail | Oui (si compte) | Oui | Fonctionnement de l'app | Apple, Google ou saisie |
| Identifiant utilisateur | Oui (si compte) | Oui | Fonctionnement de l'app | |
| Nom (nom affiché, pseudo) | Oui (si compte social) | Oui | Fonctionnement de l'app | visible par les personnes autorisées |
| Photos (photo de profil) | Oui (si ajoutée) | Oui | Fonctionnement de l'app | |
| Position précise | **Oui (nouveau)** | Oui | Fonctionnement de l'app | uniquement si la carte est partagée ; envoyée sans chiffrement de bout en bout |
| Autre contenu utilisateur (journal) | À confirmer | — | — | chiffré de bout en bout, illisible par nous : à vérifier dans le formulaire d'Apple si une déclaration est exigée |
| Statistiques partagées (agrégats) | Oui | Oui | Fonctionnement de l'app | choisies par l'utilisateur |

Point à ne pas oublier : si la version précédente déclarait « Position précise : non collectée », cette réponse doit passer à **oui**.

## 4. Classification d'âge

D'après nos notes, l'app est classée 4+ ; ce n'est pas cohérent avec son contenu (journal de rencontres intimes, contenu à caractère sexuel déclaré par l'utilisateur, section sociale avec profils et photos).

Proposition à valider par Alexis dans le questionnaire d'App Store Connect :
- Contenu sexuel ou nudité : répondre en fonction de ce que l'app permet réellement (texte et photos intimes privés, pas de contenu public diffusé). Ne pas répondre « Aucun ».
- Contenu généré par les utilisateurs / fonctions sociales : **oui** (profils, pseudos, photos, demandes d'abonnement).
- Résultat attendu : **18+** (à confirmer avec le calcul d'Apple). Une classification trop basse est un motif de rejet et de retrait.

## 5. Éléments de conformité déjà en place (à rappeler en notes pour le relecteur Apple)

- Connexion avec Apple proposée en plus de Google (règle 4.8).
- Suppression de compte dans l'app : Profil > Compte (règle 5.1.1(v)).
- Signaler et bloquer un profil, retirer un abonné (règle 1.2 contenu généré par les utilisateurs).
- Journal chiffré de bout en bout, clé dans le trousseau, Face ID / code PIN.
- Chiffrement : exemption déclarée (`ITSAppUsesNonExemptEncryption`).

**Notes pour le relecteur (App Review Information)** — à préparer : un compte de démonstration, sans vraies données intimes. Aucun compte n'est créé sans l'accord d'Alexis.

## 6. Liste de contrôle avant envoi

- [ ] Alexis a testé l'app sur iPhone et iPad (carte d'un ami, thème clair, recadrage photo, changement de compte).
- [ ] Tests unitaires passés dans Xcode (⌘U) : les 2 tests de notes en échec étaient liés à une relecture trop stricte des anciennes rencontres, corrigée.
- [ ] Mise à jour de la 2.1 testée avec un vrai journal existant (sauvegarde faite avant).
- [ ] Au moins 3 Go libres sur le Mac (l'archive échoue sinon).
- [ ] Politique de confidentialité web mise à jour si elle existe.
- [ ] Réponses « Confidentialité de l'app » et classification d'âge saisies et relues par Alexis.
- [ ] Archive (Product > Archive), envoi à App Store Connect, puis TestFlight avant la soumission à la revue.
- [ ] Fusion de la branche dans `main` après validation.
