# Journal des modifications

Format inspiré de [Keep a Changelog](https://keepachangelog.com/fr/1.1.0/).
Le projet suit le [versionnage sémantique](https://semver.org/lang/fr/).

## [1.1.0] - 2026-12-25

### Ajouté
- **Mode hors ligne** (facultatif, désactivé par défaut) : télécharge les musiques dans `Music/NaviPlayer`, en fichiers d'origine, sans chiffrement ni dossier caché, visibles dans le gestionnaire de fichiers. À chaque démarrage, l'application vérifie que tous les fichiers sont présents et télécharge les manquants.
  - Téléchargement en Wi‑Fi uniquement (interrupteur, activé par défaut).
  - Estimation du nombre de morceaux et de la taille avant activation.
  - Arrêt propre si le stockage est plein, si le Wi‑Fi disparaît ou si le serveur ne répond plus.
  - Les fichiers des morceaux retirés du serveur sont supprimés après une synchronisation.
  - Bouton « Supprimer les fichiers locaux ».
  - Les morceaux téléchargés sont lus depuis le fichier local, sinon en streaming.
- **Deux adresses de serveur** (locale et publique) avec un seul identifiant et un seul mot de passe. L'adresse locale est testée en premier (uniquement sur un réseau local), puis la publique. Le choix se refait à chaque changement de réseau et avant chaque reprise de lecture ; la dernière adresse qui a répondu est mémorisée. Une adresse unique déjà enregistrée est migrée automatiquement.
- **Appui long** sur un morceau (dans un album), un album ou un artiste : « Lire ensuite » ou « Ajouter à la file ».
- Bouton **« Mélanger »** dans la file d'attente : mélange les titres à venir, le titre en cours continue.
- Diagnostic automatique des coupures de lecture : le journal indique si le serveur répond et ce que renvoie le flux.

### Modifié
- Reprise automatique après une coupure : reprend au bon titre et à la bonne position, jusqu'à 30 tentatives (environ 15 minutes) ; la pause arrête les tentatives et « Lecture » relance après un abandon.
- La bibliothèque est reconnue par son contenu et non par son adresse : passer de l'adresse locale à l'adresse publique conserve la bibliothèque, les pochettes et les fichiers hors ligne.
- Base locale en version 2 (format et taille des fichiers, suivi des téléchargements), avec migration automatique.
- Écran Réglages réorganisé (adresses, hors ligne, lecture aléatoire, historique, diagnostic).

### Corrigé
- Changer d'adresse de serveur supprimait la bibliothèque locale et les fichiers hors ligne.
- Après une coupure, la reprise automatique repartait du début de la file au lieu du titre interrompu.

### Notes de mise à jour
- Au premier lancement, la base est migrée sans rien perdre. Relancez une synchronisation depuis les Réglages pour récupérer le format et la taille des fichiers (nécessaires à l'estimation du mode hors ligne).
- Le mode hors ligne demande Android 11 ou plus et l'autorisation « Accès à tous les fichiers ».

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
