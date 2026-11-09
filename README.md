# NaviPlayer

Client Android **non officiel** pour [Navidrome](https://www.navidrome.org/), basé sur l'API Subsonic.
Conçu pour être épuré, rapide et sobre en batterie et en données : **aucun téléchargement automatique**,
une bibliothèque consultable hors connexion, et un historique d'écoute qui reste sur votre téléphone.

> NaviPlayer n'est ni affilié à, ni soutenu par le projet Navidrome. « Navidrome » est le nom de ce projet.

<!--
Captures d'écran : ajoutez vos images dans docs/screenshots/ puis décommentez.

| Morceaux | Lecteur | File d'attente | Récapitulatif |
|---|---|---|---|
| ![](docs/screenshots/morceaux.png) | ![](docs/screenshots/lecteur.png) | ![](docs/screenshots/file.png) | ![](docs/screenshots/recap.png) |
-->

## Fonctionnalités

**Bibliothèque**
- Connexion à votre serveur Navidrome (API Subsonic 1.16.1). Les identifiants sont conservés dans le stockage sécurisé d'Android.
- Bibliothèque locale (SQLite) : artistes, albums et morceaux consultables **hors connexion**, recherche locale insensible aux accents et à la casse.
- Onglets : **Morceaux**, **Albums**, **Artistes**, **Recherche**, **Réglages**.
- Pochettes mises en cache durablement (un fichier par pochette). Initiales affichées si l'image n'existe pas.

**Synchronisation sous contrôle**
- Aucune requête automatique au démarrage ni en arrière-plan.
- La base locale et les pochettes ne se mettent à jour que lorsque vous touchez **« Actualiser la base de données locale »** dans les Réglages (avec progression et message de fin).

**Lecture**
- Lecture en arrière-plan avec notification, écran verrouillé, casque et Bluetooth.
- Mini-lecteur, lecteur plein écran, barre de progression, aléatoire et répétition.
- Artiste et album cliquables depuis le lecteur.
- File d'attente interactive : glisser-déposer, suppression, « lire après le titre en cours », et les 20 derniers morceaux joués au-dessus du titre en cours.
- Reprise automatique après une coupure réseau, tampon de lecture réglé pour limiter les réveils de la radio.

**Lecture aléatoire**
- Bouton dans l'onglet Morceaux et sur la page de chaque artiste.
- Deux modes exclusifs, au choix dans les Réglages :
  - **Aléatoire** : tirage au hasard dans toute la bibliothèque.
  - **Attentive** : privilégie les morceaux que vous avez le moins écoutés, d'après votre historique.
- Taille des lots réglable (5 à 500 titres). Un titre n'est jamais rejoué pendant une même session.

**Historique et récapitulatif**
- Une écoute est comptée après **1 minute** de lecture effective (ou presque tout le morceau s'il est plus court).
- Base d'historique séparée de la bibliothèque : elle n'est jamais effacée par une synchronisation.
- **Récapitulatif annuel** façon « Wrapped » : temps d'écoute estimé, artiste, morceaux et albums de l'année, habitudes (mois, heure et jour favoris, jour record), avec navigation entre les années.
- **Export** de l'historique en JSON (sauvegarde complète) ou CSV (tableur).

## Installation

### Depuis un APK

1. Téléchargez l'APK depuis la page [Releases](../../releases) (`arm64-v8a` convient à la grande majorité des téléphones récents).
2. Autorisez l'installation depuis cette source si Android le demande.
3. Ouvrez l'application, puis allez dans **Réglages** :
   - saisissez l'URL de votre serveur, votre nom d'utilisateur et votre mot de passe, puis **Tester et enregistrer** ;
   - touchez **Actualiser la base de données locale** pour la première synchronisation.

### Depuis les sources

Prérequis : [Flutter](https://docs.flutter.dev/get-started/install) (canal stable), le SDK Android, un appareil Android (minSdk 23).

```bash
git clone https://github.com/<poofybryan14>/<navi_player>.git
cd <navi_player>
flutter pub get
flutter run
```

APK de release :

```bash
flutter build apk --release --split-per-abi
```

La signature de release est facultative pour compiler : sans fichier `android/key.properties`,
la build de release est signée avec la clé de débogage. Pour publier votre propre APK, créez un
keystore et un `android/key.properties` (ces fichiers sont ignorés par Git, ne les publiez jamais).

## Confidentialité

- L'application ne communique **qu'avec votre serveur Navidrome**. Aucun traceur, aucune statistique d'usage.
- L'historique d'écoute est stocké uniquement sur le téléphone. L'export se fait à votre initiative, via le menu de partage d'Android.
- Le manifeste autorise le trafic HTTP non chiffré pour les serveurs du réseau local. Utilisez HTTPS pour tout serveur accessible depuis Internet.

## Limites connues (version 1.0.0)

- Android uniquement, testée sur Samsung Galaxy S24 FE.
- Pas de lecture hors connexion : la bibliothèque se consulte hors ligne, mais l'audio est lu en streaming.
- Pas d'import de l'historique (l'export JSON est prévu pour cela). L'historique ne survit pas à une désinstallation.
- Le temps d'écoute du récapitulatif est une estimation : chaque écoute compte pour la durée complète du morceau.
- Un morceau passé avant le seuil d'écoute n'est pas compté, il peut donc revenir en mode « Attentive ».

## Organisation du code

```
lib/
├── main.dart              démarrage, gestion des erreurs
├── models/                artistes, albums, morceaux
├── services/
│   ├── subsonic_api.dart      client API Subsonic
│   ├── local_db.dart          bibliothèque locale (SQLite)
│   ├── library_repository.dart lecture locale et synchronisation
│   ├── history_db.dart        historique d'écoute et statistiques
│   ├── history_export.dart    export JSON / CSV
│   ├── cover_cache.dart       cache persistant des pochettes
│   ├── audio_handler.dart     lecture en arrière-plan, file, audit des écoutes
│   ├── settings_service.dart  identifiants (stockage sécurisé)
│   └── crash_log.dart         journal d'erreurs local
├── state/app_state.dart   état global
├── screens/               écrans (onglets, lecteur, file, récapitulatif...)
└── widgets/               composants réutilisables
```

Principaux paquets : `just_audio`, `audio_service`, `sqflite`, `dio`, `provider`,
`flutter_secure_storage`, `share_plus`, `path_provider`, `permission_handler`.

## Licence

Distribué sous licence MIT. Voir le fichier [LICENSE](LICENSE).
