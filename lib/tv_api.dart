// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:rosenweg_basis/rosenweg_basis.dart';

import 'daten.dart';

/// Gemeinsame Adresse von Streamer und Ferien-Zugaengen (ISP-Seite, oeffentlich).
const streamerBasis = 'https://isp.rosenweg4303.ch';

/// Alle Aufrufe der App gegen die Haupt-API: dieselben Endpunkte wie tv.html,
/// dazu das Programm als JSON (/api/tv/jetzt, /api/tv/epg).
class TvApi {
  TvApi(this.api, {this.apiBasis = 'https://www.rosenweg4303.ch'});
  final RosenwegApi api;

  /// Fuer die Adresse der offenen Playlist (Smart-TV, VLC).
  final String apiBasis;

  Future<List<Sender>> sender() async => Sender.liste(await api.get('/api/tv/channels'));

  /// Jetzt und Danach aller Sender, Schluessel = [Sender.tvg].
  Future<Map<String, JetztDanach>> jetzt() async {
    final j = await api.objekt('/api/tv/jetzt');
    return JetztDanach.alle(j['sender']);
  }

  /// Programm eines Senders; Standard der API: ab jetzt 24 Stunden.
  Future<List<Sendung>> programm(String tvg, {DateTime? von, DateTime? bis}) async {
    final q = <String, String>{
      'kanal': tvg,
      if (von != null) 'von': von.toUtc().toIso8601String(),
      if (bis != null) 'bis': bis.toUtc().toIso8601String(),
    };
    final j = await api.objekt('/api/tv/epg?${Uri(queryParameters: q).query}');
    final l = j['sendungen'];
    return [
      for (final e in l is List ? l : const [])
        if (Sendung.aus(e) != null) Sendung.aus(e)!,
    ];
  }

  /// Adresse des Streamers mit Stream-Token (gilt kurz, fuer jeden Aufbau neu holen).
  /// Die API liefert einen Pfad (`/tv-stream/<id>?token=`); er gehoert auf die ISP-Seite.
  Future<String> streamUrl(String kanalId, {bool hevc = false}) async {
    final j = await api.objekt('/api/tv/stream-url/${Uri.encodeComponent(kanalId)}');
    return streamAdresse('${j['url'] ?? ''}', hevc: hevc);
  }

  /// Offene Playlist (nur im Hausnetz abspielbar).
  String get playlistUrl => '$apiBasis/api/tv/playlist.m3u';

  // ── Ferien-Zugaenge (wie tv.html) ──

  Future<({List<FerienZugang> zugaenge, String basis})> ferienZugaenge() async {
    final j = await api.objekt('/api/tv/extern/tokens');
    final b = '${j['base'] ?? ''}';
    return (zugaenge: FerienZugang.liste(j), basis: b.isEmpty ? streamerBasis : b);
  }

  Future<void> ferienErstellen(String bezeichnung) async {
    await api.post('/api/tv/extern/token', {'label': bezeichnung.trim().isEmpty ? 'Ferien' : bezeichnung.trim()});
  }

  Future<void> ferienVerlaengern(int id) async {
    await api.post('/api/tv/extern/token/$id/extend');
  }

  Future<void> ferienLoeschen(int id) async {
    await api.delete('/api/tv/extern/token/$id');
  }

  static String ferienPlaylist(String basis, String token) => '$basis/api/tv/extern.m3u?token=${Uri.encodeQueryComponent(token)}';
}

/// Aus der Antwort von /api/tv/stream-url eine abspielbare Adresse machen:
/// relative Pfade auf die ISP-Seite, optional `codec=hevc` (Video unveraendert).
String streamAdresse(String url, {bool hevc = false, String basis = streamerBasis}) {
  var u = url.startsWith('http') ? url : '$basis${url.startsWith('/') ? '' : '/'}$url';
  if (hevc) u += '${u.contains('?') ? '&' : '?'}codec=hevc';
  return u;
}
