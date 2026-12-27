// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:rosenweg_basis/rosenweg_basis.dart';

import 'daten.dart';
import 'einstellungen.dart';
import 'tv_api.dart';
import 'weg.dart';
import 'wiedergabe.dart';

/// Was die App fuers Abspielen braucht; in Tests und fuer Bildschirmfotos
/// durch Attrappen ersetzbar.
class TvDienste {
  TvDienste({
    required this.api,
    required this.einstellungen,
    required this.wiedergabeBauen,
    Future<bool> Function()? imHaus,
    Future<bool> Function(String url)? udpxyDa,
  })  : _imHaus = imHaus ?? (() => HausErkennung().imHaus()),
        udpxyDa = udpxyDa ?? udpxyErreichbar;

  final TvApi api;
  final TvEinstellungen einstellungen;
  final Wiedergabe Function() wiedergabeBauen;
  final Future<bool> Function() _imHaus;
  final Future<bool> Function(String url) udpxyDa;

  bool? _haus;
  DateTime? _hausUm;

  /// "Im Haus?" hoechstens alle 30 Sekunden neu fragen (DNS, nur ein Hinweis).
  Future<bool> imHaus() async {
    final um = _hausUm;
    if (_haus != null && um != null && DateTime.now().difference(um) < const Duration(seconds: 30)) return _haus!;
    _haus = await _imHaus();
    _hausUm = DateTime.now();
    return _haus!;
  }

  /// Zuletzt bekannter Stand (ohne neue Frage), fuer Anzeigen.
  bool? get imHausStand => _haus;
}

enum TvPhase { leer, verbindet, laeuft, fehler }

/// Spielt einen Sender ab und sucht dafuer den Weg: im Haus direkt, sonst
/// ueber den Streamer; faellt ein Weg aus, kommt der naechste ([wegeFuer]).
/// Reisst die Verbindung ab, verbindet sie neu (mit frischem Stream-Token).
class TvSteuerung extends ChangeNotifier {
  TvSteuerung(
    this.dienste, {
    Wiedergabe? wiedergabe,
    this.direktZeit = const Duration(seconds: 6),
    this.streamerZeit = const Duration(seconds: 15),
    this.neuVerbindenPause = const Duration(seconds: 2),
  }) : wiedergabe = wiedergabe ?? dienste.wiedergabeBauen() {
    _abo = this.wiedergabe.ereignisse.listen(_ereignis);
  }

  final TvDienste dienste;
  final Wiedergabe wiedergabe;

  /// Wie lange ein Weg bis zum ersten Bild Zeit hat.
  final Duration direktZeit;
  final Duration streamerZeit;
  final Duration neuVerbindenPause;

  Sender? sender;
  TvPhase phase = TvPhase.leer;
  WegArt? weg;

  /// Satz fuer die Person in [TvPhase.fehler].
  String? fehler;

  /// Hinweis waehrend [TvPhase.verbindet] ("Verbindung verloren …").
  String? hinweis;
  bool puffert = false;
  bool stumm = false;

  StreamSubscription<WiedergabeEreignis>? _abo;
  Completer<WiedergabeEreignis>? _wartet;
  int _lauf = 0;
  int _neu = 0;
  Timer? _stabil;
  bool _angehalten = false;
  bool _beendet = false;

  void _setze(void Function() f) {
    if (_beendet) return;
    f();
    notifyListeners();
  }

  void _ereignis(WiedergabeEreignis e) {
    if (e is Puffert) {
      if (phase == TvPhase.laeuft) _setze(() => puffert = e.puffert);
      return;
    }
    final w = _wartet;
    if (w != null && !w.isCompleted) {
      w.complete(e);
      return;
    }
    // Waehrend es laeuft: Abriss -> neu verbinden
    if (phase == TvPhase.laeuft && (e is Unterbrochen || e is WiedergabeFehler)) _neuVerbinden();
  }

  /// Sender abspielen (ersetzt den bisherigen).
  Future<void> spielen(Sender s) async {
    _angehalten = false;
    _neu = 0;
    await _starten(s);
  }

  Future<void> _starten(Sender s) async {
    final mein = ++_lauf;
    _stabil?.cancel();
    _setze(() {
      sender = s;
      phase = TvPhase.verbindet;
      weg = null;
      fehler = null;
      puffert = false;
    });
    await wiedergabe.stoppen();
    if (mein != _lauf) return;

    final haus = await _sicher(dienste.imHaus, false);
    if (mein != _lauf) return;
    final udp = haus && s.udpxyUrl != null ? await _sicher(() => dienste.udpxyDa(s.udpxyUrl!), false) : false;
    if (mein != _lauf) return;
    final e = dienste.einstellungen;
    final wege = wegeFuer(s, imHaus: haus, udpxyErreichbar: udp, wahl: e.weg, qualitaet: e.qualitaet);

    var ohneBild = false;
    var hevcOhneBild = false;
    Object? apiFehler;
    for (final w in wege) {
      if (mein != _lauf) return;
      final r = await _versuch(s, w, mein);
      if (mein != _lauf) return;
      if (r is BildDa || (r is OhneBild && s.istRadio)) {
        _setze(() {
          phase = TvPhase.laeuft;
          weg = w;
          hinweis = null;
        });
        // Nach einer Minute ohne Abriss zaehlt die Verbindung als stabil
        _stabil = Timer(const Duration(minutes: 1), () => _neu = 0);
        return;
      }
      if (r is OhneBild) {
        ohneBild = true;
        if (r.codec == 'hevc' || (r.codec == null && w == WegArt.streamerHevc)) hevcOhneBild = true;
      }
      if (r is _ApiFehler) apiFehler = r.fehler;
      Protokoll.schreiben('TV: ${s.name} ${w.name} fehlgeschlagen', r is WiedergabeFehler ? r.text : r.runtimeType);
    }
    await wiedergabe.stoppen();
    if (mein != _lauf) return;
    _setze(() {
      phase = TvPhase.fehler;
      fehler = fehlerSatz(ohneBild: ohneBild, hevc: hevcOhneBild, apiFehler: apiFehler);
    });
  }

