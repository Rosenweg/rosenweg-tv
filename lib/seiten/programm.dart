// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:material_ui/material_ui.dart';
import 'package:rosenweg_basis/rosenweg_basis.dart';

import '../daten.dart';
import '../format.dart';
import '../steuerung.dart';
import '../tv_modus.dart';
import 'pin.dart';

/// Programm eines Senders fuer 7 Tage, nach Tagen gegliedert. Antippen klappt
/// die Beschreibung auf.
class ProgrammSeite extends StatefulWidget {
  const ProgrammSeite({super.key, required this.sender, required this.dienste, this.schauen});
  final Sender sender;
  final TvDienste dienste;

  /// "Ansehen" (null = Knopf fehlt, z. B. wenn die Seite aus dem Player kommt).
  final VoidCallback? schauen;

  @override
  State<ProgrammSeite> createState() => _ProgrammSeiteState();
}

class _ProgrammSeiteState extends State<ProgrammSeite> {
  List<Sendung>? _sendungen;
  Object? _fehler;

  @override
  void initState() {
    super.initState();
    _laden();
  }

  Future<void> _laden() async {
    setState(() {
      _fehler = null;
      _sendungen = null;
    });
    if (widget.sender.tvg.isEmpty) {
      setState(() => _sendungen = const []);
      return;
    }
    try {
      final jetzt = DateTime.now();
      final l = await widget.dienste.api.programm(widget.sender.tvg, von: jetzt, bis: jetzt.add(const Duration(days: 7)));
      if (mounted) setState(() => _sendungen = l);
    } catch (e) {
      if (mounted) setState(() => _fehler = e);
    }
  }

  Future<void> _sperren() async {
    final e = widget.dienste.einstellungen;
    if (!await pinFragen(context, e)) return;
    await e.senderSperren(widget.sender.id, !e.gesperrteSender.contains(widget.sender.id));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.dienste.einstellungen;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.sender.name),
        actions: [
          if (e.pinGesetzt)
            IconButton(
              tooltip: e.gesperrteSender.contains(widget.sender.id) ? 'Sender freigeben' : 'Sender mit PIN sperren',
              onPressed: _sperren,
              icon: Icon(e.gesperrteSender.contains(widget.sender.id) ? Icons.lock : Icons.lock_open),
            ),
          if (widget.schauen != null)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilledButton.icon(onPressed: widget.schauen, icon: const Icon(Icons.play_arrow), label: const Text('Ansehen')),
            ),
        ],
      ),
      body: _body(),
    );
  }

  Widget _body() {
    if (_fehler != null) return FehlerAnzeige(text: fehlerText(_fehler!), nochmals: _laden);
    final l = _sendungen;
    if (l == null) return const LadeAnzeige(text: 'Programm wird geladen …');
    if (l.isEmpty) {
      return const Center(
        child: Padding(padding: EdgeInsets.all(24), child: Text('Für diesen Sender gibt es kein Programm.', textAlign: TextAlign.center)),
      );
    }
    final jetzt = DateTime.now();
    final eintraege = <Widget>[];
    String? tag;
    for (final s in l) {
      final t = tagText(s.start, jetzt);
      if (t != tag) {
        tag = t;
        eintraege.add(Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
          child: Text(t, style: Theme.of(context).textTheme.titleLarge),
        ));
      }
      eintraege.add(_SendungZeile(sendung: s, jetzt: jetzt));
    }
    return RefreshIndicator(onRefresh: _laden, child: ListView(children: [...eintraege, const SizedBox(height: 24)]));
  }
}

class _SendungZeile extends StatefulWidget {
  const _SendungZeile({required this.sendung, required this.jetzt});
  final Sendung sendung;
  final DateTime jetzt;

  @override
  State<_SendungZeile> createState() => _SendungZeileState();
}

class _SendungZeileState extends State<_SendungZeile> {
  bool _offen = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.sendung;
    final t = Theme.of(context);
    final laeuft = s.laeuft(widget.jetzt);
    final text = s.beschreibung.trim();
    return FokusKachel(
      onTap: text.isEmpty ? null : () => setState(() => _offen = !_offen),
      semantik: '${uhrzeit(s.start)} ${s.titel}',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: TvModus.fernseher ? 112 : 92, child: Text(zeitraum(s.start, s.ende), style: t.textTheme.bodyMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]))),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(child: Text(s.titel, style: t.textTheme.titleMedium)),
                if (laeuft)
                  Container(
                    margin: const EdgeInsets.only(left: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(color: t.colorScheme.primary, borderRadius: BorderRadius.circular(10)),
                    child: Text('Läuft', style: TextStyle(color: t.colorScheme.onPrimary, fontSize: 12)),
                  ),
              ]),
              if (s.untertitel.isNotEmpty) Text(s.untertitel, style: t.textTheme.bodyMedium?.copyWith(color: t.hintColor)),
              if (laeuft)
                Padding(padding: const EdgeInsets.only(top: 4), child: LinearProgressIndicator(value: s.fortschritt(widget.jetzt), minHeight: 4)),
              if (_offen && text.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(text)),
            ]),
          ),
          if (text.isNotEmpty) Icon(_offen ? Icons.expand_less : Icons.expand_more),
        ]),
      ),
    );
  }
}
