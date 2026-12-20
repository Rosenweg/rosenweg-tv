// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:rosenweg_basis/rosenweg_basis.dart';

import 'einstellungen.dart';
import 'steuerung.dart';
import 'tv_api.dart';
import 'wiedergabe.dart';

/// Antwortet wie die Haupt-API, mit erfundenen Daten (keine echten Personen,
/// keine echten Sender). Fuer Tests, Bildschirmfotos und Entwicklung ohne
/// Server (--dart-define=RW_ATTRAPPE=1).
class Attrappe implements Transport {
  /// Alle Anfragen in der Reihenfolge (fuer Tests).
  final anfragen = <({String methode, String pfad, Object? koerper})>[];

  /// Naechste Antwort fuer einen Pfad erzwingen (Tests):
  /// `erzwungen['GET /api/tv/jetzt'] = (status: 503, json: null);`
  final erzwungen = <String, ApiAntwort>{};

  final _ich = <String, dynamic>{
    'id': 7,
    'username': 'erika.muster',
    'name': 'Erika Muster',
    'email': 'erika.muster@example.org',
    'role': 'user',
    'groups': ['stweg3-eigentuemer'],
    'permissions': {'dashboard': 'read'},
  };

  static const _kanaele = [
    ('Testsender Eins HD', 'Schweiz', 'testeins'),
    ('Testsender Zwei HD', 'Schweiz', 'testzwei'),
    ('Testsender Drei', 'Schweiz', 'testdrei'),
    ('Beispiel Nachrichten', 'Nachrichten', 'bspnews'),
    ('Beispiel Welt', 'Nachrichten', 'bspwelt'),
    ('Kinderkanal Muster', 'Kinder', 'kindermuster'),
    ('Trickfilm Test', 'Kinder', 'trickfilm'),
    ('Dokukanal Beispiel', 'Dokumentation', 'doku'),
    ('Sportkanal Test 1', 'Sport', 'sport1'),
    ('Sportkanal Test 2', 'Sport', 'sport2'),
    ('Radio Testwelle', 'Radio', 'radiotest'),
  ];

  // Zeiten relativ zu jetzt: ein fester Ablauf liefe irgendwann ab (Vorfuehrung und Tests).
  late final _tokens = <Map<String, dynamic>>[
    {
      'id': 1,
      'token': 'abcdefghijklmnopqrstuvwx',
      'label': 'Tablet Ferien',
      'created_at': _vonJetzt(const Duration(days: -10)),
      'expires_at': _vonJetzt(const Duration(days: 20)),
      'last_used_at': _vonJetzt(const Duration(days: -2, hours: -12)),
      'revoked': false,
    },
  ];

  String _vonJetzt(Duration d) => jetzt().add(d).toUtc().toIso8601String();
  var _naechsteId = 2;

  /// Jetzt als Bezugspunkt fuer das Programm.
  DateTime Function() jetzt = DateTime.now;

  List<Map<String, dynamic>> _sender() => [
        for (var i = 0; i < _kanaele.length; i++)
          {
            'id': 'e9-32-e6-${(0x30 + i).toRadixString(16)}',
            'name': _kanaele[i].$1,
            'logo': '',
            'group': _kanaele[i].$2,
            'hevc': true,
            'h264': i.isEven,
            'tvg': _kanaele[i].$3,
            'udpxy_url': 'http://192.0.2.24:4022/udp/233.50.230.${50 + i}:5000',
          },
      ];

  static const _titel = [
    ('Morgenmagazin', 'Nachrichten und Wetter'),
    ('Die Beispielreportage', 'Unterwegs im Nachbardorf'),
    ('Krimi am Abend', 'Folge 4: Der leere Briefkasten'),
    ('Wetter und Regionales', ''),
    ('Dokumentarfilm: Berge im Winter', 'Eine Reise ohne Gepäck'),
    ('Spätausgabe', ''),
  ];

