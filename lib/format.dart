// SPDX-License-Identifier: GPL-3.0-or-later

const _tage = ['Montag', 'Dienstag', 'Mittwoch', 'Donnerstag', 'Freitag', 'Samstag', 'Sonntag'];
const _tageKurz = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];

String _z(int n) => n.toString().padLeft(2, '0');

/// 18:05
String uhrzeit(DateTime t) => '${_z(t.hour)}:${_z(t.minute)}';

/// 28.11.2026
String datum(DateTime t) => '${t.day}.${t.month}.${t.year}';

/// Heute, Morgen oder "Samstag, 28.11."
String tagText(DateTime t, DateTime jetzt) {
  final a = DateTime(t.year, t.month, t.day);
  final b = DateTime(jetzt.year, jetzt.month, jetzt.day);
  final d = a.difference(b).inDays;
  if (d == 0) return 'Heute';
  if (d == 1) return 'Morgen';
  return '${_tage[t.weekday - 1]}, ${t.day}.${t.month}.';
}

/// "Sa 28.11."
String tagKurz(DateTime t) => '${_tageKurz[t.weekday - 1]} ${t.day}.${t.month}.';

/// 18:05–18:50
String zeitraum(DateTime von, DateTime bis) => '${uhrzeit(von)}–${uhrzeit(bis)}';

/// Dauer fuer die Anzeige: "noch 12 Min." / "noch 1 Std. 5 Min."
String restText(DateTime ende, DateTime jetzt) {
  final m = ende.difference(jetzt).inMinutes;
  if (m <= 0) return 'gleich zu Ende';
  if (m < 60) return 'noch $m Min.';
  return 'noch ${m ~/ 60} Std. ${m % 60} Min.';
}
