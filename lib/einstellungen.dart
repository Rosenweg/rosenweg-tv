// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:rosenweg_basis/rosenweg_basis.dart';

import 'daten.dart';

/// Welchen Weg die App waehlt.
enum WegWahl {
  /// Im Haus direkt (udpxy), sonst Streamer; faellt von selbst zurueck.
  automatisch('Automatisch'),

  /// Immer ueber den Streamer (zum Ausprobieren, wenn der Direktweg ruckelt).
  nurStreamer('Immer über den Streamer');

  const WegWahl(this.text);
  final String text;
}

/// Qualitaet ueber den Streamer (unterwegs).
enum Qualitaet {
  /// H.264 bis 720p: wenig Daten, laeuft auf jedem Geraet.
  sparsam('Sparsam (720p)'),

  /// Video unveraendert (HEVC, bis 1080i): schoener, braucht mehr Daten und ein Geraet, das HEVC kann.
  original('Original (HEVC)');

  const Qualitaet(this.text);
  final String text;
}

/// Einstellungen und Kindersicherung dieses Geraets. Alles bleibt lokal in
/// `speicher.json` (nie auf dem Server); eine PIN gilt je Geraet, nicht je
/// Konto. Auf geteilten Telefonen bleibt sie beim Personenwechsel stehen.
class TvEinstellungen extends ChangeNotifier {
  TvEinstellungen(this._speicher, {DateTime Function()? jetzt}) : _jetzt = jetzt ?? DateTime.now;

  static const schluessel = 'einstellungen';
  static const falscheBisSperre = 5;
  static const sperrDauer = Duration(minutes: 1);

  final AppSpeicher _speicher;
  final DateTime Function() _jetzt;

  WegWahl weg = WegWahl.automatisch;
  Qualitaet qualitaet = Qualitaet.sparsam;
  String? _salz;
  String? _hash;
  final gesperrteGruppen = <String>{};
  final gesperrteSender = <String>{};
  int _falsche = 0;
  DateTime? _gesperrtBis;

  bool get pinGesetzt => _hash != null;

  Future<void> laden() async {
    final j = await _speicher.lesen(schluessel);
    if (j is! Map) return;
    weg = WegWahl.values.where((w) => w.name == j['weg']).firstOrNull ?? WegWahl.automatisch;
    qualitaet = Qualitaet.values.where((q) => q.name == j['qualitaet']).firstOrNull ?? Qualitaet.sparsam;
    _salz = j['salz'] is String ? j['salz'] as String : null;
    _hash = j['hash'] is String && _salz != null ? j['hash'] as String : null;
    gesperrteGruppen
      ..clear()
      ..addAll([for (final g in j['gruppen'] is List ? j['gruppen'] as List : const []) '$g']);
    gesperrteSender
      ..clear()
      ..addAll([for (final g in j['sender'] is List ? j['sender'] as List : const []) '$g']);
    _falsche = j['falsche'] is int ? j['falsche'] as int : 0;
    _gesperrtBis = DateTime.tryParse('${j['gesperrt_bis'] ?? ''}');
    notifyListeners();
  }

  Future<void> _speichern() async {
    await _speicher.schreiben(schluessel, {
      'weg': weg.name,
      'qualitaet': qualitaet.name,
      if (_hash != null) 'salz': _salz,
      if (_hash != null) 'hash': _hash,
      'gruppen': gesperrteGruppen.toList()..sort(),
      'sender': gesperrteSender.toList()..sort(),
      'falsche': _falsche,
      if (_gesperrtBis != null) 'gesperrt_bis': _gesperrtBis!.toIso8601String(),
    });
    notifyListeners();
  }

  Future<void> wegWaehlen(WegWahl w) {
    weg = w;
    return _speichern();
  }

  Future<void> qualitaetWaehlen(Qualitaet q) {
    qualitaet = q;
    return _speichern();
  }

  // ── Kindersicherung ──

  static String _rechnen(String salz, String pin) {
    List<int> d = utf8.encode('$salz:$pin');
    for (var i = 0; i < 5000; i++) {
      d = sha256.convert(d).bytes;
    }
    return base64Url.encode(d);
  }

  /// PIN: 4 bis 8 Ziffern.
  static bool pinGueltig(String pin) => RegExp(r'^\d{4,8}$').hasMatch(pin);

  Future<void> pinSetzen(String pin) {
    if (!pinGueltig(pin)) throw ArgumentError('Die PIN hat 4 bis 8 Ziffern.');
    final r = Random.secure();
    _salz = base64Url.encode([for (var i = 0; i < 12; i++) r.nextInt(256)]);
    _hash = _rechnen(_salz!, pin);
    _falsche = 0;
    _gesperrtBis = null;
    return _speichern();
  }

  /// Entfernt PIN und alle Sperren.
  Future<void> pinEntfernen() {
    _salz = null;
    _hash = null;
    _falsche = 0;
    _gesperrtBis = null;
    gesperrteGruppen.clear();
    gesperrteSender.clear();
    return _speichern();
  }

  /// Wie lange noch keine PIN-Eingabe geht (nach zu vielen falschen), sonst null.
  Duration? get wartezeit {
    final b = _gesperrtBis;
    if (b == null) return null;
    final rest = b.difference(_jetzt());
    return rest.isNegative || rest == Duration.zero ? null : rest;
  }

  /// true, wenn die PIN stimmt. Nach [falscheBisSperre] falschen Eingaben
  /// ruht die Eingabe [sperrDauer] lang.
  Future<bool> pinPruefen(String pin) async {
    if (_hash == null) return true;
    if (wartezeit != null) return false;
    if (_rechnen(_salz!, pin) == _hash) {
      if (_falsche != 0 || _gesperrtBis != null) {
        _falsche = 0;
        _gesperrtBis = null;
        await _speichern();
      }
      return true;
    }
    _falsche++;
    if (_falsche >= falscheBisSperre) {
      _falsche = 0;
      _gesperrtBis = _jetzt().add(sperrDauer);
    }
    await _speichern();
    return false;
  }

  Future<void> gruppeSperren(String gruppe, bool sperren) {
    sperren ? gesperrteGruppen.add(gruppe) : gesperrteGruppen.remove(gruppe);
    return _speichern();
  }

  Future<void> senderSperren(String id, bool sperren) {
    sperren ? gesperrteSender.add(id) : gesperrteSender.remove(id);
    return _speichern();
  }

  /// Verlangt dieser Sender die PIN?
  bool gesperrt(Sender s) => pinGesetzt && (gesperrteGruppen.contains(s.gruppe) || gesperrteSender.contains(s.id));
}
