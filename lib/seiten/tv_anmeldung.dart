// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:rosenweg_basis/rosenweg_basis.dart';

import '../app.dart';

/// Sitzung fuer den Fernseher: Android TV hat keinen Browser, deshalb weder
/// der Kotlin-Anmeldeschirm (oeffnet Authentik im Browser) noch das
/// Rosenweg-Konto. Stattdessen die Karten-/Handy-Sitzung der Basis
/// ([KartenSitzung], wie am Desktop „Mit dem Handy anmelden“).
///
/// Ein eigenes [RosenwegKonto] schaltet den Android-Weg der Basis ab; es
/// meldet nie an (kein Browser, kein Kerberos), dient nur als Platzhalter.
RosenwegSitzung fernseherSitzung({Schluesselbund? speicher, KartenSitzung Function(Schluesselbund speicher)? karte}) {
  final sp = speicher ?? Schluesselbund(appAngaben.ordner);
  return RosenwegSitzung(
    appAngaben,
    speicher: sp,
    konto: RosenwegKonto(appAngaben, speicher: sp, still: () => null),
    karte: karte?.call(sp) ?? KartenSitzung(appAngaben, speicher: sp),
    geraetDa: () async => false, // kein geteiltes Telefon
  );
}

/// Anmeldeschirm am Fernseher (quer): links Siegel und Erklaerung, rechts
/// QR-Code und kurzer Code. Mit dem Handy scannen, im Portal bestaetigen –
/// der Fernseher holt die Anmeldung dann von selbst ab.
class TvAnmeldung extends StatefulWidget {
  const TvAnmeldung({super.key, required this.sitzung, this.automatisch = true});
  final RosenwegSitzung sitzung;

  /// Gleich beim Anzeigen einen Code holen (Tests: false).
  final bool automatisch;

  @override
  State<TvAnmeldung> createState() => _TvAnmeldungZustand();
}

class _TvAnmeldungZustand extends State<TvAnmeldung> {
  HandyCode? _code;
  bool _holt = false;
  bool _fertig = false;
  String? _meldung;
  Timer? _takt;
  int _sekunde = 0;
  bool _fragt = false;
  int _neueCodes = 0;

  KartenSitzung get _karte => widget.sitzung.karte!;

  @override
  void initState() {
    super.initState();
    if (widget.automatisch) _holen();
  }

  @override
  void dispose() {
    _takt?.cancel();
    super.dispose();
  }

  Future<void> _holen({bool vonHand = false}) async {
    if (_holt) return;
    if (vonHand) _neueCodes = 0;
    _takt?.cancel();
    setState(() {
      _holt = true;
      _meldung = null;
      _code = null;
    });
    try {
      final c = await _karte.handyCodeHolen();
      if (!mounted) return;
      setState(() => _code = c);
      _takt = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    } catch (e) {
      Protokoll.schreiben('TV-Anmeldung: Code holen', e);
      if (mounted) setState(() => _meldung = fehlerTextKurz(e));
    } finally {
      if (mounted) setState(() => _holt = false);
    }
  }

  Future<void> _tick() async {
    final c = _code;
    if (c == null || !mounted) return;
    setState(() {}); // Frist neu zeichnen
    if (DateTime.now().isAfter(c.bis)) return _abgelaufen();
    if (++_sekunde % c.intervall.inSeconds.clamp(1, 30) != 0 || _fragt) return;
    _fragt = true;
    try {
      final stand = await _karte.handyCodeAbholen(c);
      if (!mounted || _code != c) return;
      switch (stand) {
        case HandyStand.wartet:
          break;
        case HandyStand.angemeldet:
          _takt?.cancel();
          setState(() {
            _code = null;
            _fertig = true;
          });
          Future<void>.delayed(const Duration(milliseconds: 800), () {
            if (mounted) widget.sitzung.ohneBrowserAngemeldet();
          });
        case HandyStand.abgelehnt:
          _takt?.cancel();
          setState(() {
            _code = null;
            _meldung = 'Auf dem Handy abgelehnt.';
          });
        case HandyStand.abgelaufen:
          await _abgelaufen();
      }
    } catch (e) {
      Protokoll.schreiben('TV-Anmeldung: Abholen', e);
    } finally {
      _fragt = false;
    }
  }

