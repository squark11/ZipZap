# Panel web — projekt ekranów czterech ról (2026-12-01)

Prośba właściciela: „Zaprojektuj wszystkie ekrany: administratora, sklepowego administratora, sklepowego pracownika,
dostawcy. Jeżeli my mamy odebrać zakupy, to korzystamy z panelu administratora.”

Makiety: kanwa „Panel Dowózka.pl — ekrany czterech ról” (https://claude.ai/artifact/HvDoj8n7VtZ9dc7Q2D47EM),
kopia plików i generator w `docs/redesign/makiety/panel/` (`python screens_admin.py` itd. odtwarza pliki `.dc.html`).
Wygląd = system aplikacji klienta (turkus `#14B9BA`, przyciski `#097778`, Poppins + Inter, statusy jak w aplikacji).
To **projekt** — kod panelu nie jest jeszcze zmieniony.

## Role i ekrany (27)

| Rola | Urządzenie | Ekrany |
|---|---|---|
| Administrator platformy (zespół Dowózka.pl) | komputer + telefon w trasie | Pulpit dnia, **Odbiory i trasy**, **Mój kurs (telefon)**, Zamówienia (wszystkie sklepy, zmiana awaryjna z powodem), Sklepy i sieci (ukrywanie bez kasowania), Sieć Rapacz Market, Użytkownicy i role (+ weryfikacja dostawców), Rozliczenia, Konfiguracja (rundy globalne i in.), Uwagi i wsparcie (+ zdarzenia) |
| Administrator sklepu (właściciel) | komputer | Start sklepu (6 kroków), Pulpit, Zamówienia (potwierdzanie), Oferta (import CSV), Lokalizacje i dostawa, Zespół (zaproszenia z rolą i lokalizacjami), Płatności i dokumenty, Kody QR |
| Pracownik sklepu | telefon przy półce | Dziś, Kompletacja (lista zakupów rundy: Kupiono / Brak), Pakowanie zamówienia (torby → „Spakowane”), Wydanie kurierowi |
| Dostawca | telefon | Trasa kursu (odbiory + dostawy), Odbiór w sklepie, Dostawa u klienta, Zgłoszenie — oczekiwanie na weryfikację |
| Wspólne | — | Logowanie (jedno dla wszystkich ról; klienci nie używają panelu) |

## Decyzje projektowe

1. **Odbiory Dowózka.pl w panelu administratora** (decyzja właściciela): moduł „Odbiory i trasy” łączy wszystkie sklepy —
   spakowane zamówienia rundy, kolejność odbiorów i dostaw, wybór kierowcy kursu (także „Ty — Dowózka.pl”); „Mój kurs”
   to ten sam przebieg na telefonie. Zgodnie z regułą właściciela (S1c) administrator **nie** dostaje wyjątków w akcjach
   kierowcy: konto administratora, które jeździ, ma **dodatkowo rolę Dostawca Dowózka.pl** (przypisany kurs), a awaryjna
   zmiana statusu zostaje osobną akcją z powodem i wpisem w dzienniku.
2. **Administrator sklepu ≠ pracownik sklepu.** Dziś jest jedna rola `StoreEmployee` (właściciel). Projekt rozdziela:
   administrator sklepu (oferta, lokalizacje, zespół, płatności, dokumenty) i pracownik sklepu (kompletacja, pakowanie,
   wydanie — tylko w przypisanych lokalizacjach).
3. **Wydanie kurierowi potwierdzają obie strony** — pracownik w „Wydaniach”, kurier w „Odbiorze”; sklep widzi godzinę odbioru.
4. **Dane osobowe**: sklep widzi kod klienta (K-…) i kod pocztowy; adres i telefon — tylko kurier przypisany do dostawy
   i operator (tak jak dziś w module dostaw). Licznik kodów QR — bez danych osób.
5. **Braki przy kompletacji**: tylko „Brak” (zamówienie korygowane). Zamienniki i zgoda klienta na zamiennik — otwarta
   decyzja właściciela, w projekcie ich nie ma.
6. Stawki rozliczeń dla Rapacza — `[STAWKA]` (do ustalenia po pilotażu); w pilotażu W1 nic nie jest rozliczane.

## Co to oznacza dla kodu (do zaplanowania, nie zrobione)

- Nowa rola (np. `StoreAdmin`) obok `StoreEmployee` + migracja istniejących kont sklepów na administratora sklepu; guardy
  panelu i API per rola.
- Rola Dostawca dla kurierów platformy (zakres: platforma, nie sklep) i widok kursu przez wiele sklepów; dziś dostawy są
  przypisywane per sklep.
- Akcja „wydanie kurierowi” po stronie sklepu (dziś odbiór potwierdza tylko kierowca).
- Pulpit dnia i „Wymaga uwagi” (zamówienie czekające > N min, brak terminów) — nowe zapytania przeglądowe.
- Ukrywanie sklepu (`isActive=false`) już istnieje w API — brakuje przycisku w tabeli sklepów.
