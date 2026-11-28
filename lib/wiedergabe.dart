// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:rosenweg_basis/rosenweg_basis.dart';

/// Was ein Abspieler der Steuerung meldet.
sealed class WiedergabeEreignis {
  const WiedergabeEreignis();
}

/// Das erste Bild steht.
class BildDa extends WiedergabeEreignis {
  const BildDa();
}

/// Der Ton laeuft, aber es kommt kein Bild: das Geraet kann das Video nicht
/// decodieren (meist HEVC ohne Hardware).
class OhneBild extends WiedergabeEreignis {
  const OhneBild();
}

/// Fehler des Abspielers (Verbindung, Format).
class WiedergabeFehler extends WiedergabeEreignis {
  const WiedergabeFehler(this.text);
  final String text;
}

/// Der Stream ist zu Ende oder abgerissen (live: Verbindung verloren).
class Unterbrochen extends WiedergabeEreignis {
  const Unterbrochen();
}

/// Puffert gerade (Ladekreis).
class Puffert extends WiedergabeEreignis {
  const Puffert(this.puffert);
  final bool puffert;
}

/// Der Abspieler hinter der App. Die Steuerung kennt nur diese Schnittstelle:
/// die echte (libmpv ueber media_kit) und die Attrappe fuer Tests und
/// Bildschirmfotos (Standbild statt TV-Bild).
abstract class Wiedergabe {
  Stream<WiedergabeEreignis> get ereignisse;

  /// Stream oeffnen und abspielen. Ein vorheriger wird ersetzt.
  Future<void> oeffnen(String url);

  /// Anhalten und das Bild freigeben (der Abspieler bleibt benutzbar).
  Future<void> stoppen();

  Future<void> stumm(bool stumm);

  /// Das Bild. Darf mehrfach gebaut werden.
  Widget bild();

  Future<void> beenden();
}

/// libmpv ueber media_kit: HEVC, H.264, MPEG-2, Ton AC-3, MP2 und AAC
/// decodiert mpv selbst (im Haus kommt der Rohstrom von udpxy). Hardware,
/// wo das Geraet sie hat (`hwdec=auto-safe`), sonst Software.
class MediaKitWiedergabe implements Wiedergabe {
  MediaKitWiedergabe({this.bildWartezeit = const Duration(seconds: 6)}) {
    _player = Player(configuration: const PlayerConfiguration(title: 'Rosenweg TV', logLevel: MPVLogLevel.error));
    _video = VideoController(_player, configuration: const VideoControllerConfiguration(hwdec: 'auto-safe'));
    _einstellen();
    final s = _player.stream;
    _abos.addAll([
      s.error.listen((e) {
        if (e.trim().isEmpty) return;
        Protokoll.schreiben('mpv: $e');
        _ereignis.add(WiedergabeFehler(e));
      }),
      s.completed.listen((c) {
        if (c && _offen) _ereignis.add(const Unterbrochen());
      }),
      s.buffering.listen((b) => _ereignis.add(Puffert(b))),
      s.playing.listen((p) {
        _laeuft = p;
        _pruefeBild();
      }),
      s.width.listen((w) {
        _breite = w ?? 0;
        _pruefeBild();
      }),
    ]);
  }

  /// So lange darf der Ton ohne Bild laufen, bevor [OhneBild] gemeldet wird.
  final Duration bildWartezeit;

  late final Player _player;
  late final VideoController _video;
  final _abos = <StreamSubscription<Object?>>[];
  final _ereignis = StreamController<WiedergabeEreignis>.broadcast();
  Timer? _bildTimer;
  bool _offen = false;
  bool _laeuft = false;
  bool _bildGemeldet = false;
  int _breite = 0;

  Future<void> _einstellen() async {
    final p = _player.platform;
    if (p is! NativePlayer) return;
    // Halbbilder (1080i bei den Privatsendern) entflechten; Netzzeit knapp,
    // damit ein toter Weg schnell auf den naechsten fallen kann.
    for (final e in const {'deinterlace': 'yes', 'network-timeout': '8', 'cache-secs': '4'}.entries) {
      try {
        await p.setProperty(e.key, e.value);
      } catch (x) {
        Protokoll.schreiben('mpv: ${e.key} nicht gesetzt', x);
      }
    }
  }

  void _pruefeBild() {
    if (!_offen || _bildGemeldet) return;
    if (_laeuft && _breite > 0) {
      _bildGemeldet = true;
      _bildTimer?.cancel();
      _ereignis.add(const BildDa());
    } else if (_laeuft) {
      _bildTimer ??= Timer(bildWartezeit, () {
        if (_offen && !_bildGemeldet) _ereignis.add(const OhneBild());
      });
    }
  }

  @override
  Stream<WiedergabeEreignis> get ereignisse => _ereignis.stream;

  @override
  Future<void> oeffnen(String url) async {
    _bildTimer?.cancel();
    _bildTimer = null;
    _bildGemeldet = false;
    _breite = 0;
    _offen = true;
    await _player.open(Media(url), play: true);
  }

  @override
  Future<void> stoppen() async {
    _offen = false;
    _bildTimer?.cancel();
    _bildTimer = null;
    try {
      await _player.stop();
    } catch (_) {}
  }

  @override
  Future<void> stumm(bool stumm) => _player.setVolume(stumm ? 0 : 100);

  @override
  Widget bild() => Video(controller: _video, controls: NoVideoControls, fill: const Color(0xFF000000));

  @override
  Future<void> beenden() async {
    _offen = false;
    _bildTimer?.cancel();
    for (final a in _abos) {
      await a.cancel();
    }
    await _ereignis.close();
    await _player.dispose();
  }
}
