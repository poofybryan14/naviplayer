class Artist {
  final String id;
  final String name;
  final int albumCount;
  final String? coverArt;

  Artist({required this.id, required this.name, this.albumCount = 0, this.coverArt});

  factory Artist.fromJson(Map<String, dynamic> j) => Artist(
    id: j['id'].toString(),
    name: j['name'] ?? 'Inconnu',
    albumCount: (j['albumCount'] as num?)?.toInt() ?? 0,
    coverArt: j['coverArt']?.toString(),
  );
}

class Album {
  final String id;
  final String name;
  final String artist;
  final String? artistId;
  final String? coverArt;
  final int songCount;
  final int? year;

  Album({
    required this.id,
    required this.name,
    required this.artist,
    this.artistId,
    this.coverArt,
    this.songCount = 0,
    this.year,
  });

  factory Album.fromJson(Map<String, dynamic> j) => Album(
    id: j['id'].toString(),
    name: j['name'] ?? j['title'] ?? 'Sans titre',
    artist: j['artist'] ?? 'Inconnu',
    artistId: j['artistId']?.toString(),
    coverArt: j['coverArt']?.toString(),
    songCount: (j['songCount'] as num?)?.toInt() ?? 0,
    year: (j['year'] as num?)?.toInt(),
  );
}

class Song {
  final String id;
  final String title;
  final String artist;
  final String album;
  final String? albumId;
  final String? artistId;
  final String? coverArt;
  final int duration; // secondes
  final int? track;
  final int? disc;
  final String? suffix; // format du fichier d'origine (mp3, flac...)
  final int? size; // taille du fichier en octets

  Song({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    this.albumId,
    this.artistId,
    this.coverArt,
    this.duration = 0,
    this.track,
    this.disc,
    this.suffix,
    this.size,
  });

  factory Song.fromJson(Map<String, dynamic> j) => Song(
    id: j['id'].toString(),
    title: j['title'] ?? 'Sans titre',
    artist: j['artist'] ?? 'Inconnu',
    album: j['album'] ?? '',
    albumId: j['albumId']?.toString(),
    artistId: j['artistId']?.toString(),
    coverArt: j['coverArt']?.toString(),
    duration: (j['duration'] as num?)?.toInt() ?? 0,
    track: (j['track'] as num?)?.toInt(),
    disc: (j['discNumber'] as num?)?.toInt(),
    suffix: j['suffix']?.toString(),
    size: (j['size'] as num?)?.toInt(),
  );
}

class SearchResult {
  final List<Artist> artists;
  final List<Album> albums;
  final List<Song> songs;
  SearchResult(this.artists, this.albums, this.songs);
}