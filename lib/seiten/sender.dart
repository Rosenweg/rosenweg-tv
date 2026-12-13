// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:rosenweg_basis/rosenweg_basis.dart';

import '../daten.dart';
import '../format.dart';
import '../modell.dart';
import '../steuerung.dart';
import '../tv_modus.dart';
import 'pin.dart';
import 'player.dart';
import 'programm.dart';

/// Senderliste: Suche, Gruppen, Jetzt/Danach. Antippen = schauen.
class SenderSeite extends StatefulWidget {
  const SenderSeite({super.key, required this.sitzung, required this.dienste, required this.modell});
  final RosenwegSitzung sitzung;
  final TvDienste dienste;
  final TvModell modell;

  @override
  State<SenderSeite> createState() => _SenderSeiteState();
}

class _SenderSeiteState extends State<SenderSeite> {
  final _suche = TextEditingController();
  String _gruppe = '';

  @override
  void dispose() {
    _suche.dispose();
    super.dispose();
  }

  List<Sender> _gefiltert() {
    final q = _suche.text.trim().toLowerCase();
    return [
      for (final s in widget.modell.sender)
        if ((_gruppe.isEmpty || s.gruppe == _gruppe) && (q.isEmpty || s.name.toLowerCase().contains(q))) s,
    ];
  }

  void _schauen(List<Sender> liste, Sender s) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => TvRahmen(
        child: PlayerSeite(sitzung: widget.sitzung, dienste: widget.dienste, modell: widget.modell, liste: liste, start: liste.indexOf(s)),
      ),
    ));
  }

  void _programm(Sender s, List<Sender> liste) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => TvRahmen(
        child: ProgrammSeite(
          sender: s,
          dienste: widget.dienste,
          schauen: () {
            Navigator.of(context).pop();
            _schauen(liste, s);
          },
        ),
      ),
    ));
  }

  Future<void> _sperrenUmschalten(Sender s) async {
    final e = widget.dienste.einstellungen;
    if (!e.pinGesetzt) {
      zeigeMeldung(context, 'Zuerst unter «Einstellungen» eine PIN setzen.');
      return;
    }
    if (!await pinFragen(context, e)) return;
    await e.senderSperren(s.id, !e.gesperrteSender.contains(s.id));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([widget.modell, widget.dienste.einstellungen]),
        builder: (context, _) {
          final m = widget.modell;
          if (m.fehler != null && m.sender.isEmpty) {
            return FehlerAnzeige(text: m.fehler is String ? m.fehler! as String : fehlerText(m.fehler!), nochmals: m.laden);
          }
          if (!m.geladen) return const LadeAnzeige(text: 'Sender werden geladen …');
          final liste = _gefiltert();
          final jetzt = DateTime.now();
          return Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              // Fernbedienung: Auf/Ab verlassen das Suchfeld (sonst bewegt ein
              // einzeiliges Textfeld nur den Cursor und der Fokus sitzt fest).
              // Links/Rechts nur bei leerem Feld, sonst bleibt der Cursor bedienbar.
              child: Shortcuts(
                shortcuts: {
                  const SingleActivator(LogicalKeyboardKey.arrowDown): const DirectionalFocusIntent(TraversalDirection.down),
                  const SingleActivator(LogicalKeyboardKey.arrowUp): const DirectionalFocusIntent(TraversalDirection.up),
                  if (_suche.text.isEmpty) ...{
                    const SingleActivator(LogicalKeyboardKey.arrowLeft): const DirectionalFocusIntent(TraversalDirection.left),
                    const SingleActivator(LogicalKeyboardKey.arrowRight): const DirectionalFocusIntent(TraversalDirection.right),
                  },
                },
                child: TextField(
                  controller: _suche,
                  decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Sender suchen', border: OutlineInputBorder()),
                  textInputAction: TextInputAction.search,
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ),
            SizedBox(
              height: TvModus.fernseher ? 64 : 52,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  for (final g in ['', ...m.gruppen])
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                      child: ChoiceChip(
                        label: Text(g.isEmpty ? 'Alle' : g),
                        selected: _gruppe == g,
                        onSelected: (_) => setState(() => _gruppe = g),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: m.laden,
                child: liste.isEmpty
                    ? ListView(children: const [Padding(padding: EdgeInsets.all(32), child: Center(child: Text('Kein Sender gefunden.')))])
                    : ListView.builder(
                        itemCount: liste.length,
                        itemBuilder: (_, i) => _Zeile(
                          sender: liste[i],
                          // Fernseher: die Fernbedienung beginnt gleich in der Liste
                          autofokus: i == 0 && TvModus.fernseher,
                          jetzt: m.von(liste[i]),
                          zeit: jetzt,
                          gesperrt: widget.dienste.einstellungen.gesperrt(liste[i]),
                          onTap: () => _schauen(liste, liste[i]),
                          onProgramm: () => _programm(liste[i], liste),
                          onSperren: () => _sperrenUmschalten(liste[i]),
                        ),
                      ),
              ),
            ),
          ]);
        },
      );
}

