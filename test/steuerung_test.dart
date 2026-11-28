// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter_test/flutter_test.dart';
import 'package:rosenweg_basis/rosenweg_basis.dart';
import 'package:rosenweg_tv/attrappe.dart';
import 'package:rosenweg_tv/daten.dart';
import 'package:rosenweg_tv/einstellungen.dart';
import 'package:rosenweg_tv/steuerung.dart';
import 'package:rosenweg_tv/tv_api.dart';
import 'package:rosenweg_tv/weg.dart';
import 'package:rosenweg_tv/wiedergabe.dart';

const _udp = 'http://192.0.2.24:4022/udp/233.50.230.1:5000';
const _fernsehen = Sender(id: 'e9-32-e6-30', name: 'Testsender Eins HD', gruppe: 'Schweiz', udpxyUrl: _udp, tvg: 'testeins');
const _radio = Sender(id: 'e9-32-e6-3a', name: 'Radio Testwelle', gruppe: 'Radio', udpxyUrl: _udp);

({TvSteuerung s, StandbildWiedergabe w, Attrappe a, TvEinstellungen e}) bauen({
  bool haus = true,
  bool udpxy = true,
  WiedergabeEreignis? Function(String url)? verhalten,
  Duration zeit = const Duration(milliseconds: 300),
}) {
  final a = Attrappe();
  final e = TvEinstellungen(AppSpeicher.imSpeicher());
  final w = StandbildWiedergabe(verhalten: verhalten);
  final d = TvDienste(
    api: TvApi(RosenwegApi(a)),
    einstellungen: e,
    wiedergabeBauen: () => w,
    imHaus: () async => haus,
    udpxyDa: (_) async => udpxy,
  );
  final s = TvSteuerung(d, wiedergabe: w, direktZeit: zeit, streamerZeit: zeit, neuVerbindenPause: Duration.zero);
  addTearDown(s.dispose);
  return (s: s, w: w, a: a, e: e);
}

