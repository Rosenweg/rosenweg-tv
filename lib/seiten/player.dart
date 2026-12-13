// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:rosenweg_basis/rosenweg_basis.dart';

import '../daten.dart';
import '../format.dart';
import '../modell.dart';
import '../steuerung.dart';
import '../tv_modus.dart';
import '../weg.dart';
import 'pin.dart';
import 'programm.dart';

/// Vollbild-Player. Bedienung:
///  * Fernbedienung / Tastatur: Pfeil hoch/runter oder Kanal +/- wechselt den
///    Sender; OK/Enter zeigt die Leiste (dann bewegt das Steuerkreuz den Fokus);
///    Zurueck oder Esc verlaesst den Player; M = Ton aus, P = Programm.
///  * Touch: Antippen zeigt die Leiste, Wischen nach oben/unten wechselt den Sender.
/// Verliert die App den Vordergrund (Handy, Fernseher), haelt der Stream an;
/// bei Rueckkehr verbindet er neu. Meldet sich die Person ab (geteilte
/// Telefone), schliesst sich der Player und der Stream endet.
class PlayerSeite extends StatefulWidget {
  const PlayerSeite({
    super.key,
    required this.sitzung,
    required this.dienste,
    required this.modell,
    required this.liste,
    required this.start,
    this.steuerung,
  });
  final RosenwegSitzung sitzung;
  final TvDienste dienste;
  final TvModell modell;
  final List<Sender> liste;
  final int start;

  /// Nur fuer Tests: fertige Steuerung (mit Attrappe).
  final TvSteuerung? steuerung;

  @override
  State<PlayerSeite> createState() => _PlayerSeiteState();
}

class _PlayerSeiteState extends State<PlayerSeite> with WidgetsBindingObserver {
  late final TvSteuerung _s = widget.steuerung ?? TvSteuerung(widget.dienste);
  late int _i = widget.start.clamp(0, widget.liste.length - 1);
  final _freigegeben = <String>{};
  final _fokus = FocusNode(debugLabel: 'Player');
  /// Leiste mit Knoepfen (Fokus, Steuerkreuz) und Kopfzeile.
  bool _leiste = true;

  /// Nur die Anzeige von Sender und Sendung nach einem Wechsel: ohne Knoepfe,
  /// damit Pfeil hoch/runter weiter Sender wechselt (Zappen).
  bool _banner = false;
  bool _gesperrt = false;
  Timer? _verstecken;
  Timer? _bannerZeit;
  bool _geschlossen = false;

  Sender get _sender => widget.liste[_i];
  bool get _mobil => Platform.isAndroid || Platform.isIOS;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.sitzung.addListener(_sitzungGeaendert);
    widget.sitzung.personStand.addListener(_personGewechselt);
    if (_mobil) SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _oeffnen();
    _leisteZeigen();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.sitzung.removeListener(_sitzungGeaendert);
    widget.sitzung.personStand.removeListener(_personGewechselt);
    _verstecken?.cancel();
    _bannerZeit?.cancel();
    _fokus.dispose();
    if (widget.steuerung == null) _s.dispose();
    if (_mobil) SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  /// Abgemeldet oder anderer Zustand als "bereit": Stream beenden, Player schliessen.
  void _sitzungGeaendert() {
    if (widget.sitzung.phase != Phase.bereit) _schliessen();
  }

  /// Anderer Mensch am geteilten Telefon.
  void _personGewechselt() => _schliessen();

  void _schliessen() {
    if (_geschlossen) return;
    _geschlossen = true;
    _s.stoppen();
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState z) {
    if (!_mobil) return;
    if (z == AppLifecycleState.paused || z == AppLifecycleState.hidden) {
      _s.anhalten();
    } else if (z == AppLifecycleState.resumed && !_gesperrt) {
      _s.fortsetzen();
    }
  }

  Future<void> _oeffnen() async {
    final s = _sender;
    final e = widget.dienste.einstellungen;
    if (e.gesperrt(s) && !_freigegeben.contains(s.id)) {
      setState(() => _gesperrt = true);
      await _s.stoppen();
      if (!mounted) return;
      if (await pinFragen(context, e, titel: 'PIN für ${s.name}')) {
        _freigegeben.add(s.id);
      } else {
        return;
      }
    }
    if (!mounted) return;
    setState(() => _gesperrt = false);
    await _s.spielen(s);
  }

