// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter_test/flutter_test.dart';
import 'package:rosenweg_basis/rosenweg_basis.dart';
import 'package:rosenweg_tv/wiedergabe.dart';
import 'package:rosenweg_tv/attrappe.dart';
import 'package:rosenweg_tv/daten.dart';
import 'package:rosenweg_tv/einstellungen.dart';
import 'package:rosenweg_tv/format.dart';
import 'package:rosenweg_tv/tv_api.dart';
import 'package:rosenweg_tv/weg.dart';

const _s = Sender(id: 'a-b', name: 'Test', gruppe: 'G', udpxyUrl: 'http://192.0.2.24:4022/udp/233.50.230.1:5000');
const _ohneUdp = Sender(id: 'a-c', name: 'Test2', gruppe: 'G');

void main() {
  test('Rohstrom von udpxy erkennen (kurze Analyse nur dort)', () {
    expect(MediaKitWiedergabe.istUdpxy('http://100.64.9.24:4022/udp/233.50.230.80:5000'), isTrue);
    expect(MediaKitWiedergabe.istUdpxy('https://www.rosenweg4303.ch/tv-stream/abc/index.m3u8?t=x'), isFalse);
    expect(MediaKitWiedergabe.istUdpxy('kaputt'), isFalse);
  });

  setUpAll(() => Protokoll.nurKonsole = true);

  group('Wegwahl', () {
    List<WegArt> w(Sender s, {bool haus = true, bool udp = true, WegWahl wahl = WegWahl.automatisch, Qualitaet q = Qualitaet.sparsam}) =>
        wegeFuer(s, imHaus: haus, udpxyErreichbar: udp, wahl: wahl, qualitaet: q);

    test('im Haus mit udpxy: direkt, dann Streamer', () {
      expect(w(_s), [WegArt.direkt, WegArt.streamerH264, WegArt.streamerHevc]);
    });
    test('unterwegs: Streamer, nie direkt', () {
      expect(w(_s, haus: false), [WegArt.streamerH264, WegArt.streamerHevc]);
      expect(w(_s, haus: false, q: Qualitaet.original), [WegArt.streamerHevc, WegArt.streamerH264]);
    });
    test('im Haus, aber udpxy nicht erreichbar: Rueckfall auf den Streamer, direkt nur zuletzt', () {
      expect(w(_s, udp: false), [WegArt.streamerH264, WegArt.streamerHevc, WegArt.direkt]);
    });
    test('ohne udpxy-Adresse der API oder bei "immer Streamer": nur Streamer', () {
      expect(w(_ohneUdp), [WegArt.streamerH264, WegArt.streamerHevc]);
      expect(w(_s, wahl: WegWahl.nurStreamer), [WegArt.streamerH264, WegArt.streamerHevc]);
    });
    test('udpxy-Pruefung: unbekannte Adresse = nicht erreichbar', () async {
      expect(await udpxyErreichbar('kaputt'), isFalse);
      expect(await udpxyErreichbar('http://127.0.0.1:1/udp/x', zeit: const Duration(milliseconds: 300)), isFalse);
    });
  });

  test('Stream-Adresse: Pfad der API auf die ISP-Seite, HEVC haengt codec an', () {
    expect(streamAdresse('/tv-stream/e9-32?token=abc'), 'https://isp.rosenweg4303.ch/tv-stream/e9-32?token=abc');
    expect(streamAdresse('/tv-stream/e9-32?token=abc', hevc: true), 'https://isp.rosenweg4303.ch/tv-stream/e9-32?token=abc&codec=hevc');
    expect(streamAdresse('https://tv.example.org/stream/x?token=t'), 'https://tv.example.org/stream/x?token=t');
  });

  group('Daten', () {
    test('Senderliste: Pflichtfelder, udpxy, Nummern, Radio', () {
      final l = Sender.liste([
        {'id': 'x-1', 'name': 'Eins', 'group': 'Schweiz', 'tvg': 'eins', 'udpxy_url': 'http://h/udp/1:2', 'hevc': true, 'h264': true},
        {'id': '', 'name': 'ohne Id'},
        {'id': 'x-2', 'name': 'Radio Zwei', 'group': ''},
        'kaputt',
      ]);
      expect(l.map((s) => s.name), ['Eins', 'Radio Zwei']);
      expect(l[0].udpxyUrl, 'http://h/udp/1:2');
      expect(l[0].nr, 1);
      expect(l[1].gruppe, 'Weitere');
      expect(l[1].udpxyUrl, isNull);
      expect(l[1].istRadio, isTrue);
      expect(l[0].istRadio, isFalse);
      expect(Sender.liste(null), isEmpty);
    });

    test('Sendung: Fortschritt und Laufzeit', () {
      final s = Sendung.aus({'start': '2026-11-28T18:00:00Z', 'ende': '2026-11-28T19:00:00Z', 'titel': 'X'})!;
      expect(s.fortschritt(s.start.add(const Duration(minutes: 30))), closeTo(0.5, 0.001));
      expect(s.laeuft(s.start), isTrue);
      expect(s.laeuft(s.ende), isFalse);
      expect(Sendung.aus({'start': 'x'}), isNull);
    });

    test('Jetzt/Danach nach tvg', () {
      final m = JetztDanach.alle({
        'eins': {'jetzt': {'start': '2026-11-28T18:00:00Z', 'ende': '2026-11-28T19:00:00Z', 'titel': 'A'}},
        'zwei': 5,
      });
      expect(m.keys, ['eins']);
      expect(m['eins']!.jetzt!.titel, 'A');
      expect(m['eins']!.danach, isNull);
    });

    test('Ferien-Zugaenge: Bezeichnung, Ablauf', () {
      final l = FerienZugang.liste({
        'tokens': [
          {'id': 3, 'token': 't', 'label': '', 'expires_at': '2026-01-01T00:00:00Z', 'revoked': false},
          {'id': 4, 'token': 'u', 'label': 'iPad', 'expires_at': '2099-01-01T00:00:00Z', 'revoked': true},
          {'id': 5, 'token': ''},
        ],
      });
      expect(l.length, 2);
      expect(l[0].bezeichnung, 'Ferien');
      expect(l[0].abgelaufen(DateTime(2026, 11, 28)), isTrue);
      expect(l[1].abgelaufen(DateTime(2026, 11, 28)), isTrue, reason: 'gesperrt gilt als abgelaufen');
      expect(TvApi.ferienPlaylist('https://isp.example', 'a/b'), 'https://isp.example/api/tv/extern.m3u?token=a%2Fb');
    });
  });

  group('TvApi gegen die Attrappe', () {
    test('Sender, Jetzt/Danach, Programm, Stream-Adresse', () async {
      final a = Attrappe();
      final api = TvApi(RosenwegApi(a));
      final sender = await api.sender();
      expect(sender.length, 11);
      expect(sender.first.tvg, 'testeins');
      expect(sender.first.udpxyUrl, startsWith('http://'));
      final jetzt = await api.jetzt();
      expect(jetzt['testeins']!.jetzt, isNotNull);
      expect(jetzt['testeins']!.danach, isNotNull);
      expect(jetzt.containsKey('radiotest'), isFalse);
      final p = await api.programm('testeins', von: DateTime.now(), bis: DateTime.now().add(const Duration(days: 1)));
      expect(p, isNotEmpty);
      expect(a.anfragen.last.pfad, allOf(contains('kanal=testeins'), contains('von='), contains('bis=')));
      await expectLater(api.programm('gibtsnicht'), throwsA(isA<ApiFehler>()));
      expect(await api.streamUrl(sender.first.id), startsWith('https://isp.rosenweg4303.ch/tv-stream/'));
      expect(await api.streamUrl(sender.first.id, hevc: true), endsWith('&codec=hevc'));
    });
  });

  group('Kindersicherung', () {
    test('PIN pruefen, aendern, entfernen; Sperren', () async {
      final sp = AppSpeicher.imSpeicher();
      final e = TvEinstellungen(sp);
      expect(e.gesperrt(_s), isFalse);
      expect(await e.pinPruefen('1234'), isTrue, reason: 'ohne PIN ist alles frei');
      expect(TvEinstellungen.pinGueltig('123'), isFalse);
      expect(TvEinstellungen.pinGueltig('12ab'), isFalse);
      expect(() => e.pinSetzen('12'), throwsArgumentError);
      await e.pinSetzen('4711');
      await e.gruppeSperren('G', true);
      expect(e.gesperrt(_s), isTrue);
      expect(e.gesperrt(const Sender(id: 'q', name: 'Q', gruppe: 'H')), isFalse);
      await e.senderSperren('q', true);
      expect(e.gesperrt(const Sender(id: 'q', name: 'Q', gruppe: 'H')), isTrue);
      expect(await e.pinPruefen('0000'), isFalse);
      expect(await e.pinPruefen('4711'), isTrue);
      // bleibt nach einem Neustart, ohne die PIN im Klartext
      final j = await sp.lesen(TvEinstellungen.schluessel);
      expect('$j', isNot(contains('4711')));
      final e2 = TvEinstellungen(sp);
      await e2.laden();
      expect(e2.pinGesetzt, isTrue);
      expect(e2.gesperrt(_s), isTrue);
      expect(await e2.pinPruefen('4711'), isTrue);
      await e2.pinEntfernen();
      expect(e2.pinGesetzt, isFalse);
      expect(e2.gesperrt(_s), isFalse, reason: 'ohne PIN keine Sperre');
      expect(e2.gesperrteGruppen, isEmpty);
    });

    test('nach 5 falschen Eingaben ruht die Eingabe eine Minute', () async {
      var jetzt = DateTime(2026, 11, 28, 12);
      final e = TvEinstellungen(AppSpeicher.imSpeicher(), jetzt: () => jetzt);
      await e.pinSetzen('4711');
      for (var i = 0; i < 5; i++) {
        expect(await e.pinPruefen('0000'), isFalse);
      }
      expect(e.wartezeit, isNotNull);
      expect(await e.pinPruefen('4711'), isFalse, reason: 'auch die richtige PIN geht waehrend der Pause nicht');
      jetzt = jetzt.add(const Duration(seconds: 61));
      expect(e.wartezeit, isNull);
      expect(await e.pinPruefen('4711'), isTrue);
    });

    test('Weg und Qualitaet bleiben', () async {
      final sp = AppSpeicher.imSpeicher();
      final e = TvEinstellungen(sp);
      await e.wegWaehlen(WegWahl.nurStreamer);
      await e.qualitaetWaehlen(Qualitaet.original);
      final e2 = TvEinstellungen(sp);
      await e2.laden();
      expect(e2.weg, WegWahl.nurStreamer);
      expect(e2.qualitaet, Qualitaet.original);
    });
  });

  test('Zeiten', () {
    final jetzt = DateTime(2026, 11, 28, 12);
    expect(tagText(DateTime(2026, 11, 28, 20), jetzt), 'Heute');
    expect(tagText(DateTime(2026, 11, 29, 1), jetzt), 'Morgen');
    expect(tagText(DateTime(2026, 12, 1, 1), jetzt), 'Dienstag, 1.12.');
    expect(uhrzeit(DateTime(2026, 1, 1, 7, 5)), '07:05');
    expect(restText(jetzt.add(const Duration(minutes: 65)), jetzt), 'noch 1 Std. 5 Min.');
    expect(restText(jetzt.add(const Duration(minutes: 12)), jetzt), 'noch 12 Min.');
  });
}
