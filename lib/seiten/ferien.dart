// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:rosenweg_basis/rosenweg_basis.dart';

import '../daten.dart';
import '../format.dart';
import '../steuerung.dart';
import '../tv_api.dart';

/// Playlist fuer Smart-TV, VLC und TiviMate, und die Ferien-Zugaenge
/// (wie tv.html "Externer Zugriff / Ferien-Playlist"): Zugang erstellen,
/// Adresse kopieren, QR-Code, verlaengern (30 Tage), loeschen. Die Zugaenge
/// gelten fuer fremde Player; die App selbst schaut unterwegs angemeldet
/// ueber den Streamer und braucht keinen. Auf geteilten Telefonen gibt es
/// diese Seite nicht.
class FerienSeite extends StatefulWidget {
  const FerienSeite({super.key, required this.dienste});
  final TvDienste dienste;

  @override
  State<FerienSeite> createState() => _FerienSeiteState();
}

class _FerienSeiteState extends State<FerienSeite> {
  List<FerienZugang>? _zugaenge;
  String _basis = streamerBasis;
  Object? _fehler;
  final _bezeichnung = TextEditingController();
  bool _arbeitet = false;

  TvApi get _api => widget.dienste.api;

  @override
  void initState() {
    super.initState();
    _laden();
  }

  @override
  void dispose() {
    _bezeichnung.dispose();
    super.dispose();
  }

  Future<void> _laden() async {
    setState(() => _fehler = null);
    try {
      final r = await _api.ferienZugaenge();
      if (mounted) {
        setState(() {
          _zugaenge = r.zugaenge;
          _basis = r.basis;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _fehler = e);
    }
  }

  Future<void> _tun(Future<void> Function() f, String meldung) async {
    setState(() => _arbeitet = true);
    try {
      await f();
      await _laden();
      if (mounted) zeigeMeldung(context, meldung);
    } catch (e) {
      if (mounted) zeigeMeldung(context, fehlerText(e), fehler: true);
    }
    if (mounted) setState(() => _arbeitet = false);
  }

  Future<void> _erstellen() async {
    final b = _bezeichnung.text;
    await _tun(() => _api.ferienErstellen(b), 'Zugang erstellt.');
    _bezeichnung.clear();
  }

  Future<void> _kopieren(String text, String was) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) zeigeMeldung(context, '$was kopiert.');
  }

  void _qr(String titel, String url) {
    showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(titel),
        content: SizedBox(
          width: 280,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              color: Colors.white,
              padding: const EdgeInsets.all(12),
              // lokal erzeugt: die Adresse enthaelt den Zugang und geht an niemanden
              child: QrImageView(data: url, size: 232, backgroundColor: Colors.white),
            ),
            const SizedBox(height: 8),
            const Text('Mit der Kamera des anderen Geräts scannen und die Adresse im Player einfügen.', textAlign: TextAlign.center),
          ]),
        ),
        actions: [FilledButton(autofocus: true, onPressed: () => Navigator.pop(c), child: const Text('Schliessen'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final zugaenge = _zugaenge;
    final jetzt = DateTime.now();
    return RefreshIndicator(
      onRefresh: _laden,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        Abschnitt(
          titel: 'Playlist für Smart-TV, VLC, TiviMate',
          symbol: Icons.playlist_play,
          erklaerung: 'Alle Sender als Liste für fremde Player. Die Adressen laufen nur im Hausnetz.',
          kind: Column(children: [
            ListTile(
              title: const Text('Playlist-Adresse'),
              subtitle: Text(_api.playlistUrl),
              trailing: Wrap(children: [
                IconButton(tooltip: 'Adresse kopieren', onPressed: () => _kopieren(_api.playlistUrl, 'Adresse'), icon: const Icon(Icons.copy)),
                IconButton(tooltip: 'QR-Code zeigen', onPressed: () => _qr('Playlist', _api.playlistUrl), icon: const Icon(Icons.qr_code_2)),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        Abschnitt(
          titel: 'Ferien-Zugänge',
          symbol: Icons.luggage_outlined,
          erklaerung: 'Damit schaust du unterwegs in einem fremden Player (TiviMate, VLC). '
              'Jeder Zugang gilt 30 Tage und lässt sich verlängern. Die Adresse ist wie ein Schlüssel: nicht weitergeben. '
              'In dieser App brauchst du keinen Zugang, sie schaut unterwegs angemeldet über den Streamer.',
          kind: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                TextField(
                  controller: _bezeichnung,
                  maxLength: 60,
                  decoration: const InputDecoration(labelText: 'Bezeichnung (z. B. iPad Ferien)', counterText: ''),
                  onSubmitted: (_) => _erstellen(),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    onPressed: _arbeitet ? null : _erstellen,
                    icon: const Icon(Icons.add),
                    label: const Text('Zugang erstellen'),
                  ),
                ),
              ]),
            ),
            if (_fehler != null)
              FehlerAnzeige(text: fehlerText(_fehler!), nochmals: _laden)
            else if (zugaenge == null)
              const Padding(padding: EdgeInsets.all(24), child: LadeAnzeige())
            else if (zugaenge.isEmpty)
              const Padding(padding: EdgeInsets.all(16), child: Text('Noch kein Zugang.'))
            else
              for (final z in zugaenge) _ZugangZeile(z: z, basis: _basis, jetzt: jetzt, arbeitet: _arbeitet, kopieren: _kopieren, qr: _qr, tun: _tun, api: _api),
          ]),
        ),
      ]),
    );
  }
}

