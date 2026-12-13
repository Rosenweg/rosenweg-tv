// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
// Kommen ueber rosenweg_basis (wie dort in den Tests)
// ignore: depend_on_referenced_packages
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:http/http.dart' as http;
// ignore: depend_on_referenced_packages
import 'package:http/testing.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:rosenweg_basis/rosenweg_basis.dart';
import 'package:rosenweg_tv/app.dart';
import 'package:rosenweg_tv/seiten/tv_anmeldung.dart';
import 'package:rosenweg_tv/tv_modus.dart';

/// Server (Website api/routes/app-karte.js), nur „Mit dem Handy anmelden“.
class _Server {
  var bestaetigt = false;
  var abgelehnt = false;
  final anfragen = <String>[];

  MockClient get client => MockClient((r) async {
        anfragen.add(r.url.path);
        final b = r.body.isEmpty ? <String, dynamic>{} : jsonDecode(r.body) as Map<String, dynamic>;
        http.Response j(int s, Object o) => http.Response(jsonEncode(o), s, headers: {'content-type': 'application/json'});
        switch (r.url.path) {
          case '/api/apps/handy-code':
            expect(b['app'], 'ch.rosenweg4303.tv');
            return j(200, {
              'abhol_code': 'geheim',
              'benutzer_code': 'K7QM-3XRP',
              'adresse': 'https://rosenweg4303.ch/app-anmelden#K7QM-3XRP',
              'intervall': 1,
              'expires_in': 300,
            });
          case '/api/apps/handy-code/abholen':
            if (abgelehnt) return j(403, {'error': 'abgelehnt'});
            if (!bestaetigt) return j(202, {'status': 'wartet'});
            return j(200, {'ok': true, 'sitzung': 'ks_2', 'zugang': 'rw_app_h', 'expires_in': 900, 'name': 'Anna Muster', 'email': 'anna@x.ch'});
        }
        return j(404, {'error': 'unbekannt'});
      });
}

/// Falsche Zeit vorruecken, dazwischen echte Zeit fuer Schluesselbund und Attrappe.
Future<void> laufen(WidgetTester t, int ms) async {
  for (var i = 0; i < ms ~/ 50 + 1; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    await t.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  setUpAll(() => Protokoll.nurKonsole = true);
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  RosenwegSitzung sitzung(_Server server) =>
      fernseherSitzung(karte: (sp) => KartenSitzung(appAngaben, speicher: sp, client: server.client, kennung: () async => 'a' * 64));

  test('Fernseher-Sitzung: kein Android-/Browser-Weg, aber Handy-Anmeldung', () {
    final s = sitzung(_Server());
    expect(s.android, isNull);
    expect(s.karte, isNotNull);
  });

  testWidgets('Fernseher (Schrift 125 %): Kachel ganz sichtbar, QR mittig im weissen Feld', (t) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: TvRahmen(fernseher: true, child: TvAnmeldung(sitzung: sitzung(_Server())))));
    await laufen(t, 300);
    expect(t.takeException(), isNull); // nichts uebergelaufen
    expect(t.getRect(find.textContaining('gültig noch')).bottom, lessThanOrEqualTo(540 - 24), reason: 'Countdown abgeschnitten');
    final qr = t.getRect(find.byType(QrImageView));
    final weiss = t.getRect(find.ancestor(of: find.byType(QrImageView), matching: find.byType(Container)).first);
    expect((qr.center - weiss.center).distance, lessThan(1)); // mittig
    expect(weiss.width / qr.width, closeTo(254 / 230, 0.01)); // nur der Rand, nicht gestreckt
    expect(qr.width, greaterThan(160)); // auch verkleinert gut scannbar
  });

  testWidgets('QR und Code erscheinen; auf dem Handy bestätigt → angemeldet', (t) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final server = _Server();
    final s = sitzung(server);
    await t.pumpWidget(MaterialApp(home: TvAnmeldung(sitzung: s)));
    await laufen(t, 300);
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.text('K7QM-3XRP'), findsOneWidget);
    expect(find.text('rosenweg4303.ch/app-anmelden'), findsOneWidget);
    expect(t.takeException(), isNull); // quer, nichts abgeschnitten
    // Noch nicht bestaetigt: wartet
    await laufen(t, 1500);
    expect(s.phase, isNot(Phase.bereit));
    server.bestaetigt = true;
    await laufen(t, 2500);
    expect(find.textContaining('Angemeldet als Anna Muster'), findsOneWidget);
    expect(s.phase, Phase.bereit);
    expect(await s.karte!.zugangsToken(), 'rw_app_h');
  });

  testWidgets('Nach Neustart der App (Home-Taste) bleibt der Fernseher angemeldet', (t) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final server = _Server()..bestaetigt = true;
    final s = sitzung(server);
    await t.pumpWidget(MaterialApp(home: TvAnmeldung(sitzung: s)));
    await laufen(t, 2500);
    expect(s.phase, Phase.bereit);
    // Neue Sitzung, gleicher Speicher (wie nach dem Neustart der App)
    final neu = sitzung(server);
    await t.runAsync(neu.starten);
    expect(neu.phase, Phase.bereit);
  });

  testWidgets('Abgelehnt: Meldung und „Neuen Code holen“ (Fernbedienung: hat den Fokus)', (t) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final server = _Server()..abgelehnt = true;
    await t.pumpWidget(MaterialApp(home: TvAnmeldung(sitzung: sitzung(server))));
    await laufen(t, 2000);
    expect(find.text('Auf dem Handy abgelehnt.'), findsOneWidget);
    final knopf = find.byKey(const ValueKey('tv-anmelde-neu'));
    expect(knopf, findsOneWidget);
    expect(Focus.of(t.element(find.text('Neuen Code holen'))).hasFocus, isTrue);
    server.abgelehnt = false;
    await t.tap(knopf);
    await laufen(t, 300);
    expect(find.text('K7QM-3XRP'), findsOneWidget);
  });
}
