// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';
import 'dart:io' show Platform;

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
/// decodieren. [codec] ist das Format, das mpv erkannt hat (`hevc`, `h264` …),
/// falls bekannt.
class OhneBild extends WiedergabeEreignis {
  const OhneBild({this.codec});
  final String? codec;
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
  MediaKitWiedergabe({this.bildWartezeit = const Duration(seconds: 6), this.pruefTakt = const Duration(milliseconds: 500)}) {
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
      // Auf macOS meldet `width` das Bild nicht immer, obwohl es rendert:
      // darum zaehlen auch die Video-Parameter.
      s.videoParams.listen((_) => _pruefeBild()),
    ]);
  }

  /// So lange darf der Ton ohne Bild laufen, bevor [OhneBild] gemeldet wird.
  final Duration bildWartezeit;

  /// Wie oft zusaetzlich nachgefragt wird, ob ein Bild steht.
  final Duration pruefTakt;

  late final Player _player;
  late final VideoController _video;
  final _abos = <StreamSubscription<Object?>>[];
  final _ereignis = StreamController<WiedergabeEreignis>.broadcast();
  Timer? _bildTimer;
  Timer? _takt;
  bool _softwareVersucht = false;
  bool _offen = false;
  bool _laeuft = false;
  bool _bildGemeldet = false;
  int _breite = 0;

  Future<void> _einstellen() async {
    final p = _player.platform;
    if (p is! NativePlayer) return;
    // Halbbilder (1080i bei den Privatsendern) entflechten; Netzzeit knapp,
    // damit ein toter Weg schnell auf den naechsten fallen kann.
    // Auf macOS fehlt dem libmpv der Filter yadif: `deinterlace=yes` laesst dort
    // die Filterkette scheitern (Ton ohne Bild bzw. Verzoegerung).
    final eigenschaften = {
      if (!Platform.isMacOS) 'deinterlace': 'yes',
      'network-timeout': '8',
      'cache-secs': '4',
    };
    for (final e in eigenschaften.entries) {
      try {
        await p.setProperty(e.key, e.value);
      } catch (x) {
        Protokoll.schreiben('mpv: ${e.key} nicht gesetzt', x);
      }
    }
  }

  /// Steht ein Bild? Stream-Wert, Zustand, Video-Parameter oder mpv selbst
  /// (`vo-configured`, `dwidth`) genuegen.
  Future<bool> _bildDa() async {
    if (_breite > 0) return true;
    final st = _player.state;
    if ((st.width ?? 0) > 0) return true;
    final vp = st.videoParams;
    if ((vp.dw ?? vp.w ?? 0) > 0) return true;
    final p = _player.platform;
    if (p is NativePlayer) {
      try {
        if ((int.tryParse(await p.getProperty('dwidth')) ?? 0) > 0) return true;
      } catch (_) {}
    }
    return false;
  }

  Future<String?> _codec() async {
    final p = _player.platform;
    if (p is! NativePlayer) return null;
    try {
      final f = await p.getProperty('video-format');
      return f.isEmpty ? null : f;
    } catch (_) {
      return null;
    }
  }

  void _pruefeBild() {
    if (!_offen || _bildGemeldet || !_laeuft) return;
    _bildTimer ??= Timer(bildWartezeit, _keinBild);
    _takt ??= Timer.periodic(pruefTakt, (_) => _pruefeJetzt());
    _pruefeJetzt();
  }

  Future<void> _pruefeJetzt() async {
    if (!_offen || _bildGemeldet || !_laeuft) return;
    if (!await _bildDa()) return;
    if (!_offen || _bildGemeldet) return;
    _bildGemeldet = true;
    _bildTimer?.cancel();
    _takt?.cancel();
    _ereignis.add(const BildDa());
  }

  /// Kein Bild nach der Wartezeit: zuerst Software-Decodierung, erst dann [OhneBild].
  Future<void> _keinBild() async {
    if (!_offen || _bildGemeldet) return;
    if (await _bildDa()) return _pruefeJetzt();
    final p = _player.platform;
    if (!_softwareVersucht && p is NativePlayer) {
      _softwareVersucht = true;
      Protokoll.schreiben('mpv: kein Bild, versuche Software-Decodierung (hwdec=no)');
      try {
        await p.setProperty('hwdec', 'no');
        // Der Strom laeuft weiter; die Decodierung wird neu aufgesetzt.
        await p.command(['video-reload']);
        _bildTimer = Timer(bildWartezeit, _keinBild);
        return;
      } catch (x) {
        Protokoll.schreiben('mpv: hwdec=no nicht gesetzt', x);
      }
    }
    _takt?.cancel();
    if (_offen && !_bildGemeldet) _ereignis.add(OhneBild(codec: await _codec()));
  }

  @override
  Stream<WiedergabeEreignis> get ereignisse => _ereignis.stream;

  @override
  Future<void> oeffnen(String url) async {
    _bildTimer?.cancel();
    _bildTimer = null;
    _takt?.cancel();
    _takt = null;
    _bildGemeldet = false;
    _breite = 0;
    _offen = true;
    if (_softwareVersucht) {
      // Jeder neue Weg beginnt wieder mit der Hardware.
      _softwareVersucht = false;
      final p = _player.platform;
      if (p is NativePlayer) {
        try {
          await p.setProperty('hwdec', 'auto-safe');
        } catch (_) {}
      }
    }
    await _analyseFuer(url);
    await _player.open(Media(url), play: true);
  }

  /// Der Rohstrom von udpxy (`/udp/<gruppe>:<port>`) traegt neben dem Video
  /// drei Tonspuren, Videotext und Datenspuren. Mit der Vorgabe von libavformat
  /// (5 s Analyse) kam das erste Bild erst nach 5,5-9 s, laenger als der
  /// direkte Weg wartet; mit 1 s / 1 MB nach rund 1,2 s (gemessen 08.12.2026
  /// mit ffmpeg gegen udpxy, SRF 1). Fuer den Streamer gilt die Vorgabe von
  /// libavformat: Analysedauer 0 (= Vorgabe) und probesize 5000000. probesize
  /// 0 lehnt mpv ab (Minimum 32), dann startet kein Sender (1.0.10).
  Future<void> _analyseFuer(String url) async {
    final p = _player.platform;
    if (p is! NativePlayer) return;
    final roh = istUdpxy(url);
    for (final e in {
      'demuxer-lavf-analyzeduration': roh ? '1' : '0',
      'demuxer-lavf-probesize': roh ? '1000000' : '5000000',
    }.entries) {
      try {
        await p.setProperty(e.key, e.value);
      } catch (x) {
        Protokoll.schreiben('mpv: ${e.key} nicht gesetzt', x);
      }
    }
  }

  /// Rohstrom von udpxy (direkter Weg im Haus)?
  @visibleForTesting
  static bool istUdpxy(String url) => Uri.tryParse(url)?.path.startsWith('/udp/') ?? false;

  @override
  Future<void> stoppen() async {
    _offen = false;
    _bildTimer?.cancel();
    _bildTimer = null;
    _takt?.cancel();
    _takt = null;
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
    _takt?.cancel();
    for (final a in _abos) {
      await a.cancel();
    }
    await _ereignis.close();
    await _player.dispose();
  }
}
