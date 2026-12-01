from gen import *

# ---------- S01 Start sklepu ----------
steps = [
    ('Profil sklepu', 'nazwa, logo, adresy 4 lokalizacji', True, None),
    ('Asortyment', '412 produktów z pliku z programu kasowego', True, None),
    ('Strefy dostaw', '4 lokalizacje · 6 kodów pocztowych · 9,90 zł', True, None),
    ('Rundy i terminy', 'rundy sieci 12:00 i 16:00, pon.–sob.', True, None),
    ('Regulamin i polityka prywatności', 'linki do dokumentów sklepu — klient akceptuje je przy zamówieniu', False, 'Dodaj dokumenty'),
    ('Płatności (Przelewy24)', 'w pilotażu zamówienia są testowe — podłączymy po pilotażu', False, 'Później'),
]
st = ''
for i, (t, d, done, act) in enumerate(steps):
    mark = (f'<span style="width: 34px; height: 34px; border-radius: 50%; background: {"#15803D" if done else "#FFFFFF"}; '
            f'border: 2px solid {"#15803D" if done else "#C9D6D6"}; display: flex; align-items: center; justify-content: center; '
            f'flex: none; color: {MUTED}; font-weight: 700; font-size: 14px">{icon("check", 17, "#FFFFFF", 3) if done else i + 1}</span>')
    right = pill('Gotowe', 'success') if done else btn(act, 'primary' if act != 'Później' else 'secondary', small=True)
    st += (f'<li style="display: flex; align-items: center; gap: 16px; padding: 16px 0; border-top: 1px solid {LINE2}">{mark}'
           f'<div style="flex: 1; min-width: 0">{strong(t, d)}</div>{right}</li>')
s01 = header('Start sklepu', 'Sześć kroków do pierwszego zamówienia. Postęp widzi też zespół Dowózka.pl.', eyebrow='Rapacz Market')
s01 += two(card(f'<div style="display: flex; align-items: center; gap: 16px; margin-bottom: 6px">'
                f'<span style="{HFONT}; font-size: 30px; font-weight: 700">4 z 6</span><div style="flex: 1">{progress(4, 6)}</div></div>'
                f'<ol style="list-style: none; margin: 0; padding: 0">{st}</ol>'),
           card(h2('Publikacja') + muted('Po publikacji sklep pojawi się klientom w aplikacji. Wymagane kroki 1–5; płatności mogą przyjść później.')
                + f'<div style="margin-top: 14px">{btn("Opublikuj sklep", "primary", "check", full=True)}</div>'
                + muted('Przycisk aktywny po kroku 5.', 12.5))
           + card(h2('Kod wsparcia') + f'<div style="{HFONT}; font-size: 28px; font-weight: 700; letter-spacing: 0.12em">K7X9PQ</div>'
                  + muted('Podaj go zespołowi Dowózka.pl, gdy potrzebujesz pomocy — zobaczymy stan sklepu bez Twojego hasła.')))
put('S01-Start.dc.html', page('Start sklepu — administrator sklepu', 'sklep', 'start', s01, 860))

# ---------- S02 Pulpit sklepu ----------
s02 = header('Dzień dobry', 'Wtorek, 1 grudnia · wszystkie lokalizacje', btn('Odśwież', 'secondary', 'refresh', small=True))
s02 += row(kpi('Do potwierdzenia', '2', 'najstarsze czeka 25 min', 'danger', 'clock'),
           kpi('W kompletacji', '2', 'runda 12:00', 'info', 'listcheck'),
           kpi('Spakowane', '5', 'czekają na kuriera Dowózka.pl', 'accent', 'package'),
           kpi('Dostarczone dziś', '8', 'z 14 zamówień', 'success', 'check'), cols=4)
nxt = card(f'<div style="display: flex; flex-wrap: wrap; gap: 16px; align-items: center; justify-content: space-between">'
           f'<div><div style="font-size: 13px; color: {MUTED}">Następna runda</div>'
           f'<div style="{HFONT}; font-size: 26px; font-weight: 700; margin-top: 4px">16:00 · zamówienia do 15:30</div>'
           f'{muted("6 zamówień · 41 pozycji na liście zakupów · dostawy 17:00–19:00", 14)}</div>'
           f'{btn("Lista zakupów", "primary", "listcheck")}</div>', pad='20px 24px')