  /// Hoechstens dreimal von selbst einen neuen Code; dann nur noch per Knopf.
  Future<void> _abgelaufen() async {
    _takt?.cancel();
    if (++_neueCodes <= 3) return _holen();
    setState(() {
      _code = null;
      _meldung = 'Der Code ist abgelaufen.';
    });
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<RosenwegGruppe>(
        valueListenable: widget.sitzung.farbe,
        builder: (context, gruppe, _) {
          final f = AnmeldeFarben.fuer(gruppe);
          return Scaffold(
            backgroundColor: f.grund,
            body: SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 56, vertical: 24),
                child: Row(children: [
                  // Beide Seiten schrumpfen notfalls als Ganzes (TV-Schrift 125 %, Overscan)
                  Expanded(child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: SizedBox(width: 760, child: _links(f))))),
                  const SizedBox(width: 48),
                  SizedBox(width: 380, child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: SizedBox(width: 380, child: _rechts(f))))),
                ]),
              ),
            ),
          );
        },
      );

  Widget _links(AnmeldePalette f) => Column(mainAxisSize: MainAxisSize.min, children: [
        Text('${appAngaben.name} · zum Benutzen anmelden',
            textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.bold)),
        const SizedBox(height: 24),
        Image.asset('assets/anmeldung/rosenweg-siegel.webp',
            package: 'rosenweg_basis', width: 200, height: 200, filterQuality: FilterQuality.medium, semanticLabel: 'Rosenweg'),
        const SizedBox(height: 24),
        Text(
          _fertig
              ? 'Angemeldet${(_karte.name ?? '').isEmpty ? '' : ' als ${_karte.name}'}.'
              : 'QR-Code mit dem Handy scannen und im Rosenweg-Portal bestätigen.\n'
                  'Oder auf dem Handy die Adresse öffnen und den Code eingeben.',
          textAlign: TextAlign.center,
          style: TextStyle(color: f.hell, fontSize: 18, height: 1.4),
        ),
        const SizedBox(height: 12),
        Text('Die Anmeldung gilt nur für ${appAngaben.name} auf diesem Fernseher.',
            textAlign: TextAlign.center, style: TextStyle(color: f.hell, fontSize: 14)),
      ]);

  /// Adresse fuers Abtippen: ohne https:// und ohne Abfrageteil.
  static String _ohneSchema(String adresse) {
    final u = Uri.tryParse(adresse);
    return u == null || u.host.isEmpty ? adresse : '${u.host}${u.path}';
  }

  Widget _rechts(AnmeldePalette f) {
    final c = _code;
    final teile = <Widget>[];
    if (_fertig) {
      teile.add(Icon(Icons.check_circle, color: f.ok, size: 96));
    } else if (c != null) {
      final rest = c.bis.difference(DateTime.now());
      final m = rest.inMinutes, s = rest.inSeconds % 60;
      teile.addAll([
        // Weisses Feld genau um den Code, nicht ueber die ganze Breite gestreckt
        Center(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
            child: QrImageView(
                key: const ValueKey('tv-anmelde-qr'), data: c.adresse, size: 230, padding: EdgeInsets.zero, semanticsLabel: 'Anmelde-QR für das Handy'),
          ),
        ),
        const SizedBox(height: 16),
        SelectableText(c.benutzerCode,
            key: const ValueKey('tv-anmelde-code'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.bold, letterSpacing: 3, fontFamily: 'monospace')),
        const SizedBox(height: 6),
        Text(_ohneSchema(c.adresse), textAlign: TextAlign.center, style: TextStyle(color: f.hell, fontSize: 15)),
        const SizedBox(height: 6),
        Text('gültig noch $m:${s.toString().padLeft(2, '0')}', textAlign: TextAlign.center, style: TextStyle(color: f.hell, fontSize: 14)),
      ]);
    } else if (_holt) {
      teile.add(const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator(color: Colors.white))));
    } else {
      teile.addAll([
        Text(_meldung ?? '', textAlign: TextAlign.center, style: TextStyle(color: f.fehler, fontSize: 17)),
        const SizedBox(height: 20),
        FilledButton(
          key: const ValueKey('tv-anmelde-neu'),
          autofocus: true,
          onPressed: () => _holen(vonHand: true),
          style: FilledButton.styleFrom(
            backgroundColor: f.knopf,
            foregroundColor: Colors.white,
            minimumSize: const Size(0, 64),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Colors.white, width: 1.2)),
          ),
          child: const Text('Neuen Code holen', style: TextStyle(fontSize: 20)),
        ),
      ]);
    }
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: f.knopfDunkel.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: f.rahmen, width: 2),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Mit dem Handy anmelden', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 16),
        ...teile,
      ]),
    );
  }
}
