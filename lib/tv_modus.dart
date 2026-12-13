// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

/// Laeuft die App auf einem Fernseher (Google TV, Android TV)? Dann sind
/// Schrift und Bedienelemente groesser, und der Fokus (Steuerkreuz der
/// Fernbedienung) ist deutlich sichtbar. Sonst aendert sich nichts.
class TvModus {
  TvModus._();

  static const _kanal = MethodChannel('ch.rosenweg4303.tv/geraet');

  /// Fuer Tests und Bildschirmfotos setzbar.
  static bool fernseher = false;

  /// Einmal beim Start: fragt Android (UiModeManager, Leanback).
  static Future<void> erkennen() async {
    if (!Platform.isAndroid) return;
    try {
      fernseher = await _kanal.invokeMethod<bool>('istFernseher') ?? false;
    } catch (_) {
      fernseher = false;
    }
  }
}

/// Schrift und Fokus fuer den Fernseher; auf Handy und Desktop unveraendert.
class TvRahmen extends StatelessWidget {
  const TvRahmen({super.key, required this.child, this.fernseher});
  final Widget child;

  /// Nur fuer Tests.
  final bool? fernseher;

  @override
  Widget build(BuildContext context) {
    if (!(fernseher ?? TvModus.fernseher)) return child;
    final t = Theme.of(context);
    final fokus = t.colorScheme.primary;
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.25)),
      child: Theme(
        data: t.copyWith(
          visualDensity: VisualDensity.comfortable,
          focusColor: fokus.withValues(alpha: 0.28),
          filledButtonTheme: FilledButtonThemeData(
            style: FilledButton.styleFrom(minimumSize: const Size(96, 64), padding: const EdgeInsets.symmetric(horizontal: 28)),
          ),
          outlinedButtonTheme: OutlinedButtonThemeData(
            style: OutlinedButton.styleFrom(minimumSize: const Size(96, 64), padding: const EdgeInsets.symmetric(horizontal: 28)),
          ),
          textButtonTheme: TextButtonThemeData(
            style: TextButton.styleFrom(minimumSize: const Size(96, 56)),
          ),
          iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(minimumSize: const Size(64, 64), iconSize: 32)),
          listTileTheme: const ListTileThemeData(minVerticalPadding: 10),
        ),
        child: child,
      ),
    );
  }
}

/// Kachel mit gut sichtbarem Fokusrahmen (Steuerkreuz, Tastatur) und Antippen.
/// Mindesthoehe 72 (Fernseher) bzw. 56: grosse Ziele fuer Finger und Fernbedienung.
class FokusKachel extends StatefulWidget {
  const FokusKachel({super.key, required this.child, this.onTap, this.onLongPress, this.autofocus = false, this.semantik});
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool autofocus;
  final String? semantik;

  @override
  State<FokusKachel> createState() => _FokusKachelState();
}

class _FokusKachelState extends State<FokusKachel> {
  bool _fokus = false;

  @override
  Widget build(BuildContext context) {
    final farbe = Theme.of(context).colorScheme.primary;
    final hoehe = (TvModus.fernseher ? 72.0 : 56.0);
    return Semantics(
      button: widget.onTap != null,
      label: widget.semantik,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _fokus ? farbe : Colors.transparent, width: 3),
          color: _fokus ? farbe.withValues(alpha: 0.10) : null,
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          autofocus: widget.autofocus,
          onFocusChange: (f) => setState(() => _fokus = f),
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          child: ConstrainedBox(constraints: BoxConstraints(minHeight: hoehe), child: widget.child),
        ),
      ),
    );
  }
}
