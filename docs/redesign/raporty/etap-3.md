# Raport Etapu 3 — Redesign ekranów (Claude Code → ChatGPT Codex)

Etap rozpoczęty 2026-11-24 po PASS Etapu 2 (Codex, `6ef4b1e`) i akceptacji właściciela. Raport rośnie z każdym
zadaniem. Status wg Claude Code: **E3-1a, E3-2 i E3-3 gotowe do weryfikacji; E3-1b przywrócone na `main` 2026-11-27 po kopii bazy (patrz rozdział E3-1b); E3-4…E3-10 zrobione lokalnie na gałęzi `siec-sklepow` (czekają na przegląd Codexa)** — nie uznaję zadania ani etapu za zaliczone.
Nowej wersji aplikacji **nie wdrożono** (app.dowózka.pl to nadal stara wersja).

## E3-1a — Start (część aplikacji, bez zmian serwera)

Baza: `181d281`. Zakres E3-1 z planu dzielę na dwie części:

| Część | Zakres | Stan |
|---|---|---|
| **E3-1a** | nagłówek z adresem zamiast dwóch banerów, powitanie, szukajka, baner najbliższej rundy, karty sklepów z terminem | ten commit |
| E3-1b | okładka sklepu i sposób dostawy na karcie (F-5), wspólne kategorie platformy (F-6) | następny krok: nowe pola w API i panelu + migracja (lokalnie; na produkcję tylko za zgodą i z kopią bazy) |
| — | „Zamów ponownie" i baner promocyjny | czeka na decyzję F-8 |

