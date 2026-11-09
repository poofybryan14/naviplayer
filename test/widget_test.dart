import 'package:flutter_test/flutter_test.dart';
import 'package:navidrome_player/services/local_db.dart';

void main() {
  group('normalize (recherche locale)', () {
    test('retire les accents et la casse', () {
      expect(normalize('Élève Œuvre'), 'eleve oeuvre');
      expect(normalize('Ça va ?'), 'ca va ?');
    });

    test('laisse les caractères non accentués intacts', () {
      expect(normalize('Daft Punk 2001'), 'daft punk 2001');
    });
  });
}
