## NaviPlayer 1.0.0

Première version publique : un client Android non officiel pour Navidrome, sobre en batterie et en données.

### Points forts
- Bibliothèque locale consultable hors connexion, mise à jour **uniquement à votre demande** (aucun téléchargement automatique).
- Lecture en arrière-plan, file d'attente interactive (glisser-déposer, 20 derniers titres joués).
- Lecture aléatoire par lots, en mode **aléatoire** ou **attentive** (privilégie les morceaux les moins écoutés), depuis l'onglet Morceaux ou la page d'un artiste.
- Historique d'écoute local, récapitulatif annuel façon « Wrapped », export JSON et CSV.

### Installation
1. Téléchargez `naviplayer-v1.0.0-arm64-v8a.apk` ci-dessous (convient à la grande majorité des téléphones récents).
2. Autorisez l'installation depuis cette source si Android le demande.
3. Dans **Réglages**, saisissez l'URL de votre serveur, votre identifiant et votre mot de passe, puis touchez **Actualiser la base de données locale**.

### Vérification de l'APK
SHA-256 : `À REMPLACER PAR LE RÉSULTAT DE Get-FileHash`

### Limites connues
- Android uniquement, testée sur Samsung Galaxy S24 FE.
- Pas de lecture hors connexion (la bibliothèque, elle, se consulte hors ligne).
- Pas d'import de l'historique ; il ne survit pas à une désinstallation (pensez à l'exporter).

Voir le [CHANGELOG](CHANGELOG.md) pour le détail.
