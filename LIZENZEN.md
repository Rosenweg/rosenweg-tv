# Lizenzen der Abspieler-Bausteine

Rosenweg TV ist GPL-3.0-or-later (siehe [LICENSE](LICENSE)). Zusätzlich zu den
Bausteinen aus rosenweg-basis (Lizenzen in der App unter „Über“ → Lizenzen):

| Baustein | Lizenz | Wofür |
|---|---|---|
| `media_kit`, `media_kit_video`, `media_kit_libs_video` (und die `media_kit_libs_*`-Pakete je Plattform) | MIT | Abspieler über libmpv |
| libmpv und FFmpeg (mitgelieferte Bibliotheken von `media_kit_libs_*`; unter Linux das Systempaket `libmpv2`) | LGPL-2.1-oder-später bzw. GPL-2-oder-später, je nach Bau der Bibliothek | decodiert HEVC, H.264, MPEG-2, AC-3, MP2, AAC |
| `qr_flutter` | BSD-3-Clause | QR-Code der Ferien-Zugänge, lokal erzeugt |

Die Bibliotheken liegen als eigene Dateien im Bündel (Android: `.so` je ABI,
Windows: `libmpv-2.dll`, macOS/iOS: Frameworks) und sind austauschbar; der Quelltext
von libmpv und FFmpeg steht bei den Projekten (mpv.io, ffmpeg.org) und in den Bau-Skripten
der `media_kit_libs_*`-Pakete. Die App lädt keinen Codec nach.

Vor dem Verteilen auf iOS (Apple Developer Program) prüfen, dass die gelieferten
iOS-/macOS-Bibliotheken LGPL-Builds sind (Stand der Pakete: 28.11.2026).
