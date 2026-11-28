// SPDX-License-Identifier: GPL-3.0-or-later

/// Ein Sender aus `GET /api/tv/channels`.
class Sender {
  const Sender({
    required this.id,
    required this.name,
    required this.gruppe,
    this.logo = '',
    this.tvg = '',
    this.udpxyUrl,
    this.hevc = true,
    this.h264 = false,
    this.nr = 0,
  });

  /// Kennung fuer den Streamer (`/api/tv/stream-url/<id>`).
  final String id;
  final String name;
  final String gruppe;
  final String logo;

  /// Schluessel im Programm (`/api/tv/jetzt`, `/api/tv/epg?kanal=`); leer = kein Programm.
  final String tvg;

  /// Direktweg im Haus (udpxy, HTTP-MPEG-TS); null, wenn die API ihn nicht liefert.
  final String? udpxyUrl;
  final bool hevc;

  /// Der Sender hat eine H.264-Quelle bei Init7 (sonst wandelt der Streamer um).
  final bool h264;

  /// Reihenfolge in der Liste (1 = erster).
  final int nr;

  /// Radio ohne Bild: dort ist "Ton ohne Bild" richtig und kein Fehler.
  bool get istRadio => RegExp(r'radio', caseSensitive: false).hasMatch(gruppe) || RegExp(r'^radio\b', caseSensitive: false).hasMatch(name);

  /// Eine Liste von der API. Ohne Namen oder Kennung faellt ein Eintrag weg.
  static List<Sender> liste(Object? json) {
    final aus = <Sender>[];
    if (json is! List) return aus;
    for (final e in json) {
      if (e is! Map) continue;
      final id = '${e['id'] ?? ''}';
      final name = '${e['name'] ?? ''}'.trim();
      if (id.isEmpty || name.isEmpty) continue;
      final u = e['udpxy_url'];
      aus.add(Sender(
        id: id,
        name: name,
        gruppe: '${e['group'] ?? ''}'.trim().isEmpty ? 'Weitere' : '${e['group']}'.trim(),
        logo: '${e['logo'] ?? ''}',
        tvg: '${e['tvg'] ?? ''}',
        udpxyUrl: u is String && u.startsWith('http') ? u : null,
        hevc: e['hevc'] != false,
        h264: e['h264'] == true,
        nr: aus.length + 1,
      ));
    }
    return aus;
  }
}

/// Eine Sendung im Programm.
class Sendung {
  const Sendung({required this.start, required this.ende, required this.titel, this.untertitel = '', this.beschreibung = ''});
  final DateTime start;
  final DateTime ende;
  final String titel;
  final String untertitel;
  final String beschreibung;

  static Sendung? aus(Object? j) {
    if (j is! Map) return null;
    final s = DateTime.tryParse('${j['start'] ?? ''}')?.toLocal();
    final e = DateTime.tryParse('${j['ende'] ?? ''}')?.toLocal();
    if (s == null || e == null) return null;
    return Sendung(
      start: s,
      ende: e,
      titel: '${j['titel'] ?? ''}',
      untertitel: '${j['untertitel'] ?? ''}',
      beschreibung: '${j['beschreibung'] ?? ''}',
    );
  }

  bool laeuft(DateTime jetzt) => !jetzt.isBefore(start) && jetzt.isBefore(ende);

  /// 0 bis 1: wie weit die Sendung ist.
  double fortschritt(DateTime jetzt) {
    final gesamt = ende.difference(start).inSeconds;
    if (gesamt <= 0) return 0;
    return (jetzt.difference(start).inSeconds / gesamt).clamp(0.0, 1.0);
  }
}

/// Jetzt und Danach eines Senders.
class JetztDanach {
  const JetztDanach({this.jetzt, this.danach});
  final Sendung? jetzt;
  final Sendung? danach;

  /// `sender` aus `GET /api/tv/jetzt`: `{ "<tvg>": {jetzt, danach} }`.
  static Map<String, JetztDanach> alle(Object? json) {
    final aus = <String, JetztDanach>{};
    if (json is! Map) return aus;
    json.forEach((k, v) {
      if (v is Map) aus['$k'] = JetztDanach(jetzt: Sendung.aus(v['jetzt']), danach: Sendung.aus(v['danach']));
    });
    return aus;
  }
}

/// Ein Ferien-Zugang (`/api/tv/extern/tokens`).
class FerienZugang {
  const FerienZugang({
    required this.id,
    required this.token,
    required this.bezeichnung,
    required this.erstellt,
    required this.laeuftAb,
    this.zuletzt,
    this.gesperrt = false,
  });
  final int id;
  final String token;
  final String bezeichnung;
  final DateTime? erstellt;
  final DateTime? laeuftAb;
  final DateTime? zuletzt;
  final bool gesperrt;

  bool abgelaufen(DateTime jetzt) => gesperrt || (laeuftAb != null && laeuftAb!.isBefore(jetzt));

  static List<FerienZugang> liste(Object? json) {
    final l = json is Map ? json['tokens'] : null;
    return [
      for (final e in l is List ? l : const [])
        if (e is Map && e['id'] is num && '${e['token'] ?? ''}'.isNotEmpty)
          FerienZugang(
            id: (e['id'] as num).toInt(),
            token: '${e['token']}',
            bezeichnung: '${e['label'] ?? ''}'.trim().isEmpty ? 'Ferien' : '${e['label']}',
            erstellt: DateTime.tryParse('${e['created_at'] ?? ''}')?.toLocal(),
            laeuftAb: DateTime.tryParse('${e['expires_at'] ?? ''}')?.toLocal(),
            zuletzt: DateTime.tryParse('${e['last_used_at'] ?? ''}')?.toLocal(),
            gesperrt: e['revoked'] == true,
          ),
    ];
  }
}