pick = card(h2('Odbiór przez Dowózka.pl') + sum_row('Raba Wyżna', 'odebrano 12:44')
            + sum_row('Spytkowice', 'kurier ok. 13:05') + sum_row('Klikuszowa', 'po skompletowaniu #7C21F0')
            + f'<div style="margin-top: 10px">{note_line("truck", "Kurier potwierdza odbiór w swoim telefonie — sklep widzi to tutaj.", "brand")}</div>')
latest = table(['Numer', 'Lokalizacja', 'Termin', 'Kwota', 'Status', ''], [
    [strong('#7C21F0'), 'Klikuszowa', 'dziś 13–15', '44,37 zł', status('Złożone'), btn('Potwierdź', 'primary', small=True)],
    [strong('#C81E02'), 'Raba Wyżna', 'dziś 17–19', '32,38 zł', status('Złożone'), btn('Potwierdź', 'primary', small=True)],
    [strong('#4F2A91'), 'Raba Wyżna', 'dziś 13–15', '37,94 zł', status('Spakowane'), btn('Szczegóły', 'secondary', small=True)],
    [strong('#21DD40'), 'Spytkowice', 'dziś 13–15', '39,80 zł', status('W dostawie'), btn('Szczegóły', 'secondary', small=True)],
])
s02 += two(nxt + latest, pick)
put('S02-Pulpit.dc.html', page('Pulpit — administrator sklepu', 'sklep', 'pulpit', s02, 900))

# ---------- S03 Zamówienia ----------
rows = [{'cells': [strong(n), loc, t, v, status(stt), a], 'selected': sel} for n, loc, t, v, stt, a, sel in [
    ('#7C21F0', 'Klikuszowa', 'dziś 13–15', '44,37 zł', 'Złożone', btn('Potwierdź', 'primary', small=True), True),
    ('#C81E02', 'Raba Wyżna', 'dziś 17–19', '32,38 zł', 'Złożone', btn('Potwierdź', 'primary', small=True), False),
    ('#0A3B55', 'Rabka-Zdrój', 'dziś 17–19', '74,10 zł', 'Potwierdzone', btn('Szczegóły', 'secondary', small=True), False),
    ('#4F2A91', 'Raba Wyżna', 'dziś 13–15', '37,94 zł', 'Spakowane', btn('Szczegóły', 'secondary', small=True), False),
    ('#9B07C3', 'Raba Wyżna', 'dziś 13–15', '68,00 zł', 'Spakowane', btn('Szczegóły', 'secondary', small=True), False),
    ('#21DD40', 'Spytkowice', 'dziś 13–15', '39,80 zł', 'W dostawie', btn('Szczegóły', 'secondary', small=True), False),
]]
items = ''.join(f'<li style="display: flex; justify-content: space-between; gap: 10px; padding: 8px 0; border-top: 1px solid {LINE2}; font-size: 14px">'
                f'<span>{n}</span><span style="color: {MUTED}; font-variant-numeric: tabular-nums">{q}</span></li>'
                for n, q in [('Chleb wiejski 600 g', '2 szt'), ('Mleko 2% 1 l', '3 szt'), ('Jabłka', '1,5 kg'),
                             ('Jaja z wolnego wybiegu (10)', '1 op.'), ('Masło 200 g', '1 szt'), ('Bułka kajzerka', '6 szt')])
det = card(f'<div style="display: flex; justify-content: space-between; gap: 10px">{strong("#7C21F0", "Klikuszowa · dziś 13:00–15:00")}{status("Złożone")}</div>'
           f'<ul style="list-style: none; margin: 14px 0 0; padding: 0">{items}</ul>'
           f'<div style="margin-top: 10px">{sum_row("Produkty", "34,47 zł")}{sum_row("Dostawa", "9,90 zł")}{sum_row("Razem", "44,37 zł", True)}'
           f'{sum_row("Klient", "K-7C21F0 · kod 34-404")}</div>'
           f'<div style="display: flex; gap: 10px; margin-top: 14px">{btn("Odrzuć", "danger")}<span style="flex: 1">{btn("Potwierdź zamówienie", "primary", "check", full=True)}</span></div>'
           + muted('Adres i telefon klienta widzi kurier po przypisaniu dostawy.', 12.5))
s03 = header('Zamówienia', 'Potwierdź nowe zamówienia — trafią na listę zakupów najbliższej rundy.',
             btn('Eksportuj CSV', 'secondary', 'download', small=True))
s03 += tabs([('Do potwierdzenia', '2'), ('W realizacji', '4'), ('Dostarczone', '8'), ('Anulowane', '0')], 'Do potwierdzenia')
s03 += two(table(['Numer', 'Lokalizacja', 'Termin', 'Kwota', 'Status', ''], rows), det)
put('S03-Zamowienia.dc.html', page('Zamówienia — administrator sklepu', 'sklep', 'zamowienia', s03, 920))

