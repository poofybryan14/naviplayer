# Journal des modifications

Format inspiré de [Keep a Changelog](https://keepachangelog.com/fr/1.1.0/).
Le projet suit le [versionnage sémantique](https://semver.org/lang/fr/).

## [1.0.0] - 2026-11-10

Première version publique.

### Ajouté
- Connexion à un serveur Navidrome via l'API Subsonic, identifiants dans le stockage sécurisé d'Android.
- Bibliothèque locale SQLite (artistes, albums, morceaux) consultable hors connexion, avec recherche locale.
- Synchronisation manuelle uniquement, depuis les Réglages, avec progression et téléchargement optionnel des pochettes manquantes.
- Cache persistant des pochettes (une taille par pochette) et initiales de secours.
- Onglets Morceaux, Albums, Artistes, Recherche et Réglages.
- Lecture en arrière-plan avec notification, écran verrouillé, casque et Bluetooth ; mini-lecteur et lecteur plein écran.
- File d'attente interactive : glisser-déposer, suppression, « lire après le titre en cours », 20 derniers morceaux joués.
- Lecture aléatoire depuis l'onglet Morceaux et depuis la page d'un artiste, avec deux modes (aléatoire et attentive) et une taille de lot réglable.
- Historique d'écoute dans une base séparée (écoute comptée après 1 minute) et récapitulatif annuel avec navigation entre les années.
- Export de l'historique en JSON et en CSV.
- Reprise automatique après une erreur réseau et journal d'erreurs local dans les Réglages.

### Limites connues
- Android uniquement ; pas de lecture hors connexion ; pas d'import de l'historique.
