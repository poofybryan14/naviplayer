## NaviPlayer 1.1.0

### Nouveautés
- **Mode hors ligne** (facultatif) : les musiques sont téléchargées dans `Music/NaviPlayer`, en fichiers d'origine, sans chiffrement, visibles dans votre gestionnaire de fichiers. L'application vérifie les fichiers à chaque démarrage et télécharge les manquants. Wi‑Fi uniquement par défaut, bouton « Supprimer les fichiers locaux ».
- **Adresse locale et adresse publique** avec un seul identifiant : la locale est testée en premier, puis la publique. Le choix se refait quand le réseau change.
- **Appui long** sur un morceau, un album ou un artiste : « Lire ensuite » ou « Ajouter à la file ».
- **Bouton « Mélanger »** dans la file d'attente.
- Reprise de lecture plus robuste après une coupure (même titre, même position) et diagnostic automatique de la cause.

### Correctifs
- Changer d'adresse de serveur ne supprime plus la bibliothèque ni les fichiers hors ligne.
- La reprise après coupure ne repart plus du début de la file.

### Mise à jour depuis la 1.0.0
L'installation se fait par-dessus la version précédente : vos réglages et votre historique sont conservés. Au premier lancement, relancez une synchronisation depuis les Réglages pour que le mode hors ligne connaisse la taille des fichiers.

### Installation
1. Téléchargez `naviplayer-v1.1.0-arm64-v8a.apk` ci-dessous.
2. Autorisez l'installation depuis cette source si Android le demande.

### Vérification de l'APK
SHA-256 : `À REMPLACER PAR LE RÉSULTAT DE Get-FileHash`

### Limites connues
- Android uniquement, testée sur Samsung Galaxy S24 FE.
- Le mode hors ligne demande Android 11 ou plus et l'autorisation « Accès à tous les fichiers ».
- Pas d'import de l'historique ; il ne survit pas à une désinstallation (pensez à l'exporter).

Voir le [CHANGELOG](CHANGELOG.md) pour le détail.
