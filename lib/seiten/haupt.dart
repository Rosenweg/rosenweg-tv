// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:material_ui/material_ui.dart';
import 'package:rosenweg_basis/rosenweg_basis.dart';

import '../einstellungen.dart';
import '../modell.dart';
import '../steuerung.dart';
import '../tv_api.dart';
import '../tv_modus.dart';
import '../wiedergabe.dart';
import 'einstellungen_seite.dart';
import 'ferien.dart';
import 'sender.dart';

/// Die App nach der Anmeldung: Sender und Ferien-Zugaenge; die Einstellungen
/// stehen im Konto-Menue. Das Geruest aus rosenweg_basis legt die
/// Bereiche auf dem Handy unten und am Desktop und Fernseher links ab.
class Haupt extends StatefulWidget {
  const Haupt({super.key, required this.sitzung, this.dienste});
  final RosenwegSitzung sitzung;

  /// Nur fuer Tests und die Attrappe; sonst echte Dienste.
  final TvDienste? dienste;

  @override
  State<Haupt> createState() => _HauptState();
}

class _HauptState extends State<Haupt> {
  TvDienste? _dienste;
  TvModell? _modell;
  Object? _fehler;

  @override
  void initState() {
    super.initState();
    _vorbereiten();
  }

  Future<void> _vorbereiten() async {
    try {
      var d = widget.dienste;
      if (d == null) {
        final e = TvEinstellungen(await AppSpeicher.app());
        await e.laden();
        d = TvDienste(
          api: TvApi(widget.sitzung.api, apiBasis: widget.sitzung.app.konfig.api),
          einstellungen: e,
          wiedergabeBauen: MediaKitWiedergabe.new,
        );
      }
      final m = TvModell(d);
      if (!mounted) return;
      setState(() {
        _dienste = d;
        _modell = m;
      });
      m.laden();
    } catch (e) {
      if (mounted) setState(() => _fehler = e);
    }
  }

  @override
  void dispose() {
    _modell?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sitzung = widget.sitzung;
    final app = sitzung.app;
    final d = _dienste, m = _modell;
    return TvRahmen(
      child: RosenwegGeruest(
        titel: Text(app.name),
        logo: Padding(
          padding: const EdgeInsets.all(10),
          child: Image.asset('assets/logo/rosenweg-tv-klein.png', semanticLabel: 'Logo'),
        ),
        // Konto-Menue der Basis: Einstellungen (Weg, Qualitaet, Kindersicherung), Über, Abmelden
        sitzung: sitzung,
        einstellungen: (_) => d == null || m == null ? const [LadeAnzeige()] : tvEinstellungen(dienste: d, modell: m),
        // Die Liste braucht Breite fuer Logo, Titel und Programm: am Fernseher gross
        maxBreite: TvModus.fernseher ? 1100 : RosenwegInhalt.standardBreite,
        ziele: [
          GeruestZiel(
            titel: 'Sender',
            symbol: Icons.tv_outlined,
            gewaehltSymbol: Icons.tv,
            seite: (_) => _fehler != null
                ? FehlerAnzeige(text: fehlerText(_fehler!))
                : d == null || m == null
                    ? const LadeAnzeige()
                    : SenderSeite(sitzung: sitzung, dienste: d, modell: m),
          ),
          GeruestZiel(
            titel: 'Ferien',
            symbol: Icons.luggage_outlined,
            gewaehltSymbol: Icons.luggage,
            seite: (_) => d == null ? const LadeAnzeige() : FerienSeite(dienste: d),
          ),
        ],
      ),
    );
  }
}