class _Zeile extends StatelessWidget {
  const _Zeile({
    required this.sender,
    required this.autofokus,
    required this.jetzt,
    required this.zeit,
    required this.gesperrt,
    required this.onTap,
    required this.onProgramm,
    required this.onSperren,
  });
  final Sender sender;
  final bool autofokus;
  final JetztDanach? jetzt;
  final DateTime zeit;
  final bool gesperrt;
  final VoidCallback onTap;
  final VoidCallback onProgramm;
  final VoidCallback onSperren;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final laeuft = jetzt?.jetzt != null && jetzt!.jetzt!.laeuft(zeit) ? jetzt!.jetzt : null;
    final danach = laeuft != null ? jetzt?.danach : (jetzt?.danach ?? jetzt?.jetzt);
    return FokusKachel(
      autofocus: autofokus,
      onTap: onTap,
      onLongPress: onSperren,
      semantik: '${sender.name}${laeuft != null ? ', jetzt ${laeuft.titel}' : ''}',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(children: [
          SizedBox(width: 30, child: Text('${sender.nr}', style: t.textTheme.labelMedium?.copyWith(color: t.hintColor), textAlign: TextAlign.right)),
          const SizedBox(width: 10),
          _Logo(sender.logo),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(child: Text(sender.name, style: t.textTheme.titleMedium, overflow: TextOverflow.ellipsis)),
                if (gesperrt) const Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.lock, size: 18)),
              ]),
              if (laeuft != null) ...[
                Text(laeuft.titel, maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 4),
                LinearProgressIndicator(value: laeuft.fortschritt(zeit), minHeight: 4),
              ],
              if (danach != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text('${laeuft != null ? 'Danach' : 'Ab ${uhrzeit(danach.start)}'}: ${danach.titel}',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.bodySmall?.copyWith(color: t.hintColor)),
                ),
              if (laeuft == null && danach == null) Text(sender.gruppe, style: t.textTheme.bodySmall?.copyWith(color: t.hintColor)),
            ]),
          ),
          if (sender.tvg.isNotEmpty)
            IconButton(
              tooltip: 'Programm von ${sender.name}',
              iconSize: TvModus.fernseher ? 36 : 28,
              onPressed: onProgramm,
              icon: const Icon(Icons.calendar_view_day_outlined),
            ),
        ]),
      ),
    );
  }
}

class _Logo extends StatelessWidget {
  const _Logo(this.url);
  final String url;

  @override
  Widget build(BuildContext context) {
    final g = TvModus.fernseher ? 64.0 : 52.0;
    return Container(
      width: g,
      height: g,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.black12)),
      child: url.isEmpty
          ? const Icon(Icons.tv, color: Colors.black38)
          : Image.network(url, fit: BoxFit.contain, errorBuilder: (_, _, _) => const Icon(Icons.tv, color: Colors.black38)),
    );
  }
}
