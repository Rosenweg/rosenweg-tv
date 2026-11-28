// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';
import 'dart:io';

import 'daten.dart';
import 'einstellungen.dart';

/// Ein Weg zum Sender.
enum WegArt {
  /// Im Haus: HTTP-MPEG-TS von udpxy, unveraendert (alle Codecs, volle Qualitaet).
  direkt('direkt'),

  /// Ueber den tv7-streamer, H.264 bis 720p.
  streamerH264('über den Streamer (720p)'),

  /// Ueber den tv7-streamer, Video unveraendert (HEVC).
  streamerHevc('über den Streamer (Original)');

  const WegArt(this.text);
  final String text;
  bool get istStreamer => this != direkt;
}

/// Die Wege in der Reihenfolge, in der sie versucht werden; faellt einer
/// aus, kommt der naechste. Rein, damit es sich ohne Netz testen laesst.
///
/// * Im Haus mit erreichbarem udpxy: direkt, dann Streamer.
/// * Sonst: Streamer in der gewaehlten Qualitaet, dann die andere.
/// * Im Haus ohne erreichbares udpxy: Streamer; der Direktweg bleibt als
///   letzter Versuch, falls die Pruefung irrte.
List<WegArt> wegeFuer(
  Sender s, {
  required bool imHaus,
  required bool udpxyErreichbar,
  required WegWahl wahl,
  required Qualitaet qualitaet,
}) {
  final streamer = qualitaet == Qualitaet.original
      ? [WegArt.streamerHevc, WegArt.streamerH264]
      : [WegArt.streamerH264, WegArt.streamerHevc];
  final direkt = s.udpxyUrl != null && wahl == WegWahl.automatisch;
  if (!direkt) return streamer;
  if (imHaus && udpxyErreichbar) return [WegArt.direkt, ...streamer];
  if (imHaus) return [...streamer, WegArt.direkt];
  return streamer;
}

/// Antwortet udpxy? Ein TCP-Anschluss genuegt (kein Bild abholen).
Future<bool> udpxyErreichbar(String url, {Duration zeit = const Duration(milliseconds: 1500)}) async {
  final u = Uri.tryParse(url);
  if (u == null || u.host.isEmpty) return false;
  try {
    final s = await Socket.connect(u.host, u.hasPort ? u.port : 80, timeout: zeit);
    s.destroy();
    return true;
  } catch (_) {
    return false;
  }
}