# ---------- S04 Oferta ----------
prods = [('Bułka kajzerka', 'Pieczywo', '0,79 zł', 'szt', True), ('Chleb wiejski 600 g', 'Pieczywo', '6,49 zł', 'szt', True),
         ('Mleko 2% 1 l', 'Nabiał', '3,49 zł', 'szt', True), ('Jaja z wolnego wybiegu (10)', 'Nabiał', '12,99 zł', 'op.', False),
         ('Jabłka', 'Owoce i warzywa', '4,99 zł', 'kg', True), ('Masło 200 g', 'Nabiał', '7,99 zł', 'szt', True),
         ('Szynka konserwowa', 'Mięso i wędliny', '3,99 zł', '100 g', True)]
def toggle(on):
    return (f'<label style="display: inline-flex; align-items: center; gap: 8px; font-size: 13.5px">'
            f'<input type="checkbox" {"checked" if on else ""} style="width: 18px; height: 18px; accent-color: {DEEP}">'
            f'{"Dostępny" if on else "Niedostępny"}</label>')
prow = [[f'<div style="display: flex; align-items: center; gap: 12px"><span style="width: 40px; height: 40px; border-radius: 10px; background: {SURF}; '
         f'display: flex; align-items: center; justify-content: center; color: {MUTED}">{icon("image", 18)}</span>{strong(n)}</div>',
         c, strong(p), u, toggle(a), '4/4', btn('Edytuj', 'secondary', small=True)] for n, c, p, u, a in prods]
s04 = header('Oferta', '412 produktów · wspólna oferta sieci Rapacz Market',
             btn('Pobierz szablon', 'ghost', 'download', small=True) + btn('Import z pliku', 'secondary', 'upload', small=True)
             + btn('Dodaj produkt', 'primary', 'plus', small=True))
s04 += note_line('doc', 'Ostatni import: 28 listopada, 412 produktów z pliku CSV (Windows-1250). Ponowny import aktualizuje ceny i dostępność po nazwie produktu.', 'brand')
s04 += (f'<div style="display: flex; flex-wrap: wrap; gap: 12px; align-items: flex-end">'
        + field('Szukaj', ph='nazwa produktu', fid='qp', w='260px')
        + field('Kategoria', sel=['Wszystkie', 'Pieczywo', 'Nabiał', 'Owoce i warzywa', 'Mięso i wędliny'], fid='kat', w='200px')
        + field('Dostępność', sel=['Wszystkie', 'Dostępne', 'Niedostępne'], fid='dost', w='170px') + '</div>')
s04 += table(['Produkt', 'Kategoria', 'Cena', 'Jednostka', 'Dostępność', 'Lokalizacje', ''], prow)
put('S04-Oferta.dc.html', page('Oferta — administrator sklepu', 'sklep', 'oferta', s04, 900))

# ---------- S05 Lokalizacje i dostawa ----------
locs = [('Raba Wyżna', 'Raba Wyżna 557A, 34-721', ['34-721', '34-723', '34-713'], 'Anna W.'),
        ('Spytkowice', 'Spytkowice 14B, 34-745', ['34-745'], '—'),
        ('Rabka-Zdrój', 'ul. Zakopiańska 6A, 34-700', ['34-700'], '—'),
        ('Klikuszowa', 'Klikuszowa 45B, 34-404', ['34-404'], '—')]
lc = ''.join(card(
    f'<div style="display: flex; justify-content: space-between; gap: 10px; align-items: flex-start">{strong(n, a)}{pill("Otwarte", "success")}</div>'
    f'<div style="font-size: 12.5px; color: {MUTED}; margin: 14px 0 6px">Dowozi pod kody</div>'
    f'<div style="display: flex; flex-wrap: wrap; gap: 6px">{" ".join(pill(c, "brand") for c in cs)}</div>'
    f'<div style="margin-top: 12px">{sum_row("Opłata za dostawę", "9,90 zł")}{sum_row("Priorytet", str(i + 1))}{sum_row("Pracownicy", who)}</div>'
    f'<div style="display: flex; gap: 8px; margin-top: 8px">{btn("Edytuj", "secondary", small=True)}{btn("Zamknij na dziś", "ghost", small=True)}</div>')
    for i, (n, a, cs, who) in enumerate(locs))