void main() {
  setUpAll(() => Protokoll.nurKonsole = true);

  test('im Haus: direkt ueber udpxy, kein Token vom Streamer geholt', () async {
    final t = bauen();
    await t.s.spielen(_fernsehen);
    expect(t.s.phase, TvPhase.laeuft);
    expect(t.s.weg, WegArt.direkt);
    expect(t.w.geoeffnet, [_udp]);
    expect(t.a.anfragen.where((r) => r.pfad.contains('stream-url')), isEmpty);
  });

  test('unterwegs: Streamer mit Token, H.264 (Sparsam)', () async {
    final t = bauen(haus: false);
    await t.s.spielen(_fernsehen);
    expect(t.s.weg, WegArt.streamerH264);
    expect(t.w.geoeffnet.single, 'https://isp.rosenweg4303.ch/tv-stream/e9-32-e6-30?token=attrappe');
  });

  test('unterwegs in Original: HEVC-Kopie des Streamers', () async {
    final t = bauen(haus: false);
    await t.e.qualitaetWaehlen(Qualitaet.original);
    await t.s.spielen(_fernsehen);
    expect(t.s.weg, WegArt.streamerHevc);
    expect(t.w.geoeffnet.single, endsWith('&codec=hevc'));
  });

  test('udpxy nicht erreichbar: Rueckfall auf den Streamer', () async {
    final t = bauen(udpxy: false);
    await t.s.spielen(_fernsehen);
    expect(t.s.weg, WegArt.streamerH264);
    expect(t.w.geoeffnet.any((u) => u == _udp), isFalse);
  });

  test('udpxy antwortet, liefert aber nichts: nach der Wartezeit der Streamer', () async {
    final t = bauen(verhalten: (u) => u == _udp ? StandbildWiedergabe.nichts : null);
    await t.s.spielen(_fernsehen);
    expect(t.s.phase, TvPhase.laeuft);
    expect(t.s.weg, WegArt.streamerH264);
    expect(t.w.geoeffnet.first, _udp);
  });

  test('Direktweg ohne Bild (HEVC ohne Hardware): der Streamer in H.264 uebernimmt', () async {
    final t = bauen(verhalten: (u) => u == _udp ? const OhneBild() : null);
    await t.s.spielen(_fernsehen);
    expect(t.s.phase, TvPhase.laeuft);
    expect(t.s.weg, WegArt.streamerH264);
  });

  test('kein Weg geht ohne Bild: klare Meldung zu HEVC', () async {
    final t = bauen(verhalten: (_) => const OhneBild());
    await t.s.spielen(_fernsehen);
    expect(t.s.phase, TvPhase.fehler);
    expect(t.s.fehler, contains('kein Bild'));
    expect(t.s.fehler, contains('HEVC'));
    expect(t.s.fehler, contains('Sparsam'));
  });

  test('ohne Bild bei H.264: die Meldung nennt HEVC nicht', () async {
    final t = bauen(verhalten: (_) => const OhneBild(codec: 'h264'));
    await t.s.spielen(_fernsehen);
    expect(t.s.phase, TvPhase.fehler);
    expect(t.s.fehler, contains('kein Bild'));
    expect(t.s.fehler, isNot(contains('HEVC')));
  });

  test('nach dem ersten Bild wechselt ein spaeteres OhneBild den Weg nicht', () async {
    final t = bauen();
    await t.s.spielen(_fernsehen);
    final weg = t.s.weg;
    final n = t.w.geoeffnet.length;
    t.w.melden(const OhneBild());
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(t.s.phase, TvPhase.laeuft);
    expect(t.s.weg, weg);
    expect(t.w.geoeffnet.length, n);
  });

  test('Radio: Ton ohne Bild ist kein Fehler', () async {
    final t = bauen(verhalten: (_) => const OhneBild());
    await t.s.spielen(_radio);
    expect(t.s.phase, TvPhase.laeuft);
  });

  test('alle Wege tot: Satz fuer die Person, Nochmals versucht neu', () async {
    var geht = false;
    final t = bauen(verhalten: (_) => geht ? null : const WiedergabeFehler('Failed to open'));
    await t.s.spielen(_fernsehen);
    expect(t.s.phase, TvPhase.fehler);
    expect(t.s.fehler, contains('lässt sich gerade nicht abspielen'));
    geht = true;
    await t.s.nochmals();
    expect(t.s.phase, TvPhase.laeuft);
  });

  test('Stream-Token beim ersten Mal nicht zu holen (429): der zweite Weg geht', () async {
    final t = bauen(haus: false);
    t.a.erzwungen['GET /api/tv/stream-url/e9-32-e6-30'] = (status: 429, json: {'error': 'Zu viele'});
    await t.s.spielen(_fernsehen);
    // H.264 scheitert, der zweite Versuch (HEVC) bekommt ein Token und laeuft
    expect(t.s.phase, TvPhase.laeuft);
    expect(t.s.weg, WegArt.streamerHevc);
  });

  test('Verbindung reisst ab: neu verbinden mit neuem Token, nach 3 Abrissen Fehler', () async {
    final t = bauen(haus: false);
    await t.s.spielen(_fernsehen);
    expect(t.w.geoeffnet.length, 1);
    t.w.melden(const Unterbrochen());
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(t.s.phase, TvPhase.laeuft);
    expect(t.w.geoeffnet.length, 2);
    expect(t.a.anfragen.where((r) => r.pfad.contains('stream-url')).length, 2, reason: 'jedes Mal ein frisches Token');
    for (var i = 0; i < 3; i++) {
      t.w.melden(const Unterbrochen());
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
    expect(t.s.phase, TvPhase.fehler);
    expect(t.s.fehler, contains('reisst immer wieder ab'));
  });

  test('Wechsel waehrend des Verbindens: nur der letzte Sender zaehlt', () async {
    final t = bauen(haus: false);
    final a = t.s.spielen(_fernsehen);
    final b = t.s.spielen(_radio);
    await Future.wait([a, b]);
    expect(t.s.sender, _radio);
    expect(t.s.phase, TvPhase.laeuft);
  });

  test('Anhalten (Hintergrund) und Fortsetzen: neuer Stream; Stoppen vergisst den Sender', () async {
    final t = bauen(haus: false);
    await t.s.spielen(_fernsehen);
    final gestoppt = t.w.gestoppt;
    await t.s.anhalten();
    expect(t.s.phase, TvPhase.leer);
    expect(t.w.gestoppt, greaterThan(gestoppt));
    await t.s.fortsetzen();
    expect(t.s.phase, TvPhase.laeuft);
    expect(t.w.geoeffnet.length, 2);
    await t.s.stoppen();
    expect(t.s.sender, isNull);
    expect(t.s.phase, TvPhase.leer);
  });

  test('Ton aus und beim Beenden den Abspieler freigeben', () async {
    final t = bauen();
    await t.s.spielen(_fernsehen);
    await t.s.stummSchalten();
    expect(t.w.stummGeschaltet, isTrue);
    t.s.dispose();
    expect(t.w.beendet_, isTrue);
  });
}