  Map<String, dynamic> _sendung(DateTime start, int minuten, int n, {bool beschreibung = false}) => {
        'start': start.toUtc().toIso8601String(),
        'ende': start.add(Duration(minutes: minuten)).toUtc().toIso8601String(),
        'titel': _titel[n % _titel.length].$1,
        if (_titel[n % _titel.length].$2.isNotEmpty) 'untertitel': _titel[n % _titel.length].$2,
        if (beschreibung) 'beschreibung': 'Erfundene Beschreibung zur Sendung «${_titel[n % _titel.length].$1}». Sie dient nur der Vorführung der App.',
      };

  @override
  Future<ApiAntwort> senden(String methode, String pfad, {Object? koerper}) async {
    anfragen.add((methode: methode, pfad: pfad, koerper: koerper));
    final weg = pfad.split('?').first;
    final z = erzwungen.remove('$methode $pfad') ?? erzwungen.remove('$methode $weg');
    if (z != null) return z;
    final jetzt = this.jetzt();
    switch ('$methode $weg') {
      case 'GET /api/auth/me':
        return (status: 200, json: {'user': _ich});
      case 'GET /api/tv/channels':
        return (status: 200, json: _sender());
      case 'GET /api/tv/jetzt':
        final raster = DateTime(jetzt.year, jetzt.month, jetzt.day, jetzt.hour, jetzt.minute >= 30 ? 30 : 0);
        return (
          status: 200,
          json: {
            'erzeugt': jetzt.toUtc().toIso8601String(),
            'sender': {
              for (var i = 0; i < _kanaele.length; i++)
                if (_kanaele[i].$2 != 'Radio')
                  _kanaele[i].$3: {
                    'jetzt': _sendung(raster.subtract(Duration(minutes: 10 + i * 3)), 60, i),
                    'danach': _sendung(raster.subtract(Duration(minutes: 10 + i * 3)).add(const Duration(minutes: 60)), 45, i + 1),
                  },
            },
          }
        );
      case 'GET /api/tv/epg':
        final kanal = Uri.parse('http://x$pfad').queryParameters['kanal'] ?? '';
        if (!_kanaele.any((k) => k.$3 == kanal)) return (status: 404, json: {'error': 'Sender nicht im Programm'});
        final start = DateTime(jetzt.year, jetzt.month, jetzt.day, jetzt.hour).subtract(const Duration(minutes: 30));
        return (
          status: 200,
          json: {
            'kanal': kanal,
            'sendungen': [
              for (var i = 0; i < 40; i++) _sendung(start.add(Duration(minutes: 55 * i)), 55, i, beschreibung: i.isEven),
            ],
          }
        );
      case 'GET /api/tv/extern/tokens':
        return (status: 200, json: {'tokens': _tokens, 'base': streamerBasis});
      case 'POST /api/tv/extern/token':
        final label = koerper is Map ? '${koerper['label'] ?? 'Ferien'}' : 'Ferien';
        _tokens.insert(0, {
          'id': _naechsteId++,
          'token': 'neu${_naechsteId}abcdefghijklmnopqr',
          'label': label,
          'created_at': jetzt.toUtc().toIso8601String(),
          'expires_at': jetzt.add(const Duration(days: 30)).toUtc().toIso8601String(),
          'last_used_at': null,
          'revoked': false,
        });
        return (status: 200, json: {'ok': true});
    }
    if (methode == 'GET' && weg.startsWith('/api/tv/stream-url/')) {
      return (status: 200, json: {'url': '/tv-stream/${weg.split('/').last}?token=attrappe', 'expires_in': 3600});
    }
    final verlaengern = RegExp(r'^/api/tv/extern/token/(\d+)/extend$').firstMatch(weg);
    if (methode == 'POST' && verlaengern != null) return (status: 200, json: {'ok': true});
    final loeschen = RegExp(r'^/api/tv/extern/token/(\d+)$').firstMatch(weg);
    if (methode == 'DELETE' && loeschen != null) {
      _tokens.removeWhere((t) => '${t['id']}' == loeschen.group(1));
      return (status: 200, json: {'ok': true});
    }
    return (status: 404, json: {'error': 'Nicht gefunden: $methode $pfad'});
  }
}

