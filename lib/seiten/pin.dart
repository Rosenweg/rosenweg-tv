// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:rosenweg_basis/rosenweg_basis.dart';

import '../einstellungen.dart';

/// Fragt die PIN der Kindersicherung. true = stimmt (oder keine gesetzt).
/// Nach zu vielen falschen Eingaben sagt der Dialog, wie lange es ruht.
Future<bool> pinFragen(BuildContext context, TvEinstellungen e, {String titel = 'PIN eingeben'}) async {
  if (!e.pinGesetzt) return true;
  final r = await showDialog<bool>(
    context: context,
    builder: (_) => _PinFrage(e: e, titel: titel),
  );
  return r ?? false;
}

class _PinFrage extends StatefulWidget {
  const _PinFrage({required this.e, required this.titel});
  final TvEinstellungen e;
  final String titel;

  @override
  State<_PinFrage> createState() => _PinFrageState();
}

class _PinFrageState extends State<_PinFrage> {
  final _text = TextEditingController();
  String? _fehler;
  bool _prueft = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _pruefen() async {
    final warte = widget.e.wartezeit;
    if (warte != null) {
      setState(() => _fehler = 'Zu viele falsche Eingaben. Bitte noch ${warte.inSeconds + 1} Sekunden warten.');
      return;
    }
    setState(() => _prueft = true);
    final ok = await widget.e.pinPruefen(_text.text);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
      return;
    }
    final w = widget.e.wartezeit;
    setState(() {
      _prueft = false;
      _text.clear();
      _fehler = w != null ? 'Zu viele falsche Eingaben. Bitte ${w.inSeconds + 1} Sekunden warten.' : 'Die PIN stimmt nicht.';
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.titel),
        content: SizedBox(
          width: 360,
          child: TextField(
            controller: _text,
            autofocus: true,
            obscureText: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(8)],
            decoration: InputDecoration(labelText: 'PIN', errorText: _fehler),
            onSubmitted: (_) => _pruefen(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Abbrechen')),
          FilledButton(onPressed: _prueft ? null : _pruefen, child: const Text('Weiter')),
        ],
      );
}

/// Neue PIN setzen (zweimal eingeben). null = abgebrochen.
Future<String?> pinNeu(BuildContext context) => showDialog<String>(context: context, builder: (_) => const _PinNeu());

class _PinNeu extends StatefulWidget {
  const _PinNeu();

  @override
  State<_PinNeu> createState() => _PinNeuState();
}

class _PinNeuState extends State<_PinNeu> {
  final _a = TextEditingController();
  final _b = TextEditingController();
  String? _fehler;

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  void _weiter() {
    if (!TvEinstellungen.pinGueltig(_a.text)) {
      setState(() => _fehler = 'Die PIN hat 4 bis 8 Ziffern.');
    } else if (_a.text != _b.text) {
      setState(() => _fehler = 'Die beiden Eingaben sind verschieden.');
    } else {
      Navigator.pop(context, _a.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    InputDecoration d(String l, {String? fehler}) => InputDecoration(labelText: l, errorText: fehler);
    final filter = [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(8)];
    return AlertDialog(
      title: const Text('Neue PIN'),
      content: SizedBox(
        width: 360,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Hinweis('4 bis 8 Ziffern. Die PIN gilt nur auf diesem Gerät und bleibt hier gespeichert.'),
          const SizedBox(height: 12),
          TextField(
              controller: _a,
              autofocus: true,
              obscureText: true,
              keyboardType: TextInputType.number,
              inputFormatters: filter,
              decoration: d('PIN')),
          const SizedBox(height: 8),
          TextField(
              controller: _b,
              obscureText: true,
              keyboardType: TextInputType.number,
              inputFormatters: filter,
              decoration: d('PIN wiederholen', fehler: _fehler),
              onSubmitted: (_) => _weiter()),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
        FilledButton(onPressed: _weiter, child: const Text('Speichern')),
      ],
    );
  }
}