Plan dopuszcza wariant z logo bez F-5/F-6 („zależne od F-5/F-6 — bez nich wariant z logo").

### Co zmieniono

| Element | Przed | Po |
|---|---|---|
| Wybór kodu pocztowego | baner „Podaj kod pocztowy…" → okno z polem | nagłówek „Dostawa do: …" → arkusz: zapisane adresy (1 dotknięcie), pole kodu, „Najbliższe sklepy na górze", „Pokaż wszystkie sklepy" |
| Sortowanie wg odległości | osobny baner | pozycja w tym samym arkuszu; nagłówek pokazuje „najbliższe sklepy na górze" |
| Logika filtrów | `postalFilterProvider`, `myLocationProvider`, auto-uzupełnienie z domyślnego adresu | **bez zmian** (przeniesione do `home_providers.dart`); doszła tylko nazwa adresu do wyświetlenia (`postalLabelProvider`) |
| Szukajka | brak na Starcie | pole tylko do odczytu → zakładka Szukaj |
| Termin | brak na Starcie | baner najbliższej rundy + linia na karcie: „Zamów jutro do 11:30 · dostawa od jutro, 13:00" — z publicznego `GET /ordering/stores/{id}/purchasing-round`; jedno zapytanie na sklep (karta i baner czytają ten sam wpis); maks. 12 sklepów |
| Karta sklepu | status z prawej (zabierał szerokość) | status pod nazwą; nazwa maks. 2 linie |
| Plik ekranu | `features/stores/stores_screen.dart` | `features/home/home_screen.dart` (plan: `features/stores/*` → `features/home/*`) |

Termin graniczny zawsze z dniem: pierwszy zrzut pokazał wieczorem „Zamów do 11:30" przy rundzie jutro — na Starcie
nie ma obok daty rundy, więc wyglądało to jak dziś. Teraz: „Zamów do 11:30" (dziś), „Zamów jutro do 11:30",
„Zamów do 27.11, 11:30" (`cutoffPhrase`, test).

Nowe obietnice biznesowe: **żadne** — teksty pokazują tylko to, co zwraca serwer (termin graniczny, najwcześniejsza
dostawa). Bez rundy (`available: false`) nie ma banera ani linii terminu.

### Kryteria szczególne E3-1

| Kryterium | Wynik | Dowód |
|---|---|---|
| wybór kodu w ≤ 2 dotknięciach | zapisany adres: 2 (nagłówek → adres) | test „zalogowany: … inny zapisany adres w 2 dotknięciach" |
| sklepy widoczne bez przewijania na 640 px | 360×640: dwie karty nad dolną nawigacją | `zrzuty-etap-3/start-360x640.png`; test „360 × 640" |
| 4 stany | ładowanie: szkielet (1 zegar, E2-5); pusty: ilustracja „brak sklepów" z treścią zależną od filtra; błąd: `ErrorView` z „Spróbuj ponownie"; offline: globalny pasek „Brak połączenia" + błąd z ponowieniem | testy „pusty…”, „błąd…” w `home_screen_test`; szkielet i pasek offline — testy E2 |

### Pomiar na telefonie (zaległość z E2 — semantyka i wydajność)

Realme RMX3311, Android, Chrome 158, okno 360×691 CSS px, kompilacja release z localhost przez `adb reverse`, API
Render (tylko publiczne odczyty). Surowe dane: `zrzuty-etap-3/_telefon.json`.

| Seria | odpowiedź listy sklepów (ms) | odpowiedź rundy (ms) | praca skryptów (s) | pamięć JS (MB) |
|---|---|---|---|---|
| zimny start (dane strony wyczyszczone), 3× | 1876 / 1322 / 1220 | 2086 / 1539 / 1435 | 1,47 / 0,93 / 0,90 | 22,5 / 26,7 / 37,9 |
| ciepły start, 3× | 1472 / 1240 / 1155 | 1686 / 1352 / 1374 | 1,02 / 0,85 / 0,80 | 24,4 / 26,7 / 37,2 |

Ograniczenia: pliki aplikacji szły po USB, więc pomiar **nie** pokazuje czasu pobierania przez sieć komórkową
(to E4-5/E5-3); katalog ma 2 sklepy. Pierwsza próba (47 s do pierwszego obrazu) była przy zablokowanym ekranie
telefonu — odrzucona. `overflowPx = 0` we wszystkich przebiegach.

Zrzut z telefonu (`telefon-start.png`, `adb screencap`, obcięty pasek stanu): tryb ciemny systemu, wszystko czytelne.
Uwaga: systemowy pasek gestów pod aplikacją jest biały w trybie ciemnym — do E4 (kolor motywu w manifeście).

### Zrzuty przed/po

- Przed: `zrzuty-etap-2/start-360.png`, `start-1280.png` (stary Start z dwoma banerami).
- Po: `zrzuty-etap-3/start-360x640.png`, `start-375x812.png`, `start-1280x900.png`, `telefon-start.png`.
  `_wynik.json`: 0 żądań do Google, przewijanie w bok 0 px.

### Wyniki

| Polecenie | Wynik |
|---|---|
| `cd mobile && flutter analyze` | No issues found |
| `cd mobile && flutter test` | **119/119** (108 + 11 w `home_screen_test.dart`) |
| `SIZES="360x640,375x812,1280x900" node docs/redesign/verify-e2.mjs <wyniki> <build>` | kod 0; `googleRequests: 0`; `horizontalOverflowAt: []` |

`verify-e2.mjs`: doszła zmienna `SIZES` (dowolne rozmiary okna); bez niej działa jak w Etapie 2.

### Pliki (`git diff --name-status 181d281..f4a63cf`)

- Nowe: `mobile/lib/features/home/{home_screen,home_providers,delivery_place_sheet}.dart`,
  `mobile/lib/core/ui/zz_place_header.dart`, `mobile/test/home_screen_test.dart`, ten raport,
  `docs/redesign/raporty/zrzuty-etap-3/{_wynik.json,_telefon.json,start-360x640.png,start-375x812.png,start-1280x900.png,telefon-start.png}`
- Zmienione: `mobile/lib/core/router/app_router.dart`, `mobile/lib/core/ui/{ui,zz_basics,zz_store_card}.dart`
  (`ZzSearchField.onTap`, `ZzStoreCard.roundLine`), `mobile/lib/features/search/search_screen.dart` (import),
  `docs/redesign/verify-e2.mjs`
- Usunięte: `mobile/lib/features/stores/stores_screen.dart` (`_PostalBanner`, `_LocationBanner` — przypisane do E3-1
  w zmianie kryterium E2-3; zastąpione przez `ZzPlaceHeader` z `core/ui` i arkusz)

Bez zmian: backend, panel, `cart_controller.dart`, repozytoria, modele.

Lokalne widżety w `features/home`: `_PlaceHeader` (łączy dostawców danych z `ZzPlaceHeader`), `_NextRoundNotice`
(wybiera rundę, rysuje `ZzNotice`), `_StoreGrid` (układ kolumn `ZzStoreCard`) — to złożenia z komponentów `core/ui`,
nie własne karty. `DeliveryPlaceSheet` to arkusz ekranu (publiczny, w `features/home`).

---

## E3-1b — Okładka i sposób dostawy (F-5), kategorie platformy (F-6)

> **Cofnięte z `main` (2026-11-24).** Commit `a486d3c` został wypchnięty na `main`, co uruchomiło automatyczne
> wdrożenie API na Render. Render zdążył wdrożyć `a486d3c` — **migracja wykonała się na bazie produkcyjnej**
> (tylko dodaje: 3 puste kolumny i tabela 11 kategorii). Właściciel wybrał cofnięcie: `ff3f30c` (revert) wdrożony
> ~1 min później; produkcja działa na starym kodzie (`/api/catalog/platform-categories` = 404, `/health/ready` = 200).
> Kolumny i tabela zostają w bazie nieużywane; po kopii bazy i zgodzie właściciela kod wraca przez `git revert ff3f30c`
> (migracja jest już zapisana w historii, nie wykona się drugi raz). Do weryfikacji Codexa: kod w `a486d3c`.
>
> **Przywrócone 2026-11-27 za zgodą właściciela.** Przed przywróceniem: kopia bazy produkcyjnej
> `neondb-przed-e31b-20261127-213835.dump` (129 256 B, SHA256 `A33412FD…ADF5`, poza repozytorium), odtworzona lokalnie
> (63 tabele, liczby wierszy identyczne z produkcją we wszystkich tabelach). Uwaga dla odtwarzania na zwykłym
> PostgreSQL: zrzut z Neona zawiera 7 poleceń `ALTER … SET (pg_attver=…)` dla kolumn dodanych tą migracją — trzeba je
> pominąć (`pg_restore -f` → `grep -v "SET (pg_attver="` → `psql`), inaczej trzy tabele się nie utworzą. Próba
> generalna: API z kodem E3-1b na odtworzonej kopii — `/health/ready` 200, żadna migracja nie była do wykonania,
> dane bez zmian. Kod wrócił jako commit cofający `ff3f30c` na `1c08301` (konflikty tylko z formatowaniem
> i `ZzStatusChip(status:)` z E3-2), po `dart format`; `dotnet test` 289/289, `flutter test` 148/148, panel buduje się.

Baza: `f4a63cf`. Status wg Claude Code: **gotowe do weryfikacji**. Zmiana obejmuje serwer, bazę danych, panel
i aplikację. *(Zdanie z chwili przygotowania commitu — przed pushem. Faktyczny przebieg wdrożeń: ramka na początku
rozdziału. Stan na 2026-11-27: kod E3-1b na produkcji (`c6451bd`), panel wgrany; aplikacja klienta bez nowej wersji.)*

### Zakres

| Część | Co |
|---|---|
| Baza (migracja `20261124215822_Catalog_StoreCoverAndPlatformCategories`) | `catalog.stores`: `CoverUrl` (500), `DeliveryNote` (80); `catalog.categories`: `PlatformCategoryKey` (32); nowa tabela `catalog.platform_categories` (klucz, nazwa, kolejność, widoczność) z 11 wierszami startowymi. **Tylko dodaje** — nie zmienia ani nie usuwa istniejących danych; `Down` cofa wszystko |
| API | `StoreDto` + `coverUrl`, `deliveryNote`, `platformCategories` (klucze kategorii, w których sklep ma **dostępny** produkt; jedno dodatkowe zapytanie na całą listę); `CategoryDto` + `platformCategoryKey`; `GET /api/catalog/platform-categories` (publiczne, tylko widoczne); `GET/PATCH /api/catalog/admin/platform-categories[/{key}]` (administrator, wpis w audycie); `PUT /api/catalog/categories/{id}/platform-category` (obsługa tego sklepu albo administrator); `PATCH /stores/{id}` + `coverUrl` (tylko `http(s)://`), `deliveryNote` (≤ 80 znaków); `null` = bez zmian, `""` = wyczyść |
| Panel | nowa strona administratora „Kategorie" (nazwa, kolejność, widoczność; klucza nie zmienia się — to nazwa ikony w aplikacji); profil sklepu: „Okładka" z podglądem i „Sposób dostawy"; „Oferta": przy każdej kategorii sklepu wybór „W aplikacji pod", także przy dodawaniu kategorii. `styles.css`: `.formgrid` bez rozpychania kolumn (wcześniej 6 pól profilu dawało przewijanie w bok) |
| Aplikacja | `Store` + nowe pola (stare API bez nich → puste); `PlatformCategory` (nieznany klucz → ikona ogólna); Start: rząd chipów „Wszystko + kategorie" **tylko z kategorii obecnych w widocznych sklepach** (klient nie trafia na pustą listę; bez przypiętych kategorii rzędu nie ma), wybór filtruje sklepy, drugie dotknięcie wraca do wszystkich; `ZzStoreCard`: okładka nad treścią (16:9, najwyżej 140 px; nie wczyta się → znika) i linia „sposób dostawy" |

Kompatybilność wdrożenia: nowa aplikacja na starym API — brak pól i 404 na liście kategorii → karta z logo, bez
chipów (test „model…", provider łapie błąd). Stare aplikacje na nowym API — dodatkowe pola są ignorowane.

Celowo poza zakresem: import/eksport CSV nie niesie przypięcia do kategorii platformy (kategorie z importu
przypina się w „Ofercie"); nowych kategorii platformy nie dodaje się w panelu (nowa = nowa ikona w aplikacji).
Nowe obietnice biznesowe: brak — „sposób dostawy" to tekst sklepu, termin nadal tylko z rund.

### Wyniki

| Polecenie | Wynik |
|---|---|
| `dotnet test backend/ZipZap.sln` | **289/289** (integracyjne 225 — w tym 5 nowych w `StoreCoverAndPlatformCategoryTests`; Ordering 38, Identity 17, Payments 9) |
| `cd admin-panel && npx ng build` | bez błędów |
| `cd mobile && flutter analyze` | No issues found |
| `cd mobile && flutter test` | **124/124** (119 + 5 nowych w `home_screen_test.dart`) |
| `verify-e2.mjs` (lokalne API z migracją, `SIZES=360x780,1280x900`) | `googleRequests: 0`, przewijanie w bok 0 px; zrzuty `zrzuty-etap-3/e31b/` |

Nowe testy serwera: lista 11 kategorii w kolejności; sklep pod kategorią tylko z dostępnym produktem (ukrycie
produktu, przepięcie, odpięcie); nieznany klucz → 400, pracownik innego sklepu → 403, anonim → 401; tylko
administrator zmienia kategorie, ukryta znika z listy publicznej; okładka i opis — ustawienie, walidacja
(`javascript:` → 400, 81 znaków → 400), brak pola = bez zmian, `""` = wyczyść.

### Sprawdzenie na żywo (lokalnie)

API z migracją na **świeżej, tymczasowej bazie** (`zipzap_e31b`, usunięta po sprawdzeniu), seed pilotażu,
dane ustawione przez API, potem panel w przeglądarce:

- administrator → „Kategorie": 11 kategorii, „Zapisz" nieaktywny bez zmian; zmiana nazwy „Warzywa" → „Warzywa
  i zioła" zapisana;
- testowe konto sklepu (utworzone w tej bazie) → profil: okładka z podglądem, sposób dostawy, bez przewijania
  w bok; „Oferta": przepięcie „Spożywcze" na „Warzywa i zioła" → `GET /api/catalog/stores` zwraca
  `Rapacz — Rynek: warzywa`;
- aplikacja (`zrzuty-etap-3/e31b/start-360x780.png`, `start-1280x900.png`): chipy „Wszystko · Owoce · Nabiał",
  karta Rapacza z okładką, obie karty z linią sposobu dostawy.

Poprawki po tym sprawdzeniu (w tym commicie): okładka 16:9 w kolumnie 1280 px miała ~285 px i robiła kartę dwa
razy wyższą od sąsiedniej → limit 140 px; pola profilu w panelu wychodziły poza ekran → osobny wiersz + `min-width: 0`.

### Wdrożenie produkcyjne — do decyzji właściciela

1. Kopia bazy produkcyjnej → migracja (automatycznie przy starcie nowego API) → próba na kopii.
2. Dopiero potem nowa aplikacja (kolejność nie jest krytyczna — patrz „Kompatybilność").
3. Sklep pilotażowy przypina swoje kategorie w „Ofercie" i ustawia okładkę — bez tego Start wygląda jak w E3-1a.

### Pliki (`git diff --name-status f4a63cf..a486d3c`)

- Nowe: `backend/src/Modules/ZipZap.Modules.Catalog/Domain/PlatformCategory.cs`, migracja `…_Catalog_StoreCoverAndPlatformCategories.cs` + `.Designer.cs`,
  `backend/tests/ZipZap.Api.IntegrationTests/StoreCoverAndPlatformCategoryTests.cs`, `admin-panel/src/app/platform-categories.ts`,
  `mobile/lib/models/platform_category.dart`, `docs/redesign/raporty/zrzuty-etap-3/e31b/{_wynik.json,start-360x780.png,start-1280x900.png}`,
  `docs/redesign/raporty/etap-2-weryfikacja-2026-11-24.md` (raport Codexa z PASS Etapu 2 — dołączony bez zmian)
- Zmienione: Catalog `Api/CatalogEndpoints.cs`, `Api/CatalogRequests.cs`, `Application/CatalogDtos.cs`,
  `Application/CatalogService.cs`, `Domain/Category.cs`, `Domain/Store.cs`, `Infrastructure/CatalogDbContext.cs`,
  `Infrastructure/Migrations/CatalogDbContextModelSnapshot.cs`; panel `api.ts`, `app.routes.ts`, `catalog.ts`,
  `modules.ts`, `onboarding.ts`, `styles.css`; aplikacja `core/ui/zz_store_card.dart`,
  `features/catalog/catalog_repository.dart`, `features/home/{home_providers,home_screen}.dart`, `models/store.dart`,
  `test/home_screen_test.dart`; `docs/redesign/05-decyzje.md`; ten raport

---

## E3-2 — Sklep i produkty

Baza: `ff3f30c` (`main` po cofnięciu E3-1b). Status wg Claude Code: **gotowe do weryfikacji**. Zmiana **tylko
w aplikacji** (bez serwera, panelu i bazy); nie wdrożono.

### Co zmieniono

| Element | Przed | Po |
|---|---|---|
| Nagłówek | karta z ogólną notką „opłatę i termin wybierzesz przy zamówieniu" | ten sam układ na komponentach `core/ui`; notka = termin z najbliższej rundy („Zamów jutro do 11:30 · dostawa od jutro, 13:00", ten sam publiczny endpoint co Start); bez rundy — dawna notka |
| Kategorie | brak (endpoint istniał, UI go nie używało) | przyklejone zakładki „Wszystko + kategorie sklepu" (`GET /catalog/stores/{id}/categories`), **tylko kategorie z produktami**; drugie dotknięcie wraca do wszystkich; błąd zapytania = oferta bez zakładek |
| Szukanie | brak | „Szukaj w {sklep}" — po nazwie, bez wielkości liter i polskich znaków, słowa w dowolnej kolejności („ser zolty" → „Żółty ser"); działa razem z zakładką; pusty wynik → „Nic nie znaleźliśmy" + „Pokaż wszystkie produkty". Bez zapytań do serwera (filtr na pobranej ofercie). Decyzja F-7: szukanie tylko w sklepie |
| Układ | lista kart (`Card`) | telefon: wiersze `ZzProductRow`; treść ≥ 600 px: siatka `ZzProductTile` (kolumny ≤ 240 px, wysokość kafelka liczona ze skali tekstu); obie budowane leniwie (`SliverList`/`SliverGrid`) |
| „+" | przycisk „Dodaj" ↔ licznik bez przejścia | „+ Dodaj" → licznik: przenikanie + skala, 200 ms (`ZzMotion.base`); „ogranicz ruch" → 0 ms. Logika koszyka bez zmian (koszyk przy pierwszym dodaniu, pytanie przy innym sklepie, wybór jednostki) — przeniesiona 1:1 do `ProductAddButton` |
| Sklep zamknięty | `StoreClosedNotice` (własna ramka) | `ZzNotice` (ostrzeżenie), ten sam tekst |
| Nie ma sklepu | `_StoreNotFound` | `EmptyView` z ilustracją i przyciskiem „Zobacz sklepy" (`EmptyView` dostał opcjonalny `action`) |

Lokalne widżety z listy E2-3 przypisane do E3-2: `_ProductRow` → `ZzProductRow`/`ZzProductTile` (+ `ProductAddButton`
w `features/catalog` — akcja z logiką koszyka, nie karta); `_StatusPill` → `ZzStatusChip(status:)` (także
„Niedostępne"); `_InfoChip` → `ZzInfoChip`; `_StoreNotFound` → `EmptyView(action:)`. Zostają prywatne, bo nie są
kartami: `_Frame` (Scaffold z przyciskami paska), `_StoreOffer` (stan: wyszukiwanie i wybrana zakładka),
`_TabsHeader` (delegat przyklejonego paska, nie widżet). Nowe w `core/ui`: `ZzProductRow`, `ZzProductTile`,
`ZzProductImage`, `ZzFilterPill`, `ZzInfoChip`; w `core/util`: `normalizeSearch`, `matchesSearch` (Szukaj sklepów
korzysta z tej samej funkcji — dawna lokalna `_norm` usunięta).

### Zmiana w istniejącym teście (jawnie)

`qr_entry_flow_test.dart`, 2 miejsca: przed `tap('Dodaj')` dodane `ensureVisible`. Powód: nagłówek z terminem
i pole szukania wydłużyły stronę — w oknie testu 800×600 pierwszy przycisk był na 608 px i stuknięcie trafiało
poza ekran (ostrzeżenie testu „would not hit test"). Test nadal sprawdza to samo (dodanie z wejścia QR,
odtworzenie koszyka, powrót po logowaniu); nic nie osłabiono.

### Wyniki

| Polecenie | Wynik |
|---|---|
| `cd mobile && flutter analyze` | No issues found |
| `cd mobile && flutter test` | **133/133** (119 + 14 w `store_offer_test.dart`); `store_header_test` bez zmian i przechodzi |
| `verify-e2.mjs` — lokalne API, sklep mały (4 produkty) i duży (2004 produkty, 9 kategorii z importu CSV), 360×780 i 1280×900 | `googleRequests: 0`, przewijanie w bok 0 px; węzły dostępności na dużym sklepie 37 (360) / 50 (1280) — buduje się tylko widoczna część listy; zrzuty `zrzuty-etap-3/e32/` |

Nowe testy (`store_offer_test.dart`): zakładki bez pustych kategorii i w kolejności sklepu; szukanie (polskie
znaki, kolejność słów, spacje, z zakładką); 360 px = wiersze, wybór zakładki filtruje; szukanie + pusty wynik +
powrót; termin z rundy w nagłówku; błąd kategorii = oferta bez zakładek; lista/siatka bez przepełnień przy
840/640/599/360 px i tekście 100/130 %; 2000 produktów — na ekranie < 20 wierszy, szukanie znajduje „Produkt 1999";
„ogranicz ruch" = przejście 0 ms; zwykły ruch ≤ 250 ms.

`verify-e2.mjs`: doszły zmienne `PAGE` (dowolna strona), `WAIT_API` (na które zapytanie czekać) i `PREFIX`
(nazwy plików); bez nich działa jak wcześniej. Uwaga: w Git Bash `PAGE=/stores/…` zamienia się na ścieżkę
Windows — uruchamiać z PowerShell albo z `MSYS_NO_PATHCONV=1`.

### Otwarte

1. **Pomiar na telefonie przy dużym asortymencie** — telefon był odłączony (adb bez urządzeń). Dane i skrypt są
   gotowe; zrobię po podłączeniu (2004 produkty, lokalne API przez `adb reverse`).
2. Na komputerze pasek zakładek przewija się w bok (przy 9 kategoriach ostatnia jest ucięta) — myszą trzeba
   Shift+kółko; do rozważenia strzałki albo zawijanie w E3-9.
3. Nagłówek sklepu na telefonie zajmuje ~⅔ pierwszego ekranu (opis + 3 chipy + termin) — pierwszy produkt ok.
   500 px od góry przy 780 px. Do oceny właściciela; można zwinąć opis i telefon.

### Pliki (`git diff --name-status ff3f30c..357a76e`)

- Nowe: `mobile/lib/core/ui/zz_product.dart`, `mobile/lib/core/util/search_text.dart`,
  `mobile/lib/features/catalog/product_add_button.dart`, `mobile/lib/models/store_category.dart`,
  `mobile/test/store_offer_test.dart`, `docs/redesign/raporty/zrzuty-etap-3/e32/{_wynik-maly.json,_wynik-duzy.json,sklep-maly-360x780.png,sklep-maly-1280x900.png,sklep-duzy-360x780.png,sklep-duzy-1280x900.png}`
- Zmienione: `mobile/lib/core/ui/{ui,zz_store_card}.dart`, `mobile/lib/core/widgets/states.dart`,
  `mobile/lib/features/catalog/{catalog_repository,store_detail_screen,store_header}.dart`,
  `mobile/lib/features/search/search_screen.dart`, `mobile/test/qr_entry_flow_test.dart`,
  `docs/redesign/verify-e2.mjs`, `docs/redesign/05-decyzje.md` (F-5/F-6: stan po cofnięciu), ten raport (także przywrócony rozdział E3-1b)

---

## E3-3 — Koszyk

Baza: `357a76e`. Status wg Claude Code: **gotowe do weryfikacji**. Zmiana **tylko w aplikacji**; nie wdrożono.

### Co zmieniono

| Element | Przed | Po |
|---|---|---|
| Pusty koszyk | ikona/tekst bez akcji | ilustracja `state_empty_cart.svg`, „Przeglądaj sklepy"; gdy klient oglądał sklep — także „Wróć do: {sklep}" (zapamiętany sklep, ta sama ścieżka co po logowaniu) |
| Minimum zamówienia | ramka z tekstem pod sumą | `ZzMinOrderProgress`: pasek postępu + „Brakuje 3,61 zł do minimum 20,00 zł" / „Minimum zamówienia osiągnięte (20,00 zł)"; czytnik ekranu dostaje tekst i procent; pasek rośnie z animacją 250 ms, przy „ogranicz ruch" 0 ms. Blokada przejścia dalej — bez zmian (`subtotal < minimum`) |
| Pozycje | wiersze z separatorem, kosz 28 px | `ZzCartItem`: nazwa + wartość, „2 × 4,99 zł / kg", licznik (z wpisaniem ilości z E2), „Usuń" jako przycisk 48 × 48 z etykietą „Usuń: {produkt}"; dwa rzędy — w jednym rzędzie przy 360 px i tekście 130 % przelewało się o 65 px |
| Sklep | brak | „Rapacz — Rynek" + „Dodaj więcej" (oferta sklepu) |
| Termin | brak | `ZzNotice` „Najbliższa runda zakupów": „Zakupy w sklepie: Jutro, 12:00. Zamów jutro do 11:30. Godzinę dostawy wybierzesz w następnym kroku." — z publicznego endpointu rund; bez rundy — brak ramki (checkout i tak sprawdza) |
| Podsumowanie | `_CartFooter` (lokalny) | stopka na `ZzSummaryRow`: „Dostawa — po wyborze adresu", „Razem bez dostawy"; przycisk bez zmian („Przejdź do dostawy i płatności") |

`cart_controller.dart` i `cart_controller_test.dart` — **bez zmian** (kryterium planu); ekran woła te same metody
(`setQuantity`, `remove`). Lokalny `_CartFooter` (E2-3 → E3-3) usunięty; nowe w `core/ui`: `ZzMinOrderProgress`,
`ZzCartItem`, `ZzSummaryRow` (posłuży też w checkoucie E3-4 zamiast `_SummaryRow`).

Poprawki po zrzutach (w tym commicie): wiersz „Produkty" usunięty — przed wyborem adresu miał tę samą kwotę co
„Razem bez dostawy" (niższa stopka na 375 px); `ZzSummaryRow` przy 1280 px trzymał wartość w połowie szerokości
(`Expanded` + `Flexible`) → luźne `Flexible` + `spaceBetween`, test położenia.

### Wyniki

| Polecenie | Wynik |
|---|---|
| `cd mobile && flutter analyze` | No issues found |
| `cd mobile && flutter test` | **143/143** (133 + 10 w `cart_screen_test.dart`); `cart_controller_test` bez zmian i przechodzi |
| `verify-e2.mjs` — lokalne API (seed pilotażu), dodanie 2 produktów kliknięciami (`CLICKS`), 375×812 i 1280×900; pusty koszyk 375/1280 | `googleRequests: 0`, przewijanie w bok 0 px; zrzuty `zrzuty-etap-3/e33/` |

Testy (`cart_screen_test.dart`; kontroler podstawiony, zapisuje wywołania): pusty → „Przeglądaj sklepy" prowadzi
do listy; pusty po wizycie → „Wróć do: Lewiatan" prowadzi do `/s/lewiatan`; poniżej minimum — brakująca kwota
i zablokowany przycisk; minimum osiągnięte — przejście do `/checkout`; „Usuń" ≥ 48 px i licznik wołają kontroler
(`remove`, `set … 2`); tekst rundy; 360 i 768 px przy tekście 130 % bez przepełnień; „ogranicz ruch" — pasek 0 ms;
wartość podsumowania przy prawej krawędzi (640 px).

`verify-e2.mjs`: doszła zmienna `CLICKS="x,y;x,y"` (kliknięcia co 2 s przed zrzutem); bez niej jak wcześniej.

### Pliki (`git diff --name-status 357a76e..f3aeab4`)

- Nowe: `mobile/lib/core/ui/zz_cart.dart`, `mobile/test/cart_screen_test.dart`,
  `docs/redesign/raporty/zrzuty-etap-3/e33/{koszyk-375x812.png,koszyk-1280x900.png,koszyk-pusty-375x812.png,koszyk-pusty-1280x900.png,_wynik-koszyk-375.json,_wynik-koszyk-1280.json,_wynik-pusty.json}`
- Zmienione: `mobile/lib/core/ui/ui.dart`, `mobile/lib/features/cart/cart_screen.dart`, `docs/redesign/verify-e2.mjs`,
  ten raport

---

## Uzupełnienia po audycie Codexa (2026-11-27)

Audyt: [`etap-3-codex.md`](etap-3-codex.md) (HEAD `1c08301`; E3-1a/1b/2/3 PARTIAL, formatowanie PASS).

| Ustalenie Codexa | Ocena | Działanie |
|---|---|---|
| 1. Brak par zrzutów 375/1280 przed i po oraz udokumentowanych stanów | słuszne | nowa seria `zrzuty-etap-3/przed-po/` (tabela niżej): każda wersja **zbudowana z własnego commitu** (przed/po zadania), lokalne API na świeżej bazie, **prawdziwe lokalizacje Rapacz Market** (`docs/rapacz/seed-rapacz.mjs`), oba rozmiary dokładnie 375×812 i 1280×900; stany pusty / błąd / offline na wersji `c6451bd`; ładowanie — szkielet z testami widżetów (`redesign_foundation_test`: 1 zegar, 0 przy „ogranicz ruch") |
| 2. Sprzeczny opis wdrożenia E3-1b | słuszne | poprawione: zdanie z chwili commitu oznaczone jako takie, stan na 2026-11-27 dopisany; przebieg w ramce rozdziału E3-1b |
| 3. Testy aplikacji niezweryfikowane (piaskownica Codexa) | słuszne (środowisko) | właściciel zdecydował 2026-11-27: kolejny audyt Codexa bez piaskownicy, z zakazem zmian i kontrolą `git status` przed/po |
| 4. Testy serwera niezweryfikowane (brak Dockera) | jw. | jw. — Docker uruchomiony |
| Zakresy `..HEAD` w spisach plików | słuszne | zamienione na konkretne commity zadań |
| Dymek „Koszyk" na zrzucie koszyka | słuszne | skrypt przesuwa kursor poza nawigację po kliknięciach (`verify-e2.mjs`) |
| Inline `#E5E7EB` w panelu (E3-1b) | słuszne, drobne | do przeniesienia do tokenu CSS przy pracach nad panelem (sieć sklepów) |

### Zrzuty przed/po (`zrzuty-etap-3/przed-po/`, każdy w 375×812 i 1280×900)

| Zadanie | Przed (commit) | Po (commit) |
|---|---|---|
| E3-1a Start | `e3-1a-przed-start-*` (`181d281`) | `e3-1a-po-start-*` (`f4a63cf`) |
| E3-1b karty, kategorie, sposób dostawy | `e3-1a-po-start-*` (`f4a63cf`) | `e3-1b-po-start-*` (`c6451bd`) |
| E3-2 Sklep | `e3-2-przed-sklep-*` (`f4a63cf`) | `e3-2-po-sklep-*` (`357a76e`) |
| E3-3 Koszyk (2 produkty dodane kliknięciami) | `e3-3-przed-koszyk-375-*`, `-1280-*` (`357a76e`) | `e3-3-po-koszyk-375-*`, `-1280-*` (`f3aeab4`) |
| E3-3 Pusty koszyk | `e3-3-przed-koszyk-pusty-*` (`357a76e`) | `e3-3-po-koszyk-pusty-*` (`f3aeab4`) |

Stany (wersja `c6451bd`): `stan-pusty-start-*` (baza bez sklepów), `stan-pusty-oferta-*` (sklep bez produktów),
`stan-blad-start-*`, `stan-blad-sklep-*` (API wyłączone), `stan-offline-start-*`, `stan-offline-sklep-*`
(przeglądarka w trybie offline po wczytaniu). Każdy zrzut ma `_wynik-*.json` (0 żądań do Google, 0 px przewijania
w bok we wszystkich 30). Nowe tryby skryptu: `WAIT_API=none`, `OFFLINE=1`, odsunięcie kursora po `CLICKS`.

Zauważone przy zrzutach (do poprawki): przy minimum zamówienia 0 zł karta i nagłówek sklepu pokazują „min. 0,00 zł"
— powinny nic nie pokazywać.

### Kierunek od właściciela (2026-11-27) — wpływa na dalszą część Etapu 3

- Aplikacja na **prawdziwych sklepach Rapacza** w okolicy Raby Wyżnej: `docs/rapacz/seed-rapacz.mjs` (4 lokalizacje
  z adresami i współrzędnymi OSM, strefy wg kodów: gmina Raba Wyżna 34-721/34-723/34-713, Spytkowice 34-745,
  Rabka-Zdrój 34-700, Klikuszowa 34-404; asortyment przykładowy — do zastąpienia eksportem z kasy; **opłata za dostawę 9,90 zł** w każdej
  strefie — decyzja właściciela 2026-11-27). Tylko lokalnie; na produkcję za zgodą.
- **Lejek bez przewijania** — plan E3-4 rozszerzony (pkt 3a), zatwierdzony przez Codexa po 10 rundach.
- **Sieć sklepów** — klient widzi jeden „Rapacz Market", lokalizację dobiera system: plan
  [`plany/siec-sklepow.md`](../plany/siec-sklepow.md) w przeglądzie Codexa.

## E3-4 — Checkout w 3 krokach (Adres → Termin → Podsumowanie) — LOKALNIE, przed przeglądem Codexa

Plan: [`plany/e3-4-checkout.md`](../plany/e3-4-checkout.md) (zatwierdzony po 10 rundach; **pkt 0 „sieć sklepów"
czeka na przegląd** — limit konta Codexa do 2026-12-14). Właściciel zdecydował (2026-11-28): kodujemy lokalnie teraz,
Codex sprawdza plan i kod razem po powrocie; **bez wdrożenia przed akceptacją Codexa**. Gałąź `siec-sklepow`.

### Co zmieniono

- `features/checkout/checkout_screen.dart` — przepisany: jeden `State`, 3 kroki jako widoki, `ZzStepProgress`,
  przyklejony `ZzActionBar` („Wstecz" + „Dalej" / „Zamów i zapłać" / w trybie testowym „Złóż zamówienie"),
  `PopScope` (systemowe „wstecz" cofa o krok), przenikanie ≤ 250 ms (0 ms przy „ogranicz ruch").
- **Pkt 0 (sieć):** jeden odczyt `GET /ordering/storefronts/{id}/delivery-options` (`deliveryOptionsProvider`,
  klucz: sklep + kod + opcjonalne położenie ze Startu) zamiast `zones`/`slots`/`purchasing-round` — dla każdego
  sklepu (pojedynczy = sam sklep). Krok 1: ulica i numer, kod pocztowy (wstępnie z nagłówka Startu), miejscowość,
  telefon; `deliveryAddress` składany „{ulica}, {kod} {miejscowość}"; żądanie zamówienia ma `postalCode` (+ `latitude`/
  `longitude` tylko, gdy klient udostępnił położenie). Zmiana kodu = nowy odczyt i wyczyszczona strefa/termin.
  `served: false` → „Ten sklep nie dowozi jeszcze pod ten kod pocztowy". Nazwa ani adres lokalizacji nigdzie w UI.
- **Bramki (2.4, 2.10):** „Dalej" tylko przy spełnionych warunkach kroku; odczyt liczy się tylko świeży
  (`hasValue && !isLoading && !isRefreshing && !hasError`); po odświeżeniu wybór spoza listy / bez miejsc / przed
  rundą jest czyszczony z komunikatem; runda w chwili wysyłki z tego samego odczytu.
- **Wysyłka (2.11):** `if (_submitting) return`; brak odpowiedzi, przekroczony czas albo 5xx = niepewny wynik →
  pola i wybory zablokowane, „Ponów wysyłanie (te same dane)" (te same argumenty i klucz) i „Sprawdź w Zamówieniach";
  4xx odblokowuje edycję i pokazuje komunikat serwera; 409 odświeża rundę i terminy, przy zniknięciu terminu —
  „Wybierz termin ponownie" ze skokiem do kroku 2.
- Nowe komponenty `core/ui/zz_checkout.dart`: `ZzStepProgress`, `ZzChoiceCard` (strefa, 48 px), `ZzSlotCard`
  (chip dnia/godziny, 48 px), `ZzEditableRow` (wiersz z „Zmień"), `ZzActionBar`. `ZzSummaryRow` dostał `wideValue`
  (długa wartość „bez opłaty — zamówienie testowe" nie dzieli rzędu na pół). `models/delivery.dart`: `DeliveryOptions`,
  `TimeSlot.hours`; `OrderingRepository`: `getDeliveryOptions`, `checkout(postalCode, latitude, longitude)`.

### Odstępstwa od planu (jawnie)

| Plan | Zrobione | Dlaczego |
|---|---|---|
| Krok 1: 4 pola jedno pod drugim | kod i miejscowość w jednym rzędzie, etykiety zawsze nad polem z przykładem | bez przewijania przy 360 × 600 mieszczą się 2 strefy (pkt 0 gwarantuje do 2); etykieta „Kod pocztowy" w całości |
| 4 strefy bez przewijania (3a) | do 2 stref bez przewijania; 3–4 strefy — lista się przewija, przycisk zawsze widoczny | pkt 0: 4 pola adresu; w sieci `delivery-options` zwraca strefy jednej lokalizacji obejmujące kod (Rapacz: 1) |
| Krok 2: nagłówki „Dzień"/„Godzina" | bez widocznych nagłówków — grupy opisane dla czytnika ekranu | budżet wysokości 8 dni × 12 godzin |
| Kolejność komunikatów 2.4 (runda pierwsza) | runda po adresie i strefie | runda przychodzi z odczytu zależnego od kodu pocztowego (pkt 0) |
| Dokumenty: `legal == null` nie blokowało | ładowanie i błąd dokumentów blokują złożenie (z „Spróbuj ponownie") | ostrzej po stronie klienta (pkt 2.5 — bez wymaganej zgody nie da się złożyć) |
| Tytuł „Dostawa — zamówienie testowe", przycisk „Złóż zamówienie testowe" / „…i przejdź do płatności" | tytuł „Dostawa", przyciski „Złóż zamówienie" (tryb testowy, etykieta w pasku postępu) / „Zamów i zapłać" | ucięte przy 375 px (zrzut z pierwszego przebiegu) |
| 5.8 diff żądań przed/po (`f3aeab4`) | nie robiony | pkt 0 celowo zmienia żądanie (`postalCode`, adres ze struktury); zapisane żądanie z przejścia na żywo poniżej |
| 5.9 zrzuty stanów błędów | stany pokryte testami widżetów; zrzuty PNG tylko ścieżki szczęśliwej | do uzupełnienia przy przeglądzie Codexa |

Testy widżetów ładują prawdziwe czcionki Inter/Poppins (`test/support/app_fonts.dart`) — domyślna czcionka testów
ma kwadratowe znaki i zawijała teksty częściej niż telefon (fałszywe przekroczenia wysokości).

### Wyniki

- `flutter analyze` — 0 uwag; `flutter test` — **176/176** (nowy `checkout_flow_test.dart`: 27 testów — dokładne
  żądanie, kod ze Startu i zmiana kodu, bramki kroku 1, „nie dowozimy", 0 stref, brak auto-wyboru strefy, 4 i 2 strefy,
  8 dni × 12 godzin, brak rundy, brak miejsc, krok 3 z wymaganą zgodą + 3 dokumentami + długim adresem + trybem
  testowym bez przewijania, tester zablokowany, podwójne dotknięcie, niepewny wynik (brak sieci, 500), 400, 409,
  odświeżanie i błąd odświeżenia, dokumenty, wstecz/PopScope, zmiana strefy, klawiatura 260 px, tekst 130 % z
  przejściem „Dalej" przez pola, 1280 px, pola ≥ 48 px, „ogranicz ruch", etykieta dla czytnika, model, kształt żądania).
- **Przejście na żywo** (lokalne API z gałęzi `siec-sklepow`, świeża baza, seed Rapacz Market, `Pilot__PaymentMode=test`,
  konto testera tej bazy, bezgłowy Edge + CDP, klikanie przez drzewo semantyki): Start (jedna witryna) → sklep → 2
  produkty → koszyk → krok 1 → krok 2 → krok 3 → zamówienie testowe → śledzenie, w 375 × 667 i 1280 × 800.
  Serwer przydzielił zamówienie z kodem 34-721 do lokalizacji „Raba Wyżna" (witryna „Rapacz Market").
  Zrzuty: `zrzuty-etap-3/e34/`; żądanie (zredagowane: token koszyka, ulica, telefon; nagłówki bez wartości):
  `zrzuty-etap-3/e34/checkout-request.json` — `expectedRoundStartsAtUtc` równe `round.startsAtUtc` z odczytu,
  `postalCode` = kod w adresie, nagłówek `Idempotency-Key`.

### Otwarte

- Przegląd Codexa: plan pkt 0 + kod E3-4 + kod sieci sklepów (serwer i panel) — po 2026-12-14.
- Sprawdzenie na telefonie właściciela (klawiatura systemowa, autouzupełnianie adresu).
- Zrzuty stanów błędów (5.9).

## E3-5 — Zamówienia i śledzenie — LOKALNIE

Baza: `9a26dae` (E3-4). Ryzyko wg planu: niskie. Zakres: oś statusu, karta terminu dostawy, animacja zmiany statusu.
Jedna drobna zmiana serwera (tylko nowe pola w odpowiedzi, bez migracji), poza tym sama aplikacja.

### Co zmieniono

| Element | Przed | Po |
|---|---|---|
| Lista „Moje zamówienia" | „Nr 1305ebb1", data złożenia, kwota, status — wszystko jednym ciągiem | tytuł „Zamówienia"; sekcje **W toku** i **Wcześniejsze** (same zakończone → „Twoje zamówienia"); karta `ZzOrderCard`: sklep (w sieci — „Rapacz Market"), status, **„Dostawa: Dziś, 17:00–19:00"** (po dostawie „Dostarczono 28.11 12:09", anulowane — data złożenia), „2 produkty · 17,18 zł", plakietka „Testowe" |
| Pusty stan | „Brak zamówień" | „Nie masz jeszcze zamówień" + przycisk **„Zacznij zakupy"** (→ Start) |
| Błąd listy | tekst wyjątku (`e.toString()`) | komunikat z API albo „Nie udało się wczytać zamówień. Sprawdź połączenie…" + „Spróbuj ponownie" |
| Powrót ze śledzenia | lista nieodświeżona | lista odświeżana po powrocie (status mógł się zmienić) |
| Góra śledzenia | numer + pigułka statusu | karta `ZzDeliveryCard`: nagłówek statusu („Kompletujemy Twoje zakupy" / „Kierowca jest w drodze" / „Zakupy dostarczone" / „Zamówienie anulowane") z ikoną kroku, opis, **termin dostawy** jako główna informacja, runda zakupów; kolor wg tonu (w toku / dostarczone / anulowane) |
| Zmiana statusu | skok bez przejścia | nagłówek przechodzi płynnie (zanik + przesunięcie 250 ms), węzły i łączniki osi zmieniają kolor płynnie; czytnik ekranu ogłasza nowy status (`liveRegion`); przy „ogranicz ruch" — od razu |
| Odświeżanie | co 5 s także w tle; nieudane ciche odświeżenie niewidoczne | co 5 s tylko na pierwszym planie (`AppLifecycleListener`: w tle stop, po powrocie od razu odczyt); po nieudanym — dane zostają + dopisek „Nie udało się odświeżyć statusu — spróbujemy ponownie za chwilę"; po stanie końcowym koniec odpytywania |
| Przycisk w pasku | zawsze „✕" → Start | z listy — strzałka wstecz; po złożeniu zamówienia (bez historii) — „✕" → Start |
| Etykieta `ReadyForPickup` | „Gotowe do odbioru" (klient myśli, że ma odebrać sam) | **„Spakowane"** (pigułka i oś); nagłówek „Zakupy spakowane — czekają na kierowcę" |
| Baner zamówienia testowego | nad osią; „…a dostawę widzisz poniżej" (po zmianie układu nieprawda) | pod osią, przy podsumowaniu; „…termin i postęp widzisz na tym ekranie"; w podsumowaniu „Wartość zamówienia" zamiast „Razem" |

Serwer (`OrderingDtos.cs`, `OrderingService.cs`): `OrderDto` dostał opcjonalne `StoreName`; `GET /ordering/orders/mine`
zwraca teraz okno dostawy (`deliveryDate/StartTime/EndTime` — wcześniej tylko pojedynczy odczyt) i nazwę sklepu,
sloty i nazwy po jednym zapytaniu (bez N+1); `GET /ordering/orders/{id}` — też nazwę. `StoreId` zamówienia to
witryna, więc w sieci klient widzi „Rapacz Market", **nigdy lokalizacji realizującej** (test to sprawdza). Stare
aplikacje ignorują nowe pola; nowa aplikacja działa ze starym API (bez nazwy → „Zamówienie nr …", bez terminu na
liście → data złożenia).

Nowe w `core/ui`: `zz_orders.dart` (`ZzOrderCard`, `ZzDeliveryCard`, `OrderTone`, `orderWhenLabel`); teksty statusów
w `features/orders/order_status_copy.dart` (bez obietnic spoza reguł pilotażu — np. nic o zwrotach przy anulowaniu).

### Wyniki

- `flutter analyze` — 0 uwag; `flutter test` — **194/194** (nowy `orders_screens_test.dart`: 18 testów — model,
  sekcje i treść karty, jedna sekcja, pusty stan z przejściem, błąd bez tekstu wyjątku + ponowienie, dotknięcie →
  śledzenie → wstecz → odświeżona lista, 360 × 600 przy 100 % i 130 %, karta statusu, zmiana statusu z przejściem i
  `liveRegion`, „ogranicz ruch", dopisek po nieudanym odświeżeniu i jego zdjęcie, koniec odpytywania po dostawie,
  anulowane, błąd pierwszego odczytu, tryb testowy, termin widoczny bez przewijania przy 360 × 600 / 130 %);
  `order_timeline_test` i `brand_icons_test` — nowa etykieta „Spakowane".
- `dotnet test` — **299/299** (w `StoreChainTests` lista klienta: nazwa witryny, termin, brak nazwy lokalizacji).
- **Zrzuty na żywo** (`zrzuty-etap-3/e35/`, każdy 375×812 i 1280×900, 0 px przewijania w bok): lokalne API z tego
  drzewa, świeża baza, `docs/rapacz/seed-rapacz.mjs`, `Pilot__PaymentMode=test`, 3 zamówienia złożone prawdziwym
  checkoutem w przeglądarce, potem statusy ustawione w tej lokalnej bazie (w toku / dostarczone / anulowane).
  „Przed" zbudowane z `9a26dae`, „po" z drzewa roboczego — to samo API (nowe pola są dodatkowe, stara wersja je
  pomija). Pliki: `e3-5-{przed,po}-zamowienia-*`, `-sledzenie-w-toku-*`, `-sledzenie-dostarczone-*`,
  `-sledzenie-anulowane-*`; stany (wersja „po"): `stan-pusty-*` (konto bez zamówień), `stan-blad-*` (żądanie listy
  zablokowane w przeglądarce), `stan-offline-*` (przeglądarka offline → pasek „Brak połączenia z internetem" +
  błąd z ponowieniem). Ładowanie — szkielet listy bez zmian (testy E2).
- Poprawki po zrzutach (w tym commicie): ikona karty statusu wg kroku (było: zawsze skuter), baner testowy przeniesiony
  i bez „poniżej", odstęp pod nagłówkami sekcji listy.

### Otwarte

- Przegląd Codexa (razem z E3-4 i siecią sklepów) — po 2026-12-14.
- Zmiany statusu w panelu (przez sklep i kierowcę) przetestowane tu tylko ustawieniem statusu w lokalnej bazie;
  pełny przebieg sklep → kierowca → klient na żywo przy próbie generalnej przed wdrożeniem.

## E3-6 — Logowanie, rejestracja, reset hasła — LOKALNIE

Baza: `8c96dfb` (E3-5). Ryzyko wg planu: niskie. Zakres: układ z ilustracją; **pola i reguły walidacji bez zmian**.
Bez zmian serwera.

### Co zmieniono

| Element | Przed | Po |
|---|---|---|
| Układ | tekst + pola na pustym tle | `ZzAuthLayout`: maskotka-dostawca (`illustrations/mascot.svg`), nagłówek, opis, formularz; **telefon** — ilustracja nad formularzem, chowana przy otwartej klawiaturze (stan klawiatury z okna, bo `Scaffold` zdejmuje go z `MediaQuery` treści) i w rejestracji na niskim ekranie (< 700 px); **≥ 840 px** — panel marki z ilustracją i trzema faktami („Ty wybierasz dzień i godziny dostawy" itd. — bez obietnic spoza pilotażu) + formularz 420 px |
| Logowanie ↔ rejestracja | link na dole „Nie masz konta? Zarejestruj się" | przełącznik `ZzModeSwitch` „Logowanie / Rejestracja" na górze (48 px, semantyka zaznaczenia); błąd poprzedniego trybu znika przy zmianie |
| Komunikaty błędów | `SnackBar` (znika po kilku s, zasłania dół) | `ZzFieldError` pod przyciskiem, z ikoną, `liveRegion` (czytnik ekranu odczytuje); **te same reguły w tej samej kolejności i z tą samą treścią** (`_validate`) |
| „Nie pamiętasz hasła?" | osobny link pod przełącznikiem | pod polem hasła, do prawej (wzorzec znany z innych aplikacji); dalej przenosi wpisany e-mail |
| Autouzupełnianie | brak podpowiedzi | `AutofillGroup` + `email`, `password` / `newPassword`, `name`; „Dalej" na klawiaturze przechodzi przez pola rejestracji, „Gotowe" wysyła |
| Przycisk „Kontynuuj z Google" | zawsze widoczny; bez konfiguracji pokazywał „będzie dostępne po konfiguracji" | **ukryty, dopóki `AppConfig.googleSignInEnabled` = false** (stała w kodzie — dziś false), bez martwego przycisku; po włączeniu zachowanie jak dotąd |
| Reset — formularz | ten sam tekst, pole, przycisk | w `ZzAuthLayout` z maskotką; „Wróć do logowania" także przed wysłaniem |
| Reset — po wysłaniu | ikona koperty, „Wyślij ponownie" przed „Wróć do logowania" | ilustracja sukcesu (`state_success.svg`); kroki „Co dalej?" ponumerowane (`ZzInfoList`); główny przycisk „Wróć do logowania", pod nim „Wyślij ponownie za N s"; treść odpowiedzi (bez zdradzania, czy konto istnieje) i odliczanie 60 s bez zmian |
| Lokalne elementy | `_InfoBox`, `_MockMailNotice`, `_ErrorText` w `forgot_password_screen.dart` | przeniesione do `core/ui/zz_auth.dart` jako `ZzInfoList`, `ZzMockMailNotice`, `ZzFieldError` (mapowanie z planu E2-3) |
| Szerokość trasy | `/login`, `/forgot-password` w kolumnie 640 px | 1040 px (miejsce na panel marki) |

Przy okazji — zaległości z E3-5 (w tym commicie): pusty stan zamówień ma ilustrację `state_no_orders.svg` (było
stare `empty_box.svg`); oś statusów (`OrderTimeline`, węzeł, kolejność, etykiety, ikony kroków) przeniesiona z ekranu
śledzenia do `core/ui/zz_orders.dart` — plan E2-3 przypisał `_StatusNode` do E3-5. Poza `_AddressCard` (E3-7) w
`lib/features` nie zostały lokalne karty ani przyciski.

### Wyniki

- `flutter analyze` — 0 uwag; `flutter test` — **208/208** (nowy `auth_screens_test.dart`: 14 testów — przełącznik
  trybu i znikanie błędu, każda reguła walidacji pod przyciskiem i brak `SnackBar`, rejestracja → cel, błąd z serwera
  z `liveRegion`, logowanie z klawiatury → cel, podpowiedzi autouzupełniania, brak przycisku Google, przeniesienie
  e-maila do resetu, 360 × 600 przy 100 % i 130 % (przycisk bez przewijania, ilustracja widoczna), rejestracja 360 × 600
  bez ilustracji z przyciskiem bez przewijania, rejestracja 130 % bez przepełnień, klawiatura chowa ilustrację,
  1280 px z panelem i formularzem ≤ 420 px, reset: ilustracja sukcesu + kroki + odliczanie, błąd walidacji);
  dotychczasowe `forgot_password_test` (6) i `qr_entry_flow_test` przechodzą bez zmian.
- **Zrzuty** (`zrzuty-etap-3/e36/`, 375×812 i 1280×900, 0 px przewijania w bok): lokalne API (świeża pusta baza;
  poczta-atrapa, więc widać ostrzeżenie „Poczta w tym środowisku to atrapa"), „przed" zbudowane z `8c96dfb`, „po" z
  drzewa roboczego: `e3-6-{przed,po}-logowanie-*`, `-rejestracja-*`, `-reset-*`, `-reset-wyslany-*`; stan błędu:
  `e3-6-po-logowanie-blad-*` (puste pola → „Podaj e-mail i hasło." pod przyciskiem). Ładowanie — spinner w przycisku
  bez zmian; offline — globalny pasek „Brak połączenia" + komunikat sieci pod przyciskiem (reset: test
  `network error is explained`).
- Poprawki po zrzutach: tło przełącznika (zlewało się z tłem strony), panel marki nie rozciąga się na całą wysokość.

### Otwarte

- Przycisk Google: ukryty do czasu wdrożenia logowania Google w aplikacji — do potwierdzenia przez właściciela.
- Przegląd Codexa — razem z E3-4, E3-5 i siecią sklepów, po 2026-12-14.

## E3-7 — Konto, adresy, powiadomienia, opinie — LOKALNIE

Baza: `79a6b22` (E3-6). Ryzyko wg planu: niskie. Zakres: porządek sekcji, karty. Bez zmian serwera; **reguły
walidacji formularzy bez zmian**.

### Co zmieniono

| Ekran | Przed | Po |
|---|---|---|
| Konto | karta z ikoną konta; jedna karta z 5 pozycjami w przypadkowej kolejności; `SegmentedButton` wyglądu | `ZzProfileHeader` (inicjały, imię, e-mail); sekcje **Zakupy** (Moje zamówienia, Moje adresy z opisem), **Konto** (Powiadomienia z **licznikiem nieprzeczytanych**, Zmień hasło), **Pomoc** (Zgłoś uwagę), **Wygląd** (`ZzModeSwitch` System/Jasny/Ciemny); `ZzMenuGroup` + `ZzMenuRow` (≥ 56 px, etykieta z liczbą nowych dla czytnika); „Moje zamówienia" przełącza zakładkę (`go`) zamiast nakładać ją na stos |
| Moje adresy | `_AddressCard` (lokalna), usuwanie **bez potwierdzenia**, błąd „Ustaw domyślny"/„Usuń" ginął bez śladu (nieobsłużony wyjątek), błąd listy = tekst wyjątku | `ZzAddressCard` w `core/ui` (domyślny na górze, obrys marki, ikona miejsca); **„Usunąć adres?"** z „Anuluj"; błąd akcji → komunikat; błąd listy → `ErrorView` z ponowieniem; pusty stan z przyciskiem „Dodaj adres" (pływający przycisk dopiero przy niepustej liście) |
| Formularz adresu | `_AddressForm` (lokalny), błędy w `SnackBar` (pod arkuszem — niewidoczne), etykiety „Kod poczt…", „Nr lokalu (op…" ucięte przy 375 px | `ZzAddressForm` w `core/ui` (zapis przez `onSave`, bez zależności od providerów); błędy pod przyciskiem (`ZzFieldError`), te same reguły; etykiety zawsze uniesione + podpowiedzi („00-000", „opcjonalnie"); autouzupełnianie (ulica, kod, miasto); uchwyt arkusza |
| Powiadomienia | lista z ikoną dzwonka, sam tytuł i data; dotknięcie tylko oznacza jako przeczytane; dzwonek nie odświeżał się | sekcje **Nowe / Wcześniejsze**; `ZzNotificationCard` z ikoną rodzaju, opisem (np. „Kierowca jest w drodze.") i czasem; **dotknięcie → przeczytane + otwarcie zamówienia** (numer z `payload`, `{"OrderId":…}`); licznik w dzwonku i w Koncie odświeżany; pusty stan z opisem, błąd bez tekstu wyjątku |
| Zgłoś uwagę | `SegmentedButton`, błędy w `SnackBar` | `ZzModeSwitch` Błąd/Pomysł/Inne; błędy pod przyciskiem; reguły bez zmian (podziękowanie po wysłaniu nadal w pasku — ekran się zamyka) |
| Zmiana hasła | błędy w `SnackBar` | błędy pod przyciskiem, te same reguły; podpowiedzi autouzupełniania (obecne / nowe hasło) |

Opisy powiadomień są po stronie aplikacji (API zwraca tylko szablon) i nie powtarzają tekstu serwera „Oczekuje na
płatność" — przy zamówieniach testowych pilotażu byłby nieprawdziwy. Po E3-7 w `lib/features` nie ma lokalnych kart ani
przycisków (kryterium E2-3 „po Etapie 3").

### Wyniki

- `flutter analyze` — 0 uwag; `flutter test` — **224/224** (nowy `account_screens_test.dart`: 16 testów — inicjały,
  numer zamówienia z `payload` i opisy, sekcje + licznik + etykieta dla czytnika + zmiana wyglądu, przejście do adresów,
  Konto 360 × 600 / 130 %, formularz adresu (każda reguła pod przyciskiem, brak `SnackBar`, zapis → lista), błąd
  zapisu z serwera w formularzu, domyślny na górze + usuwanie z potwierdzeniem i anulowaniem, błąd „Ustaw domyślny"
  widoczny, adresy i formularz 360 × 600 / 130 %, powiadomienia: sekcje, dotknięcie → przeczytane + zamówienie +
  odświeżenie, nieaktywne przeczytane bez zamówienia, pusty stan, błąd bez tekstu wyjątku, 130 %; zgłoszenie uwagi z
  rodzajem; zmiana hasła — reguły i błąd serwera); `verify_email_card_test` bez zmian.
- **Zrzuty** (`zrzuty-etap-3/e37/`, 375×812 i 1280×900, 0 px przewijania w bok): lokalne API (świeża baza, seed
  Rapacz, `Pilot__PaymentMode=test`), konto z 2 adresami i 2 powiadomieniami (powitanie + zamówienie złożone
  prawdziwym checkoutem), „przed" z `79a6b22`, „po" z drzewa: `e3-7-{przed,po}-konto-*`, `-adresy-*`,
  `-adres-formularz-*`, `-powiadomienia-*`, `-uwaga-*`, `-haslo-*`; błąd: `e3-7-po-haslo-blad-*`.
- Poprawka po zrzutach: ucięte etykiety formularza adresu.

### Otwarte

- Przegląd Codexa — razem z E3-4…E3-7 i siecią sklepów, po 2026-12-14.

## E3-8 — Start aplikacji i plansze powitalne — LOKALNIE

Baza: `2397d11` (E3-7). Ryzyko wg planu: średnie (zmiana przekierowań przy starcie). Kryterium: wejście z kodu QR
pomija plansze. Bez zmian serwera i bez nowych bibliotek (F-4).

### Co zmieniono

| Element | Przed | Po |
|---|---|---|
| Ekran startowy (`features/splash`) | logo + kółko ładowania | maskotka wjeżdża z lewej, potem pojawia się logo (900 ms, limit spec. 1 200 ms); **animacja niczego nie opóźnia** — splash jest widoczny tylko na czas przywracania sesji; kółko pojawia się dopiero po 0,9 s (szybki start bez migania), po 6 s dopisek „Łączymy się z serwerem — to może chwilę potrwać." (`liveRegion`; uśpiony serwer Render); „ogranicz ruch" → od razu stan końcowy |
| Plansze powitalne (nowe `features/onboarding`) | brak | 3 plansze z ilustracjami E1-4 (sklepy, stałe godziny zakupów, dostawa), „Pomiń" na planszach 1–2, „Dalej" / „Zaczynamy", kropki postępu („Plansza N z 3" dla czytnika), przesuwanie palcem i myszą; kolumna do 520 px; „ogranicz ruch" → zmiana planszy bez animacji; mieści się w 360 × 600 także przy tekście 130 % (przy skrajnie niskim ekranie ilustracja znika, tekst może się przewinąć — nic nie jest ucinane) |
| Kiedy plansze (`app_router.dart`, `onboarding_state.dart`) | — | tylko przy **pierwszym zwykłym uruchomieniu** (adres `/` — ikona aplikacji / start PWA), dla niezalogowanego. **Wejście z linku (kod QR `/s/{slug}`, powiadomienie, `/search` itd.) albo zapamiętana sesja → od razu do celu i plansze już się nie pokażą.** Stan w magazynie aplikacji (`zz_onboarding_seen`); do czasu odczytu aplikacja zostaje na splashu (bez mignięcia). Po obejrzeniu adres `/onboarding` („Wstecz") prowadzi na stronę główną |

Teksty plansz bez obietnic, których sklep nie składa (bez godzin, cen i czasów dostawy).

### Wyniki

- `flutter analyze` — 0 uwag; `flutter test` — **239/239** (nowy `onboarding_test.dart`: 15 testów — trzy plansze i
  „Zaczynamy" zapisuje stan, „Pomiń" + kolejne uruchomienie bez plansz, **wejście z QR omija plansze teraz i przy
  następnym uruchomieniu**, wejście z `/search`, zalogowany klient, `/onboarding` po obejrzeniu, przesunięcie palcem
  i myszą, „ogranicz ruch", 360 × 600 przy 100 % i 130 % (ilustracja, opis nad przyciskiem, przycisk ≥ 48 px),
  1280 px, splash: kolejność maskotka → logo i limit 1 200 ms, „ogranicz ruch", wskaźnik i dopisek). `qr_entry_flow_test`
  i testy układu całej aplikacji bez zmian — przechodzą.
- **Zrzuty** (`zrzuty-etap-3/e38/`, prawdziwa przeglądarka Edge, wersja release, świeży profil przy każdym przebiegu,
  0 px przewijania w bok): plansze 375×812, 360×600, ciemne 375×812, 1280×800; `e3-8-qr-bez-plansz-*` (adres po
  wejściu `/s/rapacz-market?src=qr`, potem `/` → `/stores`); splash: `e3-8-start-0-*` (ładowanie strony z
  `index.html`, przed startem Fluttera), `-1-animacja-*`, `-2-wolny-serwer-*`. Do zrzutów splasha i stron użyłem
  lokalnej atrapy API (sztuczne tokeny, odświeżenie sesji opóźnione o 9 s) — bez bazy i bez prawdziwych kont.
- Poprawka po zrzutach: nieaktywne kropki postępu były prawie niewidoczne (kolor obrysu na tle) → przygaszony kolor tekstu.

### Otwarte

- Ekran ładowania z `index.html` (przed startem Fluttera) wygląda inaczej niż splash (sam napis, inne położenie) —
  przejście jest widoczne przy wolnym łączu. Można go upodobnić (maskotka + logo w HTML) przy E3-9 lub planie PWA.
- Przegląd Codexa — razem z E3-4…E3-7 i siecią sklepów, po 2026-12-14.

## E3-9 — Komunikaty i mikrointerakcje — LOKALNIE

Baza: `d4fcba3` (E3-8). Ryzyko wg planu: niskie. Kryterium: wszystko wyłączane przy „ogranicz ruch". Bez zmian serwera,
bez nowych bibliotek (F-4); czasy ze spec. ruchu (`design-system.md` §6).

### Co zmieniono

| Element | Przed | Po |
|---|---|---|
| Krótkie komunikaty | 7 miejsc budowało własny `SnackBar` (sam tekst, kolejka kilku pasków, ten sam czas dla błędu i sukcesu) | `showZzMessage` / `zzMessageOn` w `core/ui/zz_feedback.dart`: ikona rodzaju (informacja / sukces / błąd), nowy komunikat zastępuje poprzedni, błąd 6 s, reszta 4 s. Użyte w: adresy (błąd akcji), zmiana hasła i zgłoszenie uwagi (sukces), checkout (dokument), start (lokalizacja), płatność (strona bramki). Test pilnuje, że w `lib/features` nie ma już `SnackBar(` |
| Plakietka koszyka | dwie różne: żółta `Badge` w nawigacji, turkusowa w pasku sklepu; bez ruchu | jedna `ZzCartBadge` (akcent w obu motywach, „w koszyku: N" dla czytnika) w nawigacji dolnej, bocznej i w pasku sklepu; **podskok 1 → 1,2 → 1 (200 + 250 ms)** po dodaniu produktu (`ZzBump`), bez podskoku przy usuwaniu |
| Licznik `− n +` | cyfra z przenikaniem | **cyfra przesuwa się**: więcej — nowa od dołu, mniej — od góry (120 ms), stara wyjeżdża w przeciwną stronę |
| Zmiana zakładki | natychmiastowa podmiana | **przenikanie 120 ms** (`CustomTransitionPage`), bez przesuwania całych ekranów |
| Zamówienie przyjęte | — (płatność: statyczna grafika `success.svg`) | `ZzSuccessMark`: koło skaluje się (120 ms), potem „✓" rysuje się kreską (130 ms); na **płatności potwierdzonej** i na **śledzeniu prosto po złożeniu zamówienia testowego** (nad kartą statusu „Dziękujemy za zamówienie"; znacznik w pamięci przejścia — odświeżenie strony ani wejście z listy go nie powtarza). Kolor znaku zależny od motywu (kontrast na jasnym i ciemnym kole) |

„Ogranicz ruch": podskok, przesunięcie cyfry, przenikanie zakładek i znak sukcesu — od razu stan końcowy (testy).
Checkout (E3-4, czeka na przegląd Codexa): jedyne zmiany to komunikat o dokumencie i znacznik przejścia na śledzenie —
żądania sieciowe bez zmian.

### Wyniki

- `flutter analyze` — 0 uwag; `flutter test` — **253/253** (nowy `microinteractions_test.dart`: 14 testów — komunikat:
  ikona, zastępowanie, czasy 4/6 s, brak `SnackBar(` w ekranach; podskok 1,2 przy 200 ms i powrót przy 450 ms, brak przy
  spadku i „ogranicz ruch"; plakietka (akcent, etykieta); cyfra od dołu/od góry, „ogranicz ruch"; znak sukcesu 250 ms,
  „ogranicz ruch"; śledzenie po złożeniu ze znakiem nad kartą i bez znaku przy zwykłym otwarciu; przenikanie zakładek —
  przez 60 ms oba ekrany, po 140 ms tylko nowy; „ogranicz ruch" — natychmiast).
- **Zrzuty** (`zrzuty-etap-3/e39/`, Edge, wersja release, lokalna atrapa API — sklep z 3 produktami, koszyk w pamięci,
  sztuczne tokeny; 0 px przewijania w bok): `e3-9-koszyk-1-dodano-*`, `-koszyk-2-w-trakcie-*` (≈ 90 ms po „+":
  powiększona plakietka, cyfra w ruchu), `-koszyk-3-po-*` (375×812, 1280×800, ciemny), `-komunikat-sukces-*` („Hasło
  zmienione." z ikoną), `-platnosc-potwierdzona-*` (jasny i ciemny).
- Poprawki po zrzutach: dwie różne plakietki koszyka → jedna; powtórzony nagłówek „Zamówienie przyjęte" nad kartą o tej
  samej treści → „Dziękujemy za zamówienie".

### Otwarte

- Ekran ładowania z `index.html` (z E3-8) — nadal do upodobnienia przy planie PWA.
- Przegląd Codexa — razem z E3-4…E3-8 i siecią sklepów, po 2026-12-14.

## E3-10 — Zakładka Szukaj — LOKALNIE

Baza: `a015342` (E3-9). Ryzyko wg planu: niskie. Zakres po decyzji F-7 (właściciel 2026-11-24: zakupy w jednym sklepie):
**bez wyszukiwania produktów we wszystkich sklepach** — zakładka szuka sklepów po nazwie i miejscowości (od E2-6),
produkty szuka się w ofercie sklepu (E3-2). Bez zmian serwera.

### Co zmieniono

| Element | Przed | Po |
|---|---|---|
| Pole wyszukiwania (`ZzSearchField`, też w sklepie) | kasowanie znak po znaku | przycisk **„Wyczyść"**, gdy w polu jest tekst; przy pustym polu bez zarezerwowanego miejsca (pełna podpowiedź) |
| Lista | same karty | nagłówek „Sklepy w okolicy" / „Dowożą pod kod 34-721" (filtr kodu ze Startu) / **„Wyniki: 2 sklepy"** (odmiana: 1 sklep, 2–4 sklepy, 5+ sklepów, 12–14 sklepów) jako `liveRegion` — czytnik słyszy liczbę przy pisaniu; przewinięcie chowa klawiaturę; pociągnięcie odświeża |
| Brak wyników | „Sprawdź pisownię…" | + gdy działa filtr kodu: wśród jakich sklepów szukamy; + **„Szukasz produktu? Otwórz sklep — ma własną wyszukiwarkę."** (F-7); przycisk „Wyczyść wyszukiwanie" |
| Brak sklepów pod kod | „W Twojej okolicy nie ma…" | z kodem: „Pod kod … nie dowozi jeszcze żaden sklep. Kod zmienisz na Starcie." |
| Błąd | `e.toString()` — przy 503 „Wystąpił błąd (503). Spróbuj ponownie." | `storesErrorText`: 5xx → „Serwer chwilowo nie odpowiada. Spróbuj ponownie za chwilę.", brak sieci → komunikat klienta API, inny wyjątek → ogólna podpowiedź; nigdy treść wyjątku |

### Wyniki

- `flutter analyze` — 0 uwag; `flutter test` — **265/265** (nowy `search_screen_test.dart`: 12 testów — odmiana liczby,
  nagłówek i zawężanie bez polskich znaków z liczbą wyników (nagłówek dla czytnika), „Wyczyść" w polu, puste pole bez
  przycisku, brak wyników z podpowiedzią i „Wyczyść wyszukiwanie", filtr kodu w nagłówku i podpowiedzi, brak sklepów pod
  kod, błąd bez treści wyjątku, błąd z API, tekst błędu 5xx, przejście do sklepu, 360 × 600 przy 130 %);
  test bezpośredniego wejścia na `/search` z E2-6 bez zmian.
- **Zrzuty** (`zrzuty-etap-3/e310/`, Edge, wersja release, lokalna atrapa API z 3 sklepami; 0 px przewijania w bok):
  „przed" z `a015342`, „po" z drzewa: `e3-10-{przed,po}-wszystkie-*`, `-wyniki-*` („rab"), `-brak-wynikow-*` („mleko"),
  `-blad-sieci-*` (503); „po" także 1280×800 i ciemny 375×812.
- Poprawki po zrzutach: ucięta podpowiedź pustego pola (miejsce na niewidoczny przycisk), numer błędu 503 w komunikacie.

### Otwarte

- Przegląd Codexa — razem z E3-4…E3-9 i siecią sklepów, po 2026-12-14.

## Etap 3 — stan na 2026-11-28

Wszystkie zadania planu (E3-1…E3-10) zrobione: E3-1a, E3-2, E3-3 i E3-1b na `main` (E3-1b wdrożone); E3-4…E3-10 lokalnie
na gałęzi `siec-sklepow` (niewypchniętej), razem z siecią sklepów. Nowej wersji aplikacji **nie wdrożono**. Przed
wdrożeniem: przegląd Codexa (E3-4 sekcja 0 + kod, E3-5…E3-10, sieć sklepów — po 2026-12-14), test na telefonie
właściciela, próba pełnego obiegu sklep → kierowca → klient, kopia bazy produkcyjnej i zgoda właściciela.

## Wdrożenie E3-4…E3-10 i sieci sklepów — 2026-12-01 (zgoda właściciela)

Właściciel 2026-12-01: zgoda na próbę pełnego obiegu, kopię bazy produkcyjnej i wdrożenie. **Przegląd Codexa jeszcze się
nie odbył** (limit konta do 2026-12-14) — wdrożenie przed nim, na wyraźną decyzję właściciela; przegląd zostaje do zrobienia.

| Krok | Wynik |
|---|---|
| Kopia bazy produkcyjnej | `Dokumenty\Dowozka-kopie-bazy\neondb-przed-etap3-siec-20261201-004408.dump` (129 256 B, SHA256 `B01B481D…7DBBFD42`, 63 tabele) |
| Odtworzenie kopii (PostgreSQL 18, lokalnie) | 63 tabele, liczby wierszy identyczne z produkcją |
| Migracje na kopii (`Catalog_StoreChain`, `Ordering_StoreChainFulfillment`) | wykonane przy starcie nowego API; tylko nowe kolumny + uzupełnienie `FulfillmentStoreId = StoreId` dla istniejącego zamówienia; pozostałe dane bez zmian |
| Próba pełnego obiegu na kopii (jednorazowe konta, API) | klient-tester składa zamówienie testowe (Rapacz — Rynek, 37,94 zł, tryb test; poniżej minimum 20 zł — poprawnie odrzucone) → sklep: potwierdź, kompletuj, spakowane → dostawa powstaje ze zdarzenia (4,9 s) → operator przydziela kierowcy → kierowca widzi adres, odbiera (klient: „W dostawie"), dostarcza (klient: „Dostarczone", 15,5 s) → 5 powiadomień klienta. Lista „Zamówienia" z nazwą sklepu i terminem |
| Wypchnięcie | `origin/main` 7e6b51c → `accbffc` (fast-forward, 15 commitów; `git ls-remote` potwierdza) |
| Serwer (Render) | nowa wersja po ~80 s (`/api/ordering/storefronts/{id}/delivery-options` 404 → 200), `/health/ready` 200; produkcja po wdrożeniu: +1 migracja w Catalog i Ordering, **wszystkie inne tabele bez zmian** (porównanie liczb wierszy) |
| Projekcje | `POST /api/catalog/admin/resync-projections` → 200, 4 sklepy |
| Panel (`panel.dowózka.pl`) | zbudowany z `accbffc`, 36 plików przez FTPS (kopia nadpisanych plików w notatniku sesji; serwerowy `.htaccess` nietknięty); na serwerze `main-FPSQKXXT.js` = lokalny build |
| Aplikacja (`app.dowózka.pl`) | `build-app.ps1 -ConfirmProduction`, 118 plików (wejściowe na końcu), `.htaccess` identyczny z serwerowym, `main.dart.js` na serwerze = lokalny (SHA-256); czysty profil przeglądarki: `/` → plansze powitalne → „Pomiń" → Start z rundami; `/s/demo-rapacz-rynek` — oferta ze zdjęciami |

**Uwagi z produkcji (nie są częścią wdrożenia, czekają na decyzję właściciela):** brak terminów dostawy po 28.11 (`slots: []`
— zamówienia nie da się złożyć, dopóki sklep/administrator nie doda terminów); strefa „Dostawa" ma opłatę 8,00 zł, a ustalona
opłata to 9,90 zł; w produkcji są sklepy demonstracyjne (Kraków), nie dane Rapacza z Raby Wyżnej.