  void _wechseln(int d) {
    if (widget.liste.length < 2) return;
    setState(() {
      _i = (_i + d) % widget.liste.length;
      if (_i < 0) _i += widget.liste.length;
      _banner = true;
    });
    _bannerZeit?.cancel();
    _bannerZeit = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _banner = false);
    });
    _oeffnen();
  }

  void _leisteZeigen() {
    _verstecken?.cancel();
    if (!_leiste) setState(() => _leiste = true);
    // Mit der Fernbedienung bleibt die Leiste laenger stehen
    _verstecken = Timer(Duration(seconds: TvModus.fernseher ? 8 : 5), () {
      if (mounted && _s.phase == TvPhase.laeuft) {
        setState(() => _leiste = false);
        _fokus.requestFocus(); // der Knopf mit Fokus ist weg: Tasten wieder hier abfangen
      }
    });
  }

  void _leisteUmschalten() {
    if (_leiste) {
      _verstecken?.cancel();
      setState(() => _leiste = false);
      _fokus.requestFocus();
    } else {
      _leisteZeigen();
    }
  }

  KeyEventResult _taste(FocusNode n, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    // Bei sichtbarer Leiste bewegt das Steuerkreuz den Fokus (die Standardregel)
    final frei = !_leiste;
    if (k == LogicalKeyboardKey.channelUp || k == LogicalKeyboardKey.pageDown || k == LogicalKeyboardKey.mediaTrackNext) {
      _wechseln(1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.channelDown || k == LogicalKeyboardKey.pageUp || k == LogicalKeyboardKey.mediaTrackPrevious) {
      _wechseln(-1);
      return KeyEventResult.handled;
    }
    if (frei && k == LogicalKeyboardKey.arrowDown) {
      _wechseln(1);
      return KeyEventResult.handled;
    }
    if (frei && k == LogicalKeyboardKey.arrowUp) {
      _wechseln(-1);
      return KeyEventResult.handled;
    }
    if (frei &&
        (k == LogicalKeyboardKey.select ||
            k == LogicalKeyboardKey.enter ||
            k == LogicalKeyboardKey.numpadEnter ||
            k == LogicalKeyboardKey.space ||
            k == LogicalKeyboardKey.arrowLeft ||
            k == LogicalKeyboardKey.arrowRight)) {
      _leisteZeigen();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.keyM) {
      _s.stummSchalten();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.keyP) {
      _programm();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.escape) {
      Navigator.of(context).maybePop();
      return KeyEventResult.handled;
    }
    // Andere Tasten (Lautstaerke ...) nicht abfangen; sichtbare Leiste bleibt dafuer etwas laenger
    if (_leiste) _leisteZeigen();
    return KeyEventResult.ignored;
  }

  void _programm() {
    _verstecken?.cancel();
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => TvRahmen(child: ProgrammSeite(sender: _sender, dienste: widget.dienste)),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        focusNode: _fokus,
        autofocus: true,
        onKeyEvent: _taste,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _leisteUmschalten,
          onVerticalDragEnd: (d) {
            final v = d.primaryVelocity ?? 0;
            if (v < -300) _wechseln(1);
            if (v > 300) _wechseln(-1);
          },
          child: ListenableBuilder(
            listenable: Listenable.merge([_s, widget.modell]),
            builder: (context, _) => Stack(fit: StackFit.expand, children: [
              if (!_gesperrt) _s.wiedergabe.bild(),
              if (_gesperrt) _Mitte(symbol: Icons.lock, text: '${_sender.name} ist mit einer PIN gesperrt.', aktion: _oeffnen, aktionText: 'PIN eingeben'),
              if (!_gesperrt && _s.phase == TvPhase.verbindet) _Verbinde(hinweis: _s.hinweis),
              if (!_gesperrt && _s.phase == TvPhase.laeuft && _s.puffert) const Center(child: CircularProgressIndicator()),
              if (!_gesperrt && _s.phase == TvPhase.laeuft && _sender.istRadio)
                Center(child: Icon(Icons.radio, size: 120, color: t.colorScheme.primary.withValues(alpha: 0.7))),
              if (!_gesperrt && _s.phase == TvPhase.fehler)
                _Mitte(symbol: Icons.tv_off, text: _s.fehler ?? 'Der Sender lässt sich nicht abspielen.', aktion: _s.nochmals, aktionText: 'Nochmals'),
              if (_leiste || _s.phase == TvPhase.fehler || _gesperrt) _Leiste(zustand: this)
              else if (_banner) _Leiste(zustand: this, mitKnoepfen: false),
            ]),
          ),
        ),
      ),
    );
  }
}

class _Verbinde extends StatelessWidget {
  const _Verbinde({this.hinweis});
  final String? hinweis;

  @override
  Widget build(BuildContext context) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 16),
          Text(hinweis ?? 'Verbinde …', style: const TextStyle(color: Colors.white, fontSize: 18)),
        ]),
      );
}

class _Mitte extends StatelessWidget {
  const _Mitte({required this.symbol, required this.text, required this.aktion, required this.aktionText});
  final IconData symbol;
  final String text;
  final VoidCallback aktion;
  final String aktionText;