  /// Der Satz fuer die Person, wenn kein Weg ging.
  @visibleForTesting
  static String fehlerSatz({required bool ohneBild, bool hevc = false, Object? apiFehler}) {
    if (ohneBild) {
      return 'Bei diesem Sender kommt der Ton, aber kein Bild: Dieses Gerät kann das Video nicht darstellen'
          '${hevc ? ' (HEVC ohne Hardware-Unterstützung)' : ''}. '
          '${hevc ? 'Wählen Sie in den Einstellungen «Sparsam (720p)» oder schauen Sie' : 'Schauen Sie'} auf einem anderen Gerät.';
    }
    if (apiFehler != null) return fehlerText(apiFehler);
    return 'Dieser Sender lässt sich gerade nicht abspielen. Prüfen Sie die Internetverbindung; '
        'bleibt es so, kann der Sender oder der Fernsehdienst gestört sein.';
  }

  Future<T> _sicher<T>(Future<T> Function() f, T ersatz) async {
    try {
      return await f();
    } catch (_) {
      return ersatz;
    }
  }

  Future<Object> _versuch(Sender s, WegArt w, int mein) async {
    final String url;
    if (w == WegArt.direkt) {
      url = s.udpxyUrl!;
    } else {
      try {
        url = await dienste.api.streamUrl(s.id, hevc: w == WegArt.streamerHevc);
      } catch (e) {
        return _ApiFehler(e);
      }
    }
    if (mein != _lauf) return const Unterbrochen();
    final c = _wartet = Completer<WiedergabeEreignis>();
    try {
      await wiedergabe.oeffnen(url);
    } catch (e) {
      _wartet = null;
      return WiedergabeFehler('$e');
    }
    final zeit = w == WegArt.direkt ? direktZeit : streamerZeit;
    final r = await c.future.timeout(zeit, onTimeout: () => const WiedergabeFehler('Zeitüberschreitung'));
    if (identical(_wartet, c)) _wartet = null;
    return r;
  }

  void _neuVerbinden() {
    final s = sender;
    if (s == null || _beendet || _angehalten) return;
    if (++_neu > 3) {
      _setze(() {
        phase = TvPhase.fehler;
        fehler = 'Die Verbindung zum Sender reisst immer wieder ab. Prüfen Sie das Netz und versuchen Sie es nochmals.';
      });
      return;
    }
    _setze(() {
      phase = TvPhase.verbindet;
      hinweis = 'Verbindung verloren, verbinde neu …';
    });
    final mein = _lauf;
    Timer(neuVerbindenPause, () {
      if (mein == _lauf && !_beendet && !_angehalten) _starten(s);
    });
  }

  /// Nochmals versuchen (Knopf nach einem Fehler).
  Future<void> nochmals() {
    final s = sender;
    return s == null ? Future.value() : spielen(s);
  }

  /// Anhalten, ohne den Sender zu vergessen (App im Hintergrund, Bildschirm aus).
  Future<void> anhalten() async {
    if (_angehalten) return;
    _angehalten = true;
    _lauf++;
    _stabil?.cancel();
    await wiedergabe.stoppen();
    _setze(() {
      if (phase != TvPhase.fehler) phase = TvPhase.leer;
      puffert = false;
    });
  }

  /// Nach [anhalten] weiter (neuer Stream, neues Token).
  Future<void> fortsetzen() async {
    final s = sender;
    if (!_angehalten || s == null) return;
    await spielen(s);
  }

  /// Ganz anhalten und den Sender vergessen.
  Future<void> stoppen() async {
    _lauf++;
    _stabil?.cancel();
    await wiedergabe.stoppen();
    _setze(() {
      sender = null;
      phase = TvPhase.leer;
      weg = null;
      fehler = null;
    });
  }

  Future<void> stummSchalten() async {
    stumm = !stumm;
    await wiedergabe.stumm(stumm);
    notifyListeners();
  }

  @override
  void dispose() {
    if (_beendet) return;
    _beendet = true;
    _lauf++;
    _stabil?.cancel();
    _abo?.cancel();
    wiedergabe.beenden();
    super.dispose();
  }
}

class _ApiFehler {
  const _ApiFehler(this.fehler);
  final Object fehler;
}
