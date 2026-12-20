# OpenDart – Dart Social, wersja rozwojowa

**Aplikacja:** https://husardps-dot.github.io/opendart-app/

Tu rozwijam nową wersję Dart Social: kluby, profile z kodem logowania, uprawnienia moderatorów, mecze i treningi.
Do grania ze znajomymi służy stabilna wersja z repozytorium [dart](https://github.com/husardps-dot/dart):
https://husardps-dot.github.io/dart/dart/

## Dane i logowanie

- Dane klubów (gracze, legi, ranking, turnieje, treningi) są w chmurze – w bazie Supabase (serwery we Frankfurcie).
  Każde urządzenie widzi te same dane, zmiany z innych urządzeń pojawiają się same.
- Logowanie samym **kodem logowania** – bez maila i bez hasła. Kod nadaje aplikacja; zgubionego kodu nie da się odzyskać.
- Uprawnienia (założyciel, moderatorzy, zapis wyników, dodawanie graczy, turnieje) sprawdza serwer, nie tylko aplikacja.
- Bez internetu wyniki czekają na urządzeniu i wysyłają się same, gdy wróci połączenie.
- Ta wersja nie dotyka danych wersji do grania (repo `dart`) – na urządzeniu trzyma swoje dane osobno.

## Pliki

| Plik | Co to jest |
| --- | --- |
| `index.html` | cała aplikacja (budowana z artefaktu) |
| `sw.js` | praca offline i aktualizacje |
| `manifest.webmanifest`, `icons/` | instalacja na urządzeniu |
| `fonts/` | czcionka Space Grotesk |
| `vendor/supabase.js` | biblioteka do łączenia z bazą |
| `supabase/migrations/` | schemat bazy i zasady dostępu |
| `supabase/functions/account/` | funkcja serwera: kody logowania |
| `supabase/tests/` | testy zasad dostępu |
