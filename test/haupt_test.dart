// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rosenweg_basis/rosenweg_basis.dart';
import 'package:rosenweg_tv/app.dart';
import 'package:rosenweg_tv/attrappe.dart';
import 'package:rosenweg_tv/einstellungen.dart';
import 'package:rosenweg_tv/seiten/haupt.dart';
import 'package:rosenweg_tv/steuerung.dart';
import 'package:rosenweg_tv/tv_api.dart';
import 'package:rosenweg_tv/tv_modus.dart';
import 'package:rosenweg_tv/wiedergabe.dart';

class Aufbau {
  Aufbau(this.sitzung, this.attrappe, this.einstellungen, this.abspieler);
  final RosenwegSitzung sitzung;
  final Attrappe attrappe;
  final TvEinstellungen einstellungen;
  final List<StandbildWiedergabe> abspieler;
}

void main() {
  setUpAll(() => Protokoll.nurKonsole = true);
  tearDown(() => TvModus.fernseher = false);

  Future<Aufbau> zeigen(
    WidgetTester t,
    Size groesse, {
    bool geteilt = false,
    bool haus = true,
    bool fernseher = false,
    WiedergabeEreignis? Function(String url)? verhalten,
  }) async {
    t.view.physicalSize = groesse;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    TvModus.fernseher = fernseher;
    final a = Attrappe();
    final s = RosenwegSitzung(appAngaben, transport: a);
    await s.starten();
    s.geteiltesTelefon = geteilt;
    final e = TvEinstellungen(AppSpeicher.imSpeicher());
    final abspieler = <StandbildWiedergabe>[];
    final d = TvDienste(
      api: TvApi(s.api),
      einstellungen: e,
      wiedergabeBauen: () {
        final w = StandbildWiedergabe(verhalten: verhalten);
        abspieler.add(w);
        return w;
      },
      imHaus: () async => haus,
      udpxyDa: (_) async => haus,
    );
    await t.pumpWidget(RosenwegRahmen(sitzung: s, inhalt: (_) => Haupt(sitzung: s, dienste: d)));
    await t.pumpAndSettle();
    return Aufbau(s, a, e, abspieler);
  }

  testWidgets('Handy: Navigation unten, Senderliste mit Jetzt und Danach', (t) async {
    final z = await zeigen(t, const Size(412, 860));
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('Sender'), findsWidgets);
    expect(find.text('Ferien'), findsOneWidget);
    expect(find.text('Einstellungen'), findsNothing, reason: 'Einstellungen stehen im Konto-Menue, nicht unten');
    expect(find.byTooltip('Konto'), findsOneWidget);
    expect(find.text('Testsender Eins HD'), findsOneWidget);
    expect(find.text('Morgenmagazin'), findsWidgets, reason: 'Jetzt-Sendung');
    expect(find.textContaining('Danach: '), findsWidgets);
    expect(z.attrappe.anfragen.map((r) => r.pfad), containsAll(['/api/tv/channels', '/api/tv/jetzt']));
    // nichts im Hintergrund abspielen, bevor jemand einen Sender waehlt
    expect(z.abspieler, isEmpty);
  });

  testWidgets('Desktop und Fernseher: Leiste links', (t) async {
    await zeigen(t, const Size(1280, 800));
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('Suche und Gruppen', (t) async {
    await zeigen(t, const Size(412, 860));
    await t.enterText(find.byType(TextField).first, 'Kinder');
    await t.pumpAndSettle();
    expect(find.text('Kinderkanal Muster'), findsOneWidget);
    expect(find.text('Testsender Eins HD'), findsNothing);
    await t.enterText(find.byType(TextField).first, '');
    await t.tap(find.widgetWithText(ChoiceChip, 'Nachrichten'));
    await t.pumpAndSettle();
    expect(find.text('Beispiel Welt'), findsOneWidget);
    expect(find.text('Testsender Eins HD'), findsNothing);
  });

  testWidgets('Senderliste nicht ladbar: Nochmals', (t) async {
    t.view.physicalSize = const Size(412, 860);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final a = Attrappe();
    final s = RosenwegSitzung(appAngaben, transport: a);
    await s.starten();
    a.erzwungen['GET /api/tv/channels'] = (status: 503, json: {'error': 'Wartung'});
    await t.pumpWidget(RosenwegRahmen(sitzung: s, inhalt: (_) => Haupt(sitzung: s, dienste: attrappenDienste(s))));
    await t.pumpAndSettle();
    expect(find.text('Nochmals'), findsOneWidget);
    await t.tap(find.text('Nochmals'));
    await t.pumpAndSettle();
    expect(find.text('Testsender Eins HD'), findsOneWidget);
  });

  testWidgets('ohne Programm (jetzt faellt aus) bleibt die Liste benutzbar', (t) async {
    t.view.physicalSize = const Size(412, 860);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final a = Attrappe();
    final s = RosenwegSitzung(appAngaben, transport: a);
    await s.starten();
    a.erzwungen['GET /api/tv/jetzt'] = (status: 502, json: {'error': 'EPG derzeit nicht verfügbar'});
    await t.pumpWidget(RosenwegRahmen(sitzung: s, inhalt: (_) => Haupt(sitzung: s, dienste: attrappenDienste(s))));
    await t.pumpAndSettle();
    expect(find.text('Testsender Eins HD'), findsOneWidget);
    expect(find.text('Morgenmagazin'), findsNothing);
  });

  group('Player', () {
    testWidgets('Antippen: im Haus direkt, Leiste mit Sender, Jetzt und Weg; Zurueck stoppt', (t) async {
      final z = await zeigen(t, const Size(412, 860));
      await t.tap(find.text('Testsender Eins HD'));
      await t.pumpAndSettle();
      expect(find.byType(Testbild), findsOneWidget);
      expect(find.text('1  Testsender Eins HD'), findsOneWidget);
      expect(find.textContaining('Im Haus · direkt'), findsOneWidget);
      expect(find.textContaining('Jetzt: '), findsOneWidget);
      expect(z.abspieler.single.geoeffnet.single, startsWith('http://192.0.2.24:4022/udp/'));
      await t.tap(find.byTooltip('Zurück zur Senderliste'));
      await t.pumpAndSettle();
      expect(z.abspieler.single.beendet_, isTrue, reason: 'beim Verlassen wird der Abspieler freigegeben');
      expect(find.byType(Testbild), findsNothing);
    });

    testWidgets('unterwegs: Streamer', (t) async {
      final z = await zeigen(t, const Size(412, 860), haus: false);
      await t.tap(find.text('Testsender Eins HD'));
      await t.pumpAndSettle();
      expect(find.textContaining('Unterwegs · über den Streamer (720p)'), findsOneWidget);
      expect(z.abspieler.single.geoeffnet.single, startsWith('https://isp.rosenweg4303.ch/tv-stream/'));
    });

    testWidgets('Sender wechseln: Knoepfe, Wischen und Tasten', (t) async {
      final z = await zeigen(t, const Size(412, 860));
      await t.tap(find.text('Testsender Eins HD'));
      await t.pumpAndSettle();
      await t.tap(find.text('Nächster'));
      await t.pumpAndSettle();
      expect(find.text('2  Testsender Zwei HD'), findsOneWidget);
      await t.tap(find.text('Vorheriger'));
      await t.pumpAndSettle();
      expect(find.text('1  Testsender Eins HD'), findsOneWidget);
      // Wischen nach oben = naechster
      await t.fling(find.byType(Testbild), const Offset(0, -300), 1500);
      await t.pumpAndSettle();
      expect(find.text('2  Testsender Zwei HD'), findsOneWidget);
      // Kanal-Tasten der Fernbedienung
      await t.sendKeyEvent(LogicalKeyboardKey.channelUp);
      await t.pumpAndSettle();
      expect(find.text('3  Testsender Drei'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.channelDown);
      await t.pumpAndSettle();
      expect(find.text('2  Testsender Zwei HD'), findsOneWidget);
      expect(z.abspieler.single.geoeffnet.length, 6, reason: 'je Wechsel ein neuer Stream im selben Abspieler');
    });

    testWidgets('Fernbedienung: Leiste weg, Pfeil hoch/runter wechselt, OK zeigt die Leiste', (t) async {
      await zeigen(t, const Size(960, 540), fernseher: true);
      await t.tap(find.text('Testsender Eins HD'));
      await t.pumpAndSettle();
      expect(find.text('Nächster'), findsOneWidget);
      await t.pump(const Duration(seconds: 9)); // Leiste verschwindet von selbst
      await t.pumpAndSettle();
      expect(find.text('Nächster'), findsNothing);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pumpAndSettle();
      expect(find.text('2  Testsender Zwei HD'), findsOneWidget, reason: 'Anzeige des neuen Senders');
      expect(find.text('Nächster'), findsNothing, reason: 'ohne Knoepfe: Pfeil runter zappt weiter');
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pumpAndSettle();
      expect(find.text('3  Testsender Drei'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 9));
      await t.pumpAndSettle();
      expect(find.text('2  Testsender Zwei HD'), findsNothing);
      await t.sendKeyEvent(LogicalKeyboardKey.select);
      await t.pumpAndSettle();
      expect(find.text('Nächster'), findsOneWidget);
      expect(find.text('2  Testsender Zwei HD'), findsOneWidget);
      // mit sichtbarer Leiste bewegt das Steuerkreuz den Fokus, es wechselt den Sender nicht
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pumpAndSettle();
      expect(find.text('2  Testsender Zwei HD'), findsOneWidget);
    });

    testWidgets('kein Bild (HEVC ohne Hardware): Meldung mit Nochmals', (t) async {
      await zeigen(t, const Size(412, 860), haus: false, verhalten: (_) => const OhneBild());
      await t.tap(find.text('Testsender Eins HD'));
      await t.pumpAndSettle();
      expect(find.textContaining('kein Bild'), findsOneWidget);
      expect(find.text('Nochmals'), findsOneWidget);
    });

    testWidgets('Programm aus dem Player', (t) async {
      await zeigen(t, const Size(412, 860));
      await t.tap(find.text('Testsender Eins HD'));
      await t.pumpAndSettle();
      await t.tap(find.text('Programm'));
      await t.pumpAndSettle();
      expect(find.text('Heute'), findsOneWidget);
      expect(find.text('Läuft'), findsOneWidget);
    });
  });

  testWidgets('Programm je Sender: 7 Tage, Beschreibung klappt auf', (t) async {
    final z = await zeigen(t, const Size(412, 860));
    await t.tap(find.byTooltip('Programm von Testsender Eins HD'));
    await t.pumpAndSettle();
    expect(find.text('Heute'), findsOneWidget);
    expect(find.text('Ansehen'), findsOneWidget);
    final epg = z.attrappe.anfragen.where((r) => r.pfad.startsWith('/api/tv/epg')).single.pfad;
    expect(epg, contains('kanal=testeins'));
    expect(find.textContaining('Erfundene Beschreibung'), findsNothing);
    await t.tap(find.byIcon(Icons.expand_more).first);
    await t.pumpAndSettle();
    expect(find.textContaining('Erfundene Beschreibung'), findsOneWidget);
    await t.tap(find.text('Ansehen'));
    await t.pumpAndSettle();
    expect(find.byType(Testbild), findsOneWidget);
  });

  group('Ferien-Zugaenge', () {
    testWidgets('anzeigen, erstellen, verlaengern, loeschen', (t) async {
      final z = await zeigen(t, const Size(412, 1600));
      await t.tap(find.text('Ferien'));
      await t.pumpAndSettle();
      expect(find.text('Tablet Ferien'), findsOneWidget);
      expect(find.textContaining('zuletzt genutzt'), findsOneWidget);
      await t.enterText(find.widgetWithText(TextField, 'Bezeichnung (z. B. iPad Ferien)'), 'iPad Ferien');
      await t.tap(find.text('Zugang erstellen'));
      await t.pumpAndSettle();
      expect(find.text('iPad Ferien'), findsOneWidget);
      expect(z.attrappe.anfragen.where((r) => r.methode == 'POST' && r.pfad == '/api/tv/extern/token').single.koerper, {'label': 'iPad Ferien'});
      await t.tap(find.byTooltip('Um 30 Tage verlängern').first);
      await t.pumpAndSettle();
      expect(z.attrappe.anfragen.any((r) => r.pfad.endsWith('/extend')), isTrue);
      await t.tap(find.byTooltip('Zugang löschen').first);
      await t.pumpAndSettle();
      await t.tap(find.text('Löschen'));
      await t.pumpAndSettle();
      expect(find.text('iPad Ferien'), findsNothing);
      expect(find.text('Tablet Ferien'), findsOneWidget);
    });

    testWidgets('QR-Code wird lokal gezeigt', (t) async {
      await zeigen(t, const Size(412, 1600));
      await t.tap(find.text('Ferien'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('QR-Code zeigen').last);
      await t.pumpAndSettle();
      expect(find.text('Tablet Ferien'), findsWidgets);
      expect(find.textContaining('Kamera'), findsOneWidget);
    });

    testWidgets('geteiltes Telefon: Ferien-Zugaenge wie am eigenen Geraet, kein Abmelden', (t) async {
      await zeigen(t, const Size(412, 860), geteilt: true);
      expect(find.text('Ferien'), findsOneWidget);
      await t.tap(find.byTooltip('Konto'));
      await t.pumpAndSettle();
      expect(find.text('Einstellungen'), findsOneWidget);
      expect(find.text('Abmelden'), findsNothing);
    });
  });

  group('Geteilte Telefone', () {
    testWidgets('Personenwechsel beendet den Stream und schliesst den Player', (t) async {
      final z = await zeigen(t, const Size(412, 860), geteilt: true);
      await t.tap(find.text('Testsender Eins HD'));
      await t.pumpAndSettle();
      expect(find.byType(Testbild), findsOneWidget);
      expect(z.abspieler.single.beendet_, isFalse);
      z.sitzung.personStand.value++;
      await t.pumpAndSettle();
      expect(find.byType(Testbild), findsNothing, reason: 'der Player ist weg');
      expect(z.abspieler.single.beendet_, isTrue, reason: 'der Abspieler ist beendet');
      expect(z.abspieler.single.gestoppt, greaterThan(0));
    });

    testWidgets('Abmelden (Phase nicht mehr bereit) beendet den Stream', (t) async {
      final z = await zeigen(t, const Size(412, 860), geteilt: true);
      await t.tap(find.text('Testsender Eins HD'));
      await t.pumpAndSettle();
      z.sitzung.phase = Phase.abgemeldet;
      z.sitzung.notifyListeners();
      await t.pumpAndSettle();
      expect(z.abspieler.single.gestoppt, greaterThan(0));
      expect(find.byType(Testbild), findsNothing);
    });

    testWidgets('Kindersicherung auf dem geteilten Telefon: jede angemeldete Person stellt sie ein', (t) async {
      await zeigen(t, const Size(412, 860), geteilt: true);
      await einstellungenOeffnen(t);
      expect(find.textContaining('richtet die Technik'), findsNothing);
      await zeile(t, find.text('PIN setzen'));
      expect(find.text('PIN setzen'), findsOneWidget);
    });
  });

  group('Kindersicherung', () {
    testWidgets('PIN setzen, Gruppe sperren, ohne PIN kein Sender, mit PIN frei', (t) async {
      final z = await zeigen(t, const Size(412, 1400));
      await einstellungenOeffnen(t);
      await zeile(t, find.text('Kindersicherung ist aus.'));
      expect(find.text('Kindersicherung ist aus.'), findsOneWidget);
      await t.tap(find.text('PIN setzen'));
      await t.pumpAndSettle();
      await t.enterText(find.widgetWithText(TextField, 'PIN'), '4711');
      await t.enterText(find.widgetWithText(TextField, 'PIN wiederholen'), '4712');
      await t.tap(find.text('Speichern'));
      await t.pumpAndSettle();
      expect(find.text('Die beiden Eingaben sind verschieden.'), findsOneWidget);
      await t.enterText(find.widgetWithText(TextField, 'PIN wiederholen'), '4711');
      await t.tap(find.text('Speichern'));
      await t.pumpAndSettle();
      expect(z.einstellungen.pinGesetzt, isTrue);
      await t.ensureVisible(find.widgetWithText(SwitchListTile, 'Kinder'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(SwitchListTile, 'Kinder'));
      await t.pumpAndSettle();
      expect(z.einstellungen.gesperrteGruppen, {'Kinder'});

      Navigator.of(t.element(find.byType(RosenwegEinstellungenSeite))).pop();
      await t.pumpAndSettle();
      await t.tap(find.text('Sender'));
      await t.pumpAndSettle();
      expect(find.byIcon(Icons.lock), findsNWidgets(2));
      await t.tap(find.text('Kinderkanal Muster'));
      await t.pumpAndSettle();
      expect(find.text('PIN für Kinderkanal Muster'), findsOneWidget);
      await t.enterText(find.byType(TextField).last, '0000');
      await t.tap(find.text('Weiter'));
      await t.pumpAndSettle();
      expect(find.text('Die PIN stimmt nicht.'), findsOneWidget);
      expect(z.abspieler.isEmpty || z.abspieler.single.geoeffnet.isEmpty, isTrue, reason: 'ohne PIN wird nichts geoeffnet');
      await t.enterText(find.byType(TextField).last, '4711');
      await t.tap(find.text('Weiter'));
      await t.pumpAndSettle();
      expect(find.byType(Testbild), findsOneWidget);
      expect(z.abspieler.single.geoeffnet.length, 1);
    });

    testWidgets('PIN abbrechen: gesperrter Sender spielt nicht', (t) async {
      final z = await zeigen(t, const Size(412, 860));
      await z.einstellungen.pinSetzen('4711');
      await z.einstellungen.senderSperren('e9-32-e6-30', true);
      await t.pumpAndSettle();
      await t.tap(find.text('Testsender Eins HD'));
      await t.pumpAndSettle();
      await t.tap(find.text('Abbrechen'));
      await t.pumpAndSettle();
      expect(find.textContaining('mit einer PIN gesperrt'), findsOneWidget);
      expect(find.byType(Testbild), findsNothing);
      expect(z.abspieler.single.geoeffnet, isEmpty);
    });
  });

  testWidgets('Einstellungen: Weg und Qualitaet', (t) async {
    final z = await zeigen(t, const Size(412, 860));
    await einstellungenOeffnen(t);
    await zeile(t, find.text('Qualität über den Streamer'));
    expect(find.text('Sie sind im Haus'), findsOneWidget);
    await t.tap(find.text('Qualität über den Streamer'));
    await t.pumpAndSettle();
    await t.tap(find.text('Original (HEVC)'));
    await t.pumpAndSettle();
    expect(z.einstellungen.qualitaet, Qualitaet.original);
    await zeile(t, find.text('Weg'));
    await t.tap(find.text('Weg'));
    await t.pumpAndSettle();
    await t.tap(find.text('Immer über den Streamer'));
    await t.pumpAndSettle();
    expect(z.einstellungen.weg, WegWahl.nurStreamer);
  });

  testWidgets('Fernseher: grosse Ziele (mindestens 72), Fokus per Steuerkreuz', (t) async {
    await zeigen(t, const Size(960, 540), fernseher: true);
    final zeile = t.getSize(find.byType(FokusKachel).first);
    expect(zeile.height, greaterThanOrEqualTo(72));
    // Steuerkreuz: der Fokus wandert durch die Liste und kommt an einer Kachel an
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus, isNotNull);
  });

  test('Kennung, Ordner und Logo passen zusammen', () {
    expect(appAngaben.kennung, 'ch.rosenweg4303.tv');
    expect(appAngaben.gruppe, RosenwegGruppe.bewohner, reason: 'die App ist immer rot');
    expect(appAngaben.ordner, startsWith('rosenweg-'));
    expect(File('assets/logo/${appAngaben.ordner}-512.png').existsSync(), isTrue);
    expect(File('assets/logo/${appAngaben.ordner}-klein.png').existsSync(), isTrue);
  });
}

/// Konto-Menue → „Einstellungen“ (Seite der Basis mit den Abschnitten der App).
Future<void> einstellungenOeffnen(WidgetTester t) async {
  await t.tap(find.byTooltip('Konto'));
  await t.pumpAndSettle();
  await t.tap(find.byKey(const Key('konto-einstellungen')));
  await t.pumpAndSettle();
}

/// Auf der Einstellungsseite bis zur Zeile scrollen (die Abschnitte der App
/// stehen unter dem Rosenweg-Teil).
Future<void> zeile(WidgetTester t, Finder f) async {
  final liste = find.descendant(of: find.byType(RosenwegEinstellungenSeite), matching: find.byType(Scrollable));
  await t.scrollUntilVisible(f, 200, scrollable: liste.first);
  await t.pumpAndSettle();
}