class _ZugangZeile extends StatelessWidget {
  const _ZugangZeile({required this.z, required this.basis, required this.jetzt, required this.arbeitet, required this.kopieren, required this.qr, required this.tun, required this.api});
  final FerienZugang z;
  final String basis;
  final DateTime jetzt;
  final bool arbeitet;
  final Future<void> Function(String text, String was) kopieren;
  final void Function(String titel, String url) qr;
  final Future<void> Function(Future<void> Function() f, String meldung) tun;
  final TvApi api;

  @override
  Widget build(BuildContext context) {
    final url = TvApi.ferienPlaylist(basis, z.token);
    final aus = z.abgelaufen(jetzt);
    final t = Theme.of(context);
    final teile = [
      if (z.erstellt != null) 'erstellt ${datum(z.erstellt!)}',
      if (z.laeuftAb != null) '${aus ? 'abgelaufen' : 'läuft ab'} ${datum(z.laeuftAb!)}',
      z.zuletzt != null ? 'zuletzt genutzt ${datum(z.zuletzt!)}' : 'noch nie genutzt',
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(z.bezeichnung, style: t.textTheme.titleMedium?.copyWith(color: aus ? t.hintColor : null)),
        Text(teile.join(' · '), style: t.textTheme.bodySmall?.copyWith(color: t.hintColor)),
        Wrap(children: [
          IconButton(tooltip: 'Adresse kopieren', onPressed: aus ? null : () => kopieren(url, 'Adresse'), icon: const Icon(Icons.copy)),
          IconButton(tooltip: 'QR-Code zeigen', onPressed: aus ? null : () => qr(z.bezeichnung, url), icon: const Icon(Icons.qr_code_2)),
          IconButton(
            tooltip: 'Um 30 Tage verlängern',
            onPressed: arbeitet ? null : () => tun(() => api.ferienVerlaengern(z.id), 'Zugang verlängert.'),
            icon: const Icon(Icons.update),
          ),
          IconButton(
            tooltip: 'Zugang löschen',
            onPressed: arbeitet
                ? null
                : () async {
                    if (await frage(context, 'Zugang löschen?', '«${z.bezeichnung}» funktioniert danach nicht mehr.', ja: 'Löschen', gefaehrlich: true)) {
                      await tun(() => api.ferienLoeschen(z.id), 'Zugang gelöscht.');
                    }
                  },
            icon: const Icon(Icons.delete_outline),
          ),
        ]),
        const Divider(height: 1),
      ]),
    );
  }
}