s05 = header('Lokalizacje i dostawa', 'Klient widzi jedną witrynę „Rapacz Market” — zamówienie trafia do lokalizacji, która obsługuje jego kod pocztowy.',
             btn('Dodaj lokalizację', 'primary', 'plus', small=True))
s05 += row(lc, minw=300)
s05 += card(h2('Terminy dostaw', pill('rundy sieci', 'brand')) + row(
    sum_row('Rundy zakupowe', '12:00 i 16:00') + sum_row('Koniec zamówień', '30 min przed rundą'),
    sum_row('Okna dostaw', '13:00–15:00 i 17:00–19:00') + sum_row('Dni', 'poniedziałek–sobota'),
    sum_row('Limit na termin', '20 zamówień') + f'<div style="margin-top: 6px">{btn("Zmień", "secondary", small=True)}</div>', cols=3))
put('S05-Lokalizacje.dc.html', page('Lokalizacje i dostawa — administrator sklepu', 'sklep', 'lokalizacje', s05, 900))

# ---------- S06 Zespół ----------
team = [[strong('[Właściciel sieci]', 'to Ty'), pill('Administrator sklepu', 'brand'), 'wszystkie (4)', pill('Aktywne', 'success'), ''],
        [strong('Anna W.', 'telefon podany'), pill('Pracownik sklepu', 'info'), 'Raba Wyżna', pill('Aktywne', 'success'), btn('Edytuj', 'secondary', small=True)],
        [strong('Tomasz B.', 'zaproszenie wysłane 30.11'), pill('Pracownik sklepu', 'info'), 'Spytkowice', pill('Czeka na przyjęcie', 'warning'), btn('Wyślij ponownie', 'secondary', small=True)]]
roles = ''.join(f'<label style="display: flex; gap: 12px; align-items: flex-start; padding: 12px 14px; border: 1px solid {b}; border-radius: 14px; '
                f'background: {bg}"><input type="radio" name="rola" {"checked" if on else ""} style="margin-top: 3px; accent-color: {DEEP}">'
                f'<span>{strong(t, d)}</span></label>'
                for t, d, on, b, bg in [
                    ('Pracownik sklepu', 'kompletuje i pakuje zamówienia, potwierdza wydanie kurierowi — w wybranych lokalizacjach', True, DEEP, TINT),
                    ('Administrator sklepu', 'wszystko, co pracownik, oraz oferta, lokalizacje, zespół, płatności i dokumenty', False, LINE, '#FFFFFF')])
locsel = ''.join(f'<label style="display: inline-flex; align-items: center; gap: 8px; min-height: 40px; padding: 0 12px; border: 1px solid {LINE}; border-radius: 999px; font-size: 14px">'
                 f'<input type="checkbox" {"checked" if l == "Raba Wyżna" else ""} style="accent-color: {DEEP}">{l}</label>'
                 for l in ['Raba Wyżna', 'Spytkowice', 'Rabka-Zdrój', 'Klikuszowa'])
inv = card(h2('Zaproś osobę') + f'<div style="display: flex; flex-direction: column; gap: 14px">'
           + field('Imię i nazwisko', ph='np. Anna Kowalska', fid='in') + field('E-mail', ph='adres e-mail osoby', fid='ie', typ='email')
           + f'<fieldset style="border: 0; margin: 0; padding: 0; display: flex; flex-direction: column; gap: 8px"><legend style="font-size: 13px; font-weight: 600; margin-bottom: 8px">Rola</legend>{roles}</fieldset>'
           + f'<div><div style="font-size: 13px; font-weight: 600; margin-bottom: 8px">Lokalizacje</div><div style="display: flex; flex-wrap: wrap; gap: 8px">{locsel}</div></div>'
           + btn('Wyślij zaproszenie', 'primary', 'mail', full=True) + '</div>')
s06 = header('Zespół', 'Osoby z dostępem do panelu Rapacz Market.')
s06 += two(table(['Osoba', 'Rola', 'Lokalizacje', 'Konto', ''], team), inv)
put('S06-Zespol.dc.html', page('Zespół — administrator sklepu', 'sklep', 'zespol', s06, 880))

