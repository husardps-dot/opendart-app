# OpenDart – Dart Social, wersja rozwojowa

**Aplikacja:** https://husardps-dot.github.io/opendart-app/

Tu rozwijam nową wersję Dart Social: kluby, profile z kodem logowania, uprawnienia moderatorów, mecze i treningi.
Do grania ze znajomymi służy stabilna wersja z repozytorium [dart](https://github.com/husardps-dot/dart):
https://husardps-dot.github.io/dart/dart/

## Dane

- Dane zapisują się na urządzeniu, w pamięci przeglądarki, **osobno** od wersji do grania (przedrostek `dsdev:`).
  Obie wersje mogą działać na tym samym tablecie i nie mieszają sobie statystyk.
- Na start aplikacja ma kopię danych z artefaktu. Do klubu dołączasz kodem klubu.
- Kopię zapasową zrobisz w **Ranking → Eksport danych**.

## Pliki

| Plik | Co to jest |
| --- | --- |
| `index.html` | cała aplikacja (budowana z artefaktu) |
| `sw.js` | praca offline i aktualizacje |
| `manifest.webmanifest`, `icons/` | instalacja na urządzeniu |
| `fonts/` | czcionka Space Grotesk |
