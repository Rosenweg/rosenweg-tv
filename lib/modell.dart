// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:rosenweg_basis/rosenweg_basis.dart';

import 'daten.dart';
import 'steuerung.dart';

/// Senderliste und Jetzt/Danach, geladen von der API und alle 60 Sekunden
/// aufgefrischt, solange die App offen ist.
class TvModell extends ChangeNotifier {
  TvModell(this.dienste);
  final TvDienste dienste;

  List<Sender> sender = const [];
  Map<String, JetztDanach> jetzt = const {};
  Object? fehler;
  bool laedt = false;
  bool geladen = false;
  Timer? _timer;
  bool _beendet = false;

  /// Gruppen in der Reihenfolge, in der sie zuerst vorkommen.
  List<String> get gruppen {
    final g = <String>[];
    for (final s in sender) {
      if (!g.contains(s.gruppe)) g.add(s.gruppe);
    }
    return g;
  }

  Future<void> laden() async {
    laedt = true;
    fehler = null;
    notifyListeners();
    try {
      sender = await dienste.api.sender();
      geladen = true;
      if (sender.isEmpty) fehler = 'Die Senderliste ist leer.';
    } catch (e) {
      fehler = e;
      if (e is! ServerNichtErreichbar) Protokoll.schreiben('TV: Senderliste', e);
    }
    laedt = false;
    if (_beendet) return;
    notifyListeners();
    await jetztAuffrischen();
    _timer ??= Timer.periodic(const Duration(seconds: 60), (_) => jetztAuffrischen());
  }

  /// Jetzt/Danach neu holen. Ein Fehler hier stoert die Liste nicht (nur das Programm fehlt).
  Future<void> jetztAuffrischen() async {
    try {
      jetzt = await dienste.api.jetzt();
    } catch (e) {
      Protokoll.schreiben('TV: Jetzt/Danach', e);
    }
    if (!_beendet) notifyListeners();
  }

  JetztDanach? von(Sender s) => s.tvg.isEmpty ? null : jetzt[s.tvg];

  @override
  void dispose() {
    _beendet = true;
    _timer?.cancel();
    super.dispose();
  }
}