/// Abspieler ohne Netz: zeigt ein Testbild (Farbbalken) statt eines TV-Bilds und
/// meldet das erste Bild sofort. Das Verhalten laesst sich pro Adresse steuern.
class StandbildWiedergabe implements Wiedergabe {
  StandbildWiedergabe({this.verhalten});

  /// Pro Adresse: null = Bild kommt; sonst das Ereignis, das statt des Bildes kommt
  /// (z. B. `OhneBild()`, `WiedergabeFehler('x')`) oder [nichts] (schweigt).
  final WiedergabeEreignis? Function(String url)? verhalten;

  static const nichts = Unterbrochen();

  /// Alle geoeffneten Adressen in der Reihenfolge (fuer Tests).
  final geoeffnet = <String>[];
  int gestoppt = 0;
  bool stummGeschaltet = false;
  bool beendet_ = false;
  final _c = StreamController<WiedergabeEreignis>.broadcast();

  @override
  Stream<WiedergabeEreignis> get ereignisse => _c.stream;

  /// Ereignis von aussen einspielen (Test: Verbindung reisst ab).
  void melden(WiedergabeEreignis e) => _c.add(e);

  @override
  Future<void> oeffnen(String url) async {
    geoeffnet.add(url);
    final v = verhalten == null ? null : verhalten!(url);
    scheduleMicrotask(() {
      if (_c.isClosed) return;
      if (identical(v, nichts)) return;
      _c.add(v ?? const BildDa());
    });
  }

  @override
  Future<void> stoppen() async => gestoppt++;

  @override
  Future<void> stumm(bool stumm) async => stummGeschaltet = stumm;

  @override
  Widget bild() => const Testbild();

  @override
  Future<void> beenden() async {
    beendet_ = true;
    await _c.close();
  }
}

/// Farbbalken wie ein Fernseh-Testbild: Standbild fuer Tests und Bildschirmfotos.
class Testbild extends StatelessWidget {
  const Testbild({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox.expand(child: CustomPaint(painter: _Balken()));
}

class _Balken extends CustomPainter {
  const _Balken();

  @override
  void paint(Canvas canvas, Size size) {
    const farben = [Color(0xFFC0C0C0), Color(0xFFC0C000), Color(0xFF00C0C0), Color(0xFF00C000), Color(0xFFC000C0), Color(0xFFC00000), Color(0xFF0000C0)];
    final b = size.width / farben.length;
    for (var i = 0; i < farben.length; i++) {
      canvas.drawRect(Rect.fromLTWH(i * b, 0, b + 1, size.height * 0.72), Paint()..color = farben[i]);
      canvas.drawRect(Rect.fromLTWH(i * b, size.height * 0.72, b + 1, size.height * 0.28),
          Paint()..color = i.isEven ? const Color(0xFF101010) : const Color(0xFF303030));
    }
    final t = TextPainter(
      text: const TextSpan(text: 'TESTBILD', style: TextStyle(color: Colors.white, fontSize: 40, fontWeight: FontWeight.w700, letterSpacing: 8)),
      textDirection: TextDirection.ltr,
    )..layout();
    t.paint(canvas, Offset((size.width - t.width) / 2, size.height * 0.80));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Dienste mit Attrappe: Testbild statt TV, Einstellungen nur im Speicher, "im Haus".
TvDienste attrappenDienste(RosenwegSitzung sitzung, {bool imHaus = true, WiedergabeEreignis? Function(String url)? verhalten}) =>
    TvDienste(
      api: TvApi(sitzung.api),
      einstellungen: TvEinstellungen(AppSpeicher.imSpeicher()),
      wiedergabeBauen: () => StandbildWiedergabe(verhalten: verhalten),
      imHaus: () async => imHaus,
      udpxyDa: (_) async => imHaus,
    );
