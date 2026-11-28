// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:rosenweg_basis/rosenweg_basis.dart';

import 'app.dart';
import 'attrappe.dart';
import 'seiten/haupt.dart';
import 'tv_modus.dart';

/// rosenwegStarten (rosenweg_basis): Logdatei, Fehlerfang, Anmeldung
/// (Anmeldeschirm mit Karte, QR, Konto; an Stationen still per Kerberos;
/// auf geteilten Telefonen ueber Rosenweg Geraet) und der Updater
/// (aus auf Rosenweg-Stationen, Android, iOS). Erst danach kommt [Haupt].
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await TvModus.erkennen();
  rosenwegStarten(
    appAngaben,
    (sitzung) => Haupt(sitzung: sitzung, dienste: attrappe ? attrappenDienste(sitzung) : null),
    sitzung: attrappe ? RosenwegSitzung(appAngaben, transport: Attrappe()) : null,
  );
}