# ---------- S07 Płatności i dokumenty ----------
s07 = header('Płatności i dokumenty', 'Klient płaci bezpośrednio sklepowi. Dowózka.pl nie przechowuje pieniędzy klientów.')
s07 += two(
    card(h2('Przelewy24 sklepu', pill('Niepodłączone', 'neutral'))
         + muted('W pilotażu zamówienia są testowe i nikt nie płaci w aplikacji. Po pilotażu podłączysz tu własne konto Przelewy24 — '
                 'dane dostępowe zapisujemy zaszyfrowane i nie wyświetlamy ich ponownie.')
         + f'<div style="display: grid; grid-template-columns: 1fr 1fr; gap: 14px; margin-top: 16px">'
         + field('Identyfikator sprzedawcy', ph='z panelu Przelewy24', fid='p24m') + field('Klucz API', ph='wklej klucz', fid='p24k', typ='password')
         + '</div>' + f'<div style="margin-top: 16px">{btn("Połącz (po pilotażu)", "secondary")}</div>')
    + card(h2('Rozliczenie z Dowózka.pl') + sum_row('Plan', 'A — dostawę realizuje Dowózka.pl') + sum_row('Faktura', 'raz w miesiącu')
           + sum_row('Okres pilotażu', 'bez opłat — zamówienia testowe')),
    card(h2('Dokumenty sklepu') + muted('Klient akceptuje je przy składaniu zamówienia (jeśli włączysz zgodę).')
         + f'<div style="display: flex; flex-direction: column; gap: 14px; margin-top: 14px">'
         + field('Regulamin sklepu', ph='https://… (adres dokumentu)', fid='reg') + field('Polityka prywatności', ph='https://…', fid='rodo')
         + f'<label style="display: flex; gap: 10px; align-items: center; font-size: 14px"><input type="checkbox" style="width: 18px; height: 18px; accent-color: {DEEP}">'
           f'Wymagaj akceptacji przy zamówieniu</label>' + btn('Zapisz', 'primary') + '</div>'))
put('S07-Platnosci.dc.html', page('Płatności i dokumenty — administrator sklepu', 'sklep', 'platnosci', s07, 860))

# ---------- S08 Kody QR ----------
def qr_art(n=21, cell=9):
    import random
    rnd = random.Random(7)
    cells = ''
    for y in range(n):
        for x in range(n):
            finder = any(ox <= x < ox + 7 and oy <= y < oy + 7 for ox, oy in [(0, 0), (n - 7, 0), (0, n - 7)])
            if finder:
                fx = x if x < 7 else x - (n - 7); fy = y if y < 7 else y - (n - 7)
                fx = x - (n - 7) if x >= n - 7 else x; fy = y - (n - 7) if y >= n - 7 else y
                on = fx in (0, 6) or fy in (0, 6) or (2 <= fx <= 4 and 2 <= fy <= 4)
            else:
                on = rnd.random() < 0.45
            if on:
                cells += f'<rect x="{x * cell}" y="{y * cell}" width="{cell}" height="{cell}"/>'
    s = n * cell
    return (f'<svg width="{s}" height="{s}" viewBox="0 0 {s} {s}" role="img" aria-label="Podgląd kodu QR (przykład)" fill="{INK}">{cells}</svg>')
src = table(['Miejsce', 'Adres w kodzie', 'Wejścia (listopad)', ''], [
    [strong('Kasa'), '/s/rapacz-market?src=qr-kasa', '—', btn('Pobierz', 'secondary', 'download', small=True)],
    [strong('Witryna'), '/s/rapacz-market?src=qr-witryna', '—', btn('Pobierz', 'secondary', 'download', small=True)],
    [strong('Ulotka'), '/s/rapacz-market?src=qr-ulotka', '—', btn('Pobierz', 'secondary', 'download', small=True)]])
s08 = header('Kody QR', 'Kod prowadzi klienta prosto do oferty Rapacz Market w aplikacji. Każde miejsce ma osobny licznik wejść.')
s08 += two(src + note_line('shield', 'Licznik zapisuje tylko liczbę wejść z danego kodu — bez danych osób.', 'brand'),
           card(f'<div style="display: flex; justify-content: center; padding: 10px 0">{qr_art()}</div>'
                + f'<div style="text-align: center; font-weight: 600; margin-top: 8px">Kasa — Rapacz Market</div>'
                + muted('Przykładowy podgląd. Wydruk: SVG do plakatu lub PNG.', 12.5)
                + f'<div style="display: flex; gap: 8px; margin-top: 14px">{btn("PNG", "secondary", "download", small=True)}{btn("SVG do druku", "primary", "download", small=True)}</div>'
                + f'<div style="margin-top: 16px">{field("Nowe miejsce", ph="np. lada z pieczywem", fid="nm")}</div>'
                + f'<div style="margin-top: 10px">{btn("Utwórz kod", "ghost", "plus", small=True)}</div>'))
put('S08-KodyQR.dc.html', page('Kody QR — administrator sklepu', 'sklep', 'qr', s08, 820))