  @override
  Widget build(BuildContext context) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(symbol, size: 56, color: Colors.white70),
              const SizedBox(height: 16),
              Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 18)),
              const SizedBox(height: 20),
              FilledButton(autofocus: true, onPressed: aktion, child: Text(aktionText)),
            ]),
          ),
        ),
      );
}

/// Kopf (Zurueck, Sender, Weg) und Fuss (Jetzt/Danach, Knoepfe).
class _Leiste extends StatelessWidget {
  const _Leiste({required this.zustand, this.mitKnoepfen = true});
  final _PlayerSeiteState zustand;

  /// false: nur die Anzeige nach einem Senderwechsel.
  final bool mitKnoepfen;

  @override
  Widget build(BuildContext context) {
    final s = zustand._sender;
    final st = zustand._s;
    final jd = zustand.widget.modell.von(s);
    final jetzt = DateTime.now();
    final laeuft = jd?.jetzt != null && jd!.jetzt!.laeuft(jetzt) ? jd.jetzt : null;
    final danach = laeuft != null ? jd?.danach : jd?.danach ?? jd?.jetzt;
    final tv = TvModus.fernseher;
    const weiss = TextStyle(color: Colors.white);
    return Column(children: [
      Container(
        decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.black87, Colors.transparent])),
        padding: const EdgeInsets.fromLTRB(8, 8, 16, 24),
        child: SafeArea(
          bottom: false,
          child: Row(children: [
            if (mitKnoepfen)
              IconButton(
                tooltip: 'Zurück zur Senderliste',
                iconSize: tv ? 40 : 28,
                color: Colors.white,
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.arrow_back),
              ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${s.nr}  ${s.name}', style: weiss.copyWith(fontSize: tv ? 28 : 20, fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
                if (st.weg != null)
                  Text(_wegText(st.weg!, st), style: weiss.copyWith(fontSize: tv ? 18 : 13, color: Colors.white70)),
              ]),
            ),
          ]),
        ),
      ),
      const Spacer(),
      Container(
        decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Colors.black87, Colors.transparent])),
        padding: const EdgeInsets.fromLTRB(20, 32, 20, 16),
        child: SafeArea(
          top: false,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (laeuft != null) ...[
              Text('Jetzt: ${laeuft.titel}', style: weiss.copyWith(fontSize: tv ? 24 : 17, fontWeight: FontWeight.w600)),
              Text('${zeitraum(laeuft.start, laeuft.ende)} · ${restText(laeuft.ende, jetzt)}', style: weiss.copyWith(color: Colors.white70, fontSize: tv ? 18 : 13)),
              const SizedBox(height: 6),
              LinearProgressIndicator(value: laeuft.fortschritt(jetzt), minHeight: 4, backgroundColor: Colors.white24),
            ],
            if (danach != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('Danach (${uhrzeit(danach.start)}): ${danach.titel}', style: weiss.copyWith(fontSize: tv ? 20 : 14), overflow: TextOverflow.ellipsis),
              ),
            if (mitKnoepfen) const SizedBox(height: 12),
            if (mitKnoepfen)
              Wrap(spacing: 12, runSpacing: 8, children: [
              _Knopf(symbol: Icons.skip_previous, text: 'Vorheriger', onTap: () => zustand._wechseln(-1)),
              _Knopf(symbol: Icons.skip_next, text: 'Nächster', onTap: () => zustand._wechseln(1)),
              if (s.tvg.isNotEmpty) _Knopf(symbol: Icons.calendar_view_day_outlined, text: 'Programm', onTap: zustand._programm),
              _Knopf(symbol: st.stumm ? Icons.volume_off : Icons.volume_up, text: st.stumm ? 'Ton an' : 'Ton aus', onTap: st.stummSchalten),
            ]),
          ]),
        ),
      ),
    ]);
  }

  static String _wegText(WegArt w, TvSteuerung st) {
    final haus = st.dienste.imHausStand;
    return '${haus == true ? 'Im Haus' : 'Unterwegs'} · ${w.text}';
  }
}

class _Knopf extends StatelessWidget {
  const _Knopf({required this.symbol, required this.text, required this.onTap});
  final IconData symbol;
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => FilledButton.tonalIcon(
        onPressed: onTap,
        icon: Icon(symbol, size: TvModus.fernseher ? 32 : 24),
        label: Text(text),
        style: FilledButton.styleFrom(
          minimumSize: Size(TvModus.fernseher ? 160 : 120, TvModus.fernseher ? 64 : 52),
          backgroundColor: Colors.white24,
          foregroundColor: Colors.white,
        ),
      );
}
