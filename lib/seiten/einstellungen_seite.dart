// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:material_ui/material_ui.dart';
import 'package:rosenweg_basis/rosenweg_basis.dart';

import '../einstellungen.dart';
import '../modell.dart';
import '../steuerung.dart';
import 'pin.dart';

/// Abschnitte der App auf der Einstellungsseite der Basis (Konto-Menue →
/// „Einstellungen“, docs/ueber-und-einstellungen.md der Basis): Weg und
/// Qualitaet, dazu die Kindersicherung (PIN je Geraet, lokal).
List<Widget> tvEinstellungen({required TvDienste dienste, required TvModell modell}) => [
      WegAbschnitt(dienste: dienste),
      KindersicherungAbschnitt(dienste: dienste, modell: modell),
    ];

/// Wo und wie geschaut wird: im Haus direkt oder ueber den Streamer.
class WegAbschnitt extends StatefulWidget {
  const WegAbschnitt({super.key, required this.dienste});
  final TvDienste dienste;

  @override
  State<WegAbschnitt> createState() => _WegAbschnittState();
}

class _WegAbschnittState extends State<WegAbschnitt> {
  bool? _imHaus;

  TvEinstellungen get _e => widget.dienste.einstellungen;

  @override
  void initState() {
    super.initState();
    // rechte.laden() meldet sofort: nicht mitten im Aufbau
    WidgetsBinding.instance.addPostFrameCallback((_) => _pruefen());
  }

  Future<void> _pruefen() async {
    bool? haus;
    try {
      haus = await widget.dienste.imHaus();
    } catch (_) {}
    if (mounted) setState(() => _imHaus = haus);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _e,
        builder: (context, _) => EinstellungsAbschnitt(
          titel: 'Wo und wie Sie schauen',
          symbol: Icons.router_outlined,
          zeilen: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(_imHaus == true ? Icons.home : Icons.public),
              title: Text(_imHaus == null ? 'Netz wird geprüft …' : _imHaus! ? 'Sie sind im Haus' : 'Sie sind unterwegs'),
              subtitle: Text(_imHaus == true
                  ? 'Die Sender kommen direkt aus dem Hausnetz, in voller Qualität.'
                  : 'Die Sender kommen über den Streamer; das braucht Daten (Mobilfunk beachten).'),
            ),
            EinstellungsAuswahl<WegWahl>(
              titel: 'Weg',
              wert: _e.weg,
              optionen: {for (final w in WegWahl.values) w: w.text},
              onChanged: _e.wegWaehlen,
            ),
            EinstellungsAuswahl<Qualitaet>(
              titel: 'Qualität über den Streamer',
              wert: _e.qualitaet,
              optionen: {for (final q in Qualitaet.values) q: q.text},
              onChanged: _e.qualitaetWaehlen,
            ),
          ],
        ),
      );
}

/// Kindersicherung: PIN setzen, aendern, ausschalten; Gruppen sperren.
class KindersicherungAbschnitt extends StatelessWidget {
  const KindersicherungAbschnitt({super.key, required this.dienste, required this.modell});
  final TvDienste dienste;
  final TvModell modell;

  TvEinstellungen get _e => dienste.einstellungen;

  Future<void> _pinSetzen(BuildContext context) async {
    // Eine bestehende PIN zuerst bestaetigen
    if (_e.pinGesetzt && !await pinFragen(context, _e, titel: 'Aktuelle PIN')) return;
    if (!context.mounted) return;
    final neu = await pinNeu(context);
    if (neu == null) return;
    await _e.pinSetzen(neu);
    if (context.mounted) zeigeMeldung(context, 'PIN gespeichert.');
  }

  Future<void> _pinEntfernen(BuildContext context) async {
    if (!await pinFragen(context, _e, titel: 'PIN eingeben')) return;
    if (!context.mounted) return;
    if (!await frage(context, 'Kindersicherung ausschalten?', 'Die PIN und alle Sperren werden gelöscht.', ja: 'Ausschalten', gefaehrlich: true)) return;
    await _e.pinEntfernen();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([_e, modell]),
        builder: (context, _) => EinstellungsAbschnitt(
          titel: 'Kindersicherung',
          symbol: Icons.child_care,
          erklaerung: 'Optional: eine PIN für Sender und Gruppen. Sie gilt nur auf diesem Gerät und wird nirgends sonst gespeichert.',
          zeilen: [
            EinstellungsLink(
              titel: _e.pinGesetzt ? 'PIN ändern' : 'PIN setzen',
              untertitel: _e.pinGesetzt ? 'Kindersicherung ist an.' : 'Kindersicherung ist aus.',
              symbol: _e.pinGesetzt ? Icons.lock : Icons.lock_open,
              onTap: () => _pinSetzen(context),
            ),
            if (_e.pinGesetzt) ...[
              EinstellungsLink(
                titel: 'Kindersicherung ausschalten',
                symbol: Icons.lock_reset,
                onTap: () => _pinEntfernen(context),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(0, 12, 0, 4),
                child: Text('Gesperrte Gruppen: wer sie schauen will, gibt die PIN ein. '
                    'Einen einzelnen Sender sperren Sie in der Liste mit langem Drücken oder im Programm.'),
              ),
              for (final g in modell.gruppen)
                EinstellungsSchalter(
                  titel: g,
                  symbol: _e.gesperrteGruppen.contains(g) ? Icons.lock : Icons.lock_open,
                  wert: _e.gesperrteGruppen.contains(g),
                  onChanged: (v) => _e.gruppeSperren(g, v),
                ),
              if (_e.gesperrteSender.isNotEmpty)
                EinstellungsWert(
                  titel: '${_e.gesperrteSender.length} einzelne${_e.gesperrteSender.length == 1 ? 'r Sender' : ' Sender'} gesperrt',
                  wert: [
                    for (final s in modell.sender)
                      if (_e.gesperrteSender.contains(s.id)) s.name,
                  ].join(', '),
                ),
            ],
          ],
        ),
      );
}
