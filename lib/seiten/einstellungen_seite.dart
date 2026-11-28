// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/material.dart';
import 'package:rosenweg_basis/rosenweg_basis.dart';

import '../einstellungen.dart';
import '../modell.dart';
import '../steuerung.dart';
import 'pin.dart';

/// Weg und Qualitaet, dazu die Kindersicherung (PIN je Geraet, lokal).
/// Auf einem geteilten Telefon aendert nur Technik/Praesident die
/// Kindersicherung; die PIN gilt dann fuer das Telefon, nicht fuer die Person.
class EinstellungenSeite extends StatefulWidget {
  const EinstellungenSeite({super.key, required this.sitzung, required this.dienste, required this.modell});
  final RosenwegSitzung sitzung;
  final TvDienste dienste;
  final TvModell modell;

  @override
  State<EinstellungenSeite> createState() => _EinstellungenSeiteState();
}

class _EinstellungenSeiteState extends State<EinstellungenSeite> {
  bool? _darfSperre;
  bool? _imHaus;

  TvEinstellungen get _e => widget.dienste.einstellungen;

  @override
  void initState() {
    super.initState();
    // rechte.laden() meldet sofort: nicht mitten im Aufbau
    WidgetsBinding.instance.addPostFrameCallback((_) => _pruefen());
  }

  Future<void> _pruefen() async {
    var darf = true;
    if (widget.sitzung.geteiltesTelefon) {
      try {
        darf = (await widget.sitzung.rechte.laden()).alles;
      } catch (_) {
        darf = false;
      }
    }
    bool? haus;
    try {
      haus = await widget.dienste.imHaus();
    } catch (_) {}
    if (mounted) {
      setState(() {
        _darfSperre = darf;
        _imHaus = haus;
      });
    }
  }

  Future<void> _pinSetzen() async {
    // Eine bestehende PIN zuerst bestaetigen
    if (_e.pinGesetzt && !await pinFragen(context, _e, titel: 'Aktuelle PIN')) return;
    if (!mounted) return;
    final neu = await pinNeu(context);
    if (neu == null) return;
    await _e.pinSetzen(neu);
    if (mounted) zeigeMeldung(context, 'PIN gespeichert.');
  }

  Future<void> _pinEntfernen() async {
    if (!await pinFragen(context, _e, titel: 'PIN eingeben')) return;
    if (!mounted) return;
    if (!await frage(context, 'Kindersicherung ausschalten?', 'Die PIN und alle Sperren werden gelöscht.', ja: 'Ausschalten', gefaehrlich: true)) return;
    await _e.pinEntfernen();
  }

  Future<void> _gruppeSperren(String g, bool sperren) async {
    await _e.gruppeSperren(g, sperren);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([_e, widget.modell]),
        builder: (context, _) {
          final darf = _darfSperre ?? true;
          return ListView(padding: const EdgeInsets.all(16), children: [
            Abschnitt(
              titel: 'Wo und wie du schaust',
              symbol: Icons.router_outlined,
              kind: Column(children: [
                ListTile(
                  leading: Icon(_imHaus == true ? Icons.home : Icons.public),
                  title: Text(_imHaus == null ? 'Netz wird geprüft …' : _imHaus! ? 'Du bist im Haus' : 'Du bist unterwegs'),
                  subtitle: Text(_imHaus == true
                      ? 'Die Sender kommen direkt aus dem Hausnetz, in voller Qualität.'
                      : 'Die Sender kommen über den Streamer; das braucht Daten (Mobilfunk beachten).'),
                ),
                RadioGroup<WegWahl>(
                  groupValue: _e.weg,
                  onChanged: (w) => w == null ? null : _e.wegWaehlen(w),
                  child: Column(children: [
                    for (final w in WegWahl.values) RadioListTile<WegWahl>(value: w, title: Text(w.text)),
                  ]),
                ),
                const Divider(height: 1),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Align(alignment: Alignment.centerLeft, child: Text('Qualität über den Streamer')),
                ),
                RadioGroup<Qualitaet>(
                  groupValue: _e.qualitaet,
                  onChanged: (q) => q == null ? null : _e.qualitaetWaehlen(q),
                  child: Column(children: [
                    for (final q in Qualitaet.values) RadioListTile<Qualitaet>(value: q, title: Text(q.text)),
                  ]),
                ),
              ]),
            ),
            const SizedBox(height: 12),
            Abschnitt(
              titel: 'Kindersicherung',
              symbol: Icons.child_care,
              erklaerung: 'Optional: eine PIN für Sender und Gruppen. Sie gilt nur auf diesem Gerät und wird nirgends sonst gespeichert.',
              kind: Column(children: [
                if (!darf)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Hinweis('Auf diesem geteilten Telefon richtet die Technik die Kindersicherung ein.'),
                  ),
                if (darf) ...[
                  ListTile(
                    leading: Icon(_e.pinGesetzt ? Icons.lock : Icons.lock_open),
                    title: Text(_e.pinGesetzt ? 'PIN ändern' : 'PIN setzen'),
                    subtitle: Text(_e.pinGesetzt ? 'Kindersicherung ist an.' : 'Kindersicherung ist aus.'),
                    onTap: _pinSetzen,
                  ),
                  if (_e.pinGesetzt) ...[
                    ListTile(leading: const Icon(Icons.lock_reset), title: const Text('Kindersicherung ausschalten'), onTap: _pinEntfernen),
                    const Padding(
                      padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text('Gesperrte Gruppen: wer sie schauen will, gibt die PIN ein. '
                            'Einen einzelnen Sender sperrst du in der Liste mit langem Drücken oder im Programm.'),
                      ),
                    ),
                    for (final g in widget.modell.gruppen)
                      SwitchListTile(
                        title: Text(g),
                        secondary: Icon(_e.gesperrteGruppen.contains(g) ? Icons.lock : Icons.lock_open),
                        value: _e.gesperrteGruppen.contains(g),
                        onChanged: (v) => _gruppeSperren(g, v),
                      ),
                    if (_e.gesperrteSender.isNotEmpty)
                      ListTile(
                        leading: const Icon(Icons.tv_off),
                        title: Text('${_e.gesperrteSender.length} einzelne${_e.gesperrteSender.length == 1 ? 'r Sender' : ' Sender'} gesperrt'),
                        subtitle: Text([
                          for (final s in widget.modell.sender)
                            if (_e.gesperrteSender.contains(s.id)) s.name,
                        ].join(', ')),
                      ),
                  ],
                ],
              ]),
            ),
          ]);
        },
      );
}
