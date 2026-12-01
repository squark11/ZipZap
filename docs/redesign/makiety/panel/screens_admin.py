from gen import *

TODAY = 'Wtorek, 1 grudnia'

# ---------- A01 Pulpit dnia ----------
def round_card(time, state, tone, lines, foot):
    rows = ''
    for loc, txt, done, total in lines:
        rows += (f'<div style="display: grid; grid-template-columns: 130px 1fr 92px; gap: 14px; align-items: center; padding: 9px 0; '
                 f'border-top: 1px solid {LINE2}"><span style="font-weight: 600; font-size: 14px">{loc}</span>'
                 f'<div>{progress(done, total) if total else ""}<div style="font-size: 12.5px; color: {MUTED}; margin-top: 5px">{txt}</div></div>'
                 f'<span style="text-align: right; font-size: 13px; font-weight: 600; font-variant-numeric: tabular-nums">{done}/{total}</span></div>')
    return card(
        f'<div style="display: flex; align-items: center; justify-content: space-between; gap: 12px; margin-bottom: 8px">'
        f'<div style="display: flex; align-items: center; gap: 12px"><span style="{HFONT}; font-size: 24px; font-weight: 700">{time}</span>'
        f'{pill(state, tone)}</div>{muted(foot, 13)}</div>{rows}')


a01 = header('Pulpit dnia', f'{TODAY} · wszystkie sklepy', btn('Odśwież', 'secondary', 'refresh', small=True)
             + btn('Otwórz odbiory', 'primary', 'route', small=True))
a01 += row(kpi('Zamówienia dziś', '14', '8 dostarczonych, 0 anulowanych', 'brand', 'receipt'),
           kpi('Do odbioru teraz', '5', 'runda 12:00 · 2 lokalizacje', 'accent', 'package'),
           kpi('W dostawie', '3', 'okno 13:00–15:00', 'info', 'truck'),
           kpi('Wymaga uwagi', '3', 'zobacz listę obok', 'warning', 'alert'), cols=4)
left = (round_card('12:00', 'Zakupy w sklepach', 'info', [
    ('Raba Wyżna', '3 spakowane · 1 w kompletacji', 3, 4),
    ('Spytkowice', '2 spakowane — czekają na odbiór', 2, 2),
    ('Rabka-Zdrój', 'brak zamówień w tej rundzie', 0, 0),
    ('Klikuszowa', '1 w kompletacji', 0, 1)], 'odbiory od 12:40, dostawy 13:00–15:00')
        + round_card('16:00', 'Przyjmuje zamówienia', 'brand', [
            ('Raba Wyżna', 'koniec zamówień 15:30', 4, 4),
            ('Spytkowice', 'koniec zamówień 15:30', 1, 1),
            ('Rabka-Zdrój', 'koniec zamówień 15:30', 1, 1)], 'dostawy 17:00–19:00'))
attn = ''.join(f'<li style="display: flex; gap: 12px; padding: 12px 0; border-top: 1px solid {LINE2}">{icon(ic, 20, TONES[t][1])}'
               f'<div style="flex: 1"><div style="font-size: 14px; font-weight: 600">{a}</div>{muted(b, 13)}</div>'
               f'<a href="#" style="font-size: 13.5px; font-weight: 600; white-space: nowrap">{c}</a></li>'
               for ic, t, a, b, c in [
                   ('clock', 'danger', 'Zamówienie #7C21 czeka 25 min', 'Rapacz — Klikuszowa · nikt go jeszcze nie potwierdził', 'Otwórz'),
                   ('calendar', 'warning', 'Kończą się terminy dostaw', 'Rapacz — Klikuszowa: brak terminów od 6 grudnia', 'Dodaj'),
                   ('users', 'info', '2 dostawców czeka na weryfikację', 'zgłoszenia z formularza na stronie', 'Sprawdź')])
right = (card(h2('Wymaga uwagi') + f'<ul style="list-style: none; margin: 0; padding: 0">{attn}</ul>')
         + card(h2('Stan systemu') + sum_row('Zdarzenia odłożone', '0') + sum_row('Wysyłka e-maili', 'tryb testowy (mock)')
                + sum_row('Serwer API', 'działa · 112 ms') + sum_row('Ostatnia kopia bazy', '1 grudnia, 00:44')))
a01 += two(left, right)
put('A01-Pulpit.dc.html', page('Pulpit dnia — administrator', 'admin', 'pulpit', a01, 1000))

# ---------- A02 Odbiory i trasy ----------
def stop(n, title, sub, right, done=False, current=False):
    ring = (f'background: {DEEP}; color: #FFFFFF' if done else
            (f'background: {ACC}; color: {INK}' if current else f'background: {TINT}; color: {DEEP}'))
    num = icon('check', 16, '#FFFFFF', 3) if done else str(n)
    bg = f'background: #FFFBEB; border: 1px solid #F7D98B' if current else f'background: #FFFFFF; border: 1px solid {LINE}'
    return (f'<li style="display: flex; gap: 14px; align-items: center; padding: 14px 16px; border-radius: 16px; {bg}">'
            f'<span style="color: {MUTED}">{icon("grip", 18)}</span>'
            f'<span style="width: 32px; height: 32px; border-radius: 50%; {ring}; display: flex; align-items: center; justify-content: center; '
            f'font-weight: 700; font-size: 14px; flex: none">{num}</span>'
            f'<div style="flex: 1; min-width: 0">{strong(title, sub)}</div>{right}</li>')


pick = ('<ol style="list-style: none; margin: 0; padding: 0; display: flex; flex-direction: column; gap: 10px">'
        + stop(1, 'Rapacz — Raba Wyżna', 'Raba Wyżna 557A · 3 spakowane, 1 w kompletacji', pill('Odebrano 12:44', 'success'), done=True)
        + stop(2, 'Rapacz — Spytkowice', 'Spytkowice 14B · 2 spakowane, 3 torby', btn('Odebrano', 'primary', 'check', small=True), current=True)
        + stop(3, 'Rapacz — Klikuszowa', 'Klikuszowa 45B · 1 w kompletacji', pill('Kompletowane', 'info'))
        + '</ol>')
deliv_rows = [
    ('4', 'K-4F2A91', 'Raba Wyżna 312', '13:00–15:00', '2 torby', 'Spakowane'),
    ('5', 'K-9B07C3', 'Raba Wyżna 88', '13:00–15:00', '1 torba', 'Spakowane'),
    ('6', 'K-21DD40', 'Spytkowice 201', '13:00–15:00', '2 torby', 'Spakowane'),
    ('7', 'K-5D10AE', 'Bielanka 12', '13:00–15:00', '1 torba', 'Spakowane'),
    ('8', 'K-7C21F0', 'Klikuszowa 140', '13:00–15:00', '1 torba', 'Kompletowane'),
]
deliv = ('<ol style="list-style: none; margin: 0; padding: 0; display: flex; flex-direction: column; gap: 10px">'
         + ''.join(stop(n, f'{a} · {k}', f'{c} · {t}', status(s)) for n, k, a, c, t, s in deliv_rows) + '</ol>')
a02 = header('Odbiory i trasy', 'Dowózka.pl odbiera spakowane zakupy ze sklepów i rozwozi je klientom.',
             btn('Zapisz kolejność', 'secondary', small=True) + btn('Otwórz kurs na telefonie', 'primary', 'phone', small=True),
             eyebrow=TODAY)
a02 += (f'<div style="display: flex; flex-wrap: wrap; gap: 12px; align-items: flex-end">'
        + tabs([('Runda 12:00', '8'), ('Runda 16:00', '6')], 'Runda 12:00')
        + f'<div style="margin-left: auto; display: flex; gap: 12px; flex-wrap: wrap">'
        + field('Kierowca kursu', sel=['Ty — Dowózka.pl', 'Marek N. — Dowózka.pl'], fid='kierowca', w='230px')
        + field('Okno dostaw', sel=['13:00–15:00'], fid='okno', w='160px') + '</div></div>')
a02 += two(card(h2('1. Odbiory w sklepach', muted('przeciągnij, by zmienić kolejność', 12.5)) + pick
                + note_line('package', 'Sklep oznacza zamówienie jako <b>Spakowane</b> — wtedy pojawia się tutaj do odbioru. '
                            'Odbiór potwierdzasz Ty albo pracownik sklepu przy wydaniu.', 'accent')),
           card(h2('2. Dostawy do klientów', pill('5 przystanków', 'neutral')) + deliv
                + f'<div style="margin-top: 14px">{note_line("shield", "Adres i telefon klienta widzi tylko kierowca przypisany do kursu i operator.", "brand")}</div>'),
           )
put('A02-Odbiory.dc.html', page('Odbiory i trasy — administrator', 'admin', 'odbiory', a02, 1040))

# ---------- A03 Mój kurs (telefon) ----------
top = ph_top('Kurs 12:00', 'Panel administratora · tryb kursu',
             right=pill('3 z 8', 'brand'))
cur = card(
    f'<div style="display: flex; align-items: center; gap: 8px">{pill("Teraz: odbiór", "accent")}<span style="font-size: 12.5px; color: {MUTED}">przystanek 2 z 8</span></div>'
    f'<div style="{HFONT}; font-size: 21px; font-weight: 700; margin-top: 10px">Rapacz — Spytkowice</div>'
    f'{muted("Spytkowice 14B · 2 zamówienia, 3 torby", 14)}'
    f'<div style="display: flex; flex-direction: column; gap: 8px; margin: 14px 0">'
    + ''.join(f'<label style="display: flex; align-items: center; gap: 12px; min-height: 44px; border: 1px solid {LINE}; border-radius: 12px; padding: 0 12px">'
              f'<input type="checkbox" {"checked" if c else ""} style="width: 20px; height: 20px; accent-color: {DEEP}">'
              f'<span style="flex: 1; font-size: 14.5px; font-weight: 600">{k}</span><span style="font-size: 13px; color: {MUTED}">{t}</span></label>'
              for k, t, c in [('#21DD40 · K-21DD40', '2 torby', True), ('#5D10AE · K-5D10AE', '1 torba', False)])
    + '</div>'
    f'<div style="display: flex; gap: 10px">{btn("Nawiguj", "secondary", "nav")}<span style="flex: 1">{btn("Odebrano", "primary", "check", full=True)}</span></div>',
    pad='16px')
nxt = ''.join(f'<li style="display: flex; gap: 12px; align-items: center; padding: 12px 0; border-top: 1px solid {LINE2}">'
              f'<span style="width: 28px; height: 28px; border-radius: 50%; background: {TINT}; color: {DEEP}; display: flex; align-items: center; '
              f'justify-content: center; font-weight: 700; font-size: 13px; flex: none">{n}</span>'
              f'<div style="flex: 1; min-width: 0">{strong(a, b)}</div>{pill(p, tone)}</li>'
              for n, a, b, p, tone in [('3', 'Rapacz — Klikuszowa', 'odbiór · 1 zamówienie', 'kompletowane', 'info'),
                                       ('4', 'Raba Wyżna 312', 'K-4F2A91 · 13:00–15:00', 'dostawa', 'brand'),
                                       ('5', 'Raba Wyżna 88', 'K-9B07C3 · 13:00–15:00', 'dostawa', 'brand')])
main = (cur + card(h2('Dalej na trasie') + f'<ol style="list-style: none; margin: 0; padding: 0">{nxt}</ol>', pad='16px'))
put('A03-Kurs-telefon.dc.html', phone('Mój kurs — administrator na telefonie', top, main,
                                      [('route', 'Kurs'), ('package', 'Odbiory'), ('truck', 'Dostawy'), ('dots', 'Więcej')], 'Kurs'))

# ---------- A04 Zamówienia ----------
orders = [
    ('#7C21F0', 'K-7C21F0', 'Rapacz Market', 'Klikuszowa', '12:00 · 13–15', '41,37 zł', 'Złożone', True),
    ('#4F2A91', 'K-4F2A91', 'Rapacz Market', 'Raba Wyżna', '12:00 · 13–15', '37,94 zł', 'Spakowane', False),
    ('#9B07C3', 'K-9B07C3', 'Rapacz Market', 'Raba Wyżna', '12:00 · 13–15', '58,10 zł', 'Spakowane', False),
    ('#21DD40', 'K-21DD40', 'Rapacz Market', 'Spytkowice', '12:00 · 13–15', '29,90 zł', 'W dostawie', False),
    ('#5D10AE', 'K-5D10AE', 'Rapacz Market', 'Spytkowice', '12:00 · 13–15', '33,47 zł', 'W dostawie', False),
    ('#0A3B55', 'K-0A3B55', 'Rapacz Market', 'Rabka-Zdrój', '16:00 · 17–19', '64,20 zł', 'Potwierdzone', False),
    ('#C81E02', 'K-C81E02', 'Rapacz Market', 'Raba Wyżna', '16:00 · 17–19', '22,48 zł', 'Złożone', False),
]
rows = [{'cells': [strong(n), k, strong(s, l), t, v, pill('Testowe', 'neutral'), status(st),
                   f'<a href="#" style="font-weight: 600">Szczegóły</a>'], 'selected': sel} for n, k, s, l, t, v, st, sel in orders]
filters = (f'<div style="display: flex; flex-wrap: wrap; gap: 12px; align-items: flex-end">'
           + field('Szukaj', ph='numer zamówienia lub kod klienta', fid='q', w='260px')
           + field('Sklep', sel=['Wszystkie sklepy', 'Rapacz Market'], fid='s', w='190px')
           + field('Lokalizacja', sel=['Wszystkie', 'Raba Wyżna', 'Spytkowice', 'Rabka-Zdrój', 'Klikuszowa'], fid='l', w='170px')
           + field('Status', sel=['Wszystkie', 'Złożone', 'Spakowane', 'W dostawie'], fid='st', w='160px')
           + field('Dzień', value='1.12.2026', fid='d', w='140px') + '</div>')
detail = card(
    f'<div style="display: flex; justify-content: space-between; align-items: flex-start; gap: 10px">'
    f'<div>{strong("#7C21F0", "Rapacz Market · lokalizacja Klikuszowa")}</div>{status("Złożone")}</div>'
    f'<div style="margin-top: 14px">{sum_row("Klient", "K-7C21F0")}{sum_row("Termin", "dziś 13:00–15:00 · runda 12:00")}'
    f'{sum_row("Kod pocztowy", "34-404")}{sum_row("Produkty", "6 pozycji · 34,47 zł")}{sum_row("Dostawa", "9,90 zł")}'
    f'{sum_row("Razem", "44,37 zł", True)}{sum_row("Płatność", "zamówienie testowe (W1)")}</div>'
    f'<div style="margin: 14px 0 0">{note_line("clock", "Czeka na potwierdzenie sklepu od 25 min.", "danger")}</div>'
    f'<h3 style="margin: 18px 0 8px; font-size: 14px">Działania administratora</h3>'
    f'<div style="display: flex; flex-direction: column; gap: 8px">{btn("Przypomnij sklepowi", "secondary", "bell", full=True)}'
    f'{btn("Zmień status awaryjnie…", "danger", "alert", full=True)}</div>'
    f'{muted("Zmiana awaryjna wymaga podania powodu i trafia do dziennika zdarzeń.", 12.5)}', pad='18px 20px')
a04 = header('Zamówienia', 'Wszystkie sklepy i lokalizacje', btn('Eksportuj CSV', 'secondary', 'download', small=True))
a04 += filters
a04 += two(table(['Numer', 'Klient', 'Sklep', 'Runda · okno', 'Kwota', 'Płatność', 'Status', ''], rows), detail)
put('A04-Zamowienia.dc.html', page('Zamówienia — administrator', 'admin', 'zamowienia', a04, 980))

# ---------- A05 Sklepy i sieci ----------
srows = [
    [strong('Rapacz Market', 'sieć · 4 lokalizacje · Podhale'), pill('Sieć', 'brand'), 'A — dostawa Dowózka.pl', '20,00 zł',
     f'{progress(6, 6, "#15803D")}<div style="font-size: 12.5px; color: {MUTED}; margin-top: 4px">6/6 kroków</div>', pill('Opublikowany', 'success'),
     btn('Otwórz', 'secondary', small=True)],
    [strong('Lewiatan — Podwawelskie', 'dane demonstracyjne · Kraków'), pill('Sklep', 'neutral'), 'A — dostawa Dowózka.pl', '15,00 zł',
     f'{progress(5, 6)}<div style="font-size: 12.5px; color: {MUTED}; margin-top: 4px">5/6 kroków</div>', pill('Ukryty', 'neutral'),
     btn('Otwórz', 'secondary', small=True)],
    [strong('Rapacz — Rynek', 'dane demonstracyjne · Kraków'), pill('Sklep', 'neutral'), 'A — dostawa Dowózka.pl', '20,00 zł',
     f'{progress(5, 6)}<div style="font-size: 12.5px; color: {MUTED}; margin-top: 4px">5/6 kroków</div>', pill('Ukryty', 'neutral'),
     btn('Otwórz', 'secondary', small=True)],
]
a05 = header('Sklepy i sieci', 'Sklep pojedynczy albo sieć z lokalizacjami. Klient widzi witrynę sieci, nie lokalizacje.',
             btn('Zaproś sklep', 'secondary', 'mail', small=True) + btn('Utwórz sklep', 'primary', 'plus', small=True))
a05 += (f'<div style="display: flex; flex-wrap: wrap; gap: 12px; align-items: flex-end">'
        + field('Szukaj', ph='nazwa sklepu lub miejscowość', fid='qs', w='280px')
        + field('Widoczność', sel=['Wszystkie', 'Opublikowane', 'Ukryte'], fid='vis', w='180px') + '</div>')
a05 += table(['Sklep', 'Rodzaj', 'Plan rozliczeń', 'Min. zamówienie', 'Gotowość', 'Widoczność', ''], srows)
a05 += row(note_line('eyeoff', '<b>Ukryj</b> zdejmuje sklep z aplikacji klienta bez kasowania danych i zamówień — można go przywrócić jednym kliknięciem.', 'neutral'),
           note_line('flag', 'Nowy sklep zakłada konto na stronie i przechodzi listę „Start sklepu”. Administrator publikuje go po sprawdzeniu.', 'brand'), cols=2)
put('A05-Sklepy.dc.html', page('Sklepy i sieci — administrator', 'admin', 'sklepy', a05, 880))

# ---------- A06 Sieć Rapacz ----------
locs = [
    ('Raba Wyżna', 'Raba Wyżna 557A', ['34-721', '34-723', '34-713'], '1', 'Otwarte'),
    ('Spytkowice', 'Spytkowice 14B', ['34-745'], '2', 'Otwarte'),
    ('Rabka-Zdrój', 'ul. Zakopiańska 6A', ['34-700'], '3', 'Otwarte'),
    ('Klikuszowa', 'Klikuszowa 45B', ['34-404'], '4', 'Otwarte'),
]
lrows = [[strong(n, a), ' '.join(pill(c, 'brand') for c in cs), p, pill(s, 'success'), '9,90 zł',
          btn('Edytuj', 'secondary', small=True)] for n, a, cs, p, s in locs]
a06 = header('Rapacz Market', 'Sieć · 4 lokalizacje · konto właściciela sieci',
             btn('Ukryj sieć', 'secondary', 'eyeoff', small=True) + btn('Dodaj lokalizację', 'primary', 'plus', small=True),
             eyebrow='Sklepy i sieci')
a06 += tabs(['Lokalizacje', 'Witryna', 'Strefy i terminy', 'Zespół', 'Rozliczenia', 'Historia zmian'], 'Lokalizacje')
side = (card(h2('Witryna dla klienta') + sum_row('Nazwa w aplikacji', 'Rapacz Market') + sum_row('Adres oferty', '/s/rapacz-market')
             + sum_row('Wspólna oferta', '412 produktów') + sum_row('Opłata za dostawę', '9,90 zł'))
        + card(h2('Jak wybieramy lokalizację')
               + '<ol style="margin: 0; padding-left: 20px; font-size: 14px; line-height: 1.7">'
                 '<li>ta, która obsługuje kod pocztowy klienta,</li><li>gdy kilka — najbliższa klientowi,</li>'
                 '<li>w pozostałych — według priorytetu z tabeli.</li></ol>')
        + card(h2('Plan rozliczeń') + sum_row('Plan', 'A — dostawa Dowózka.pl') + sum_row('Okres', 'pilotaż W1 (bez płatności)')))
a06 += two(table(['Lokalizacja', 'Kody pocztowe', 'Priorytet', 'Status', 'Dostawa', ''], lrows), side)
put('A06-Siec-Rapacz.dc.html', page('Sieć Rapacz Market — administrator', 'admin', 'sklepy', a06, 920))

# ---------- A07 Użytkownicy i role ----------
urows = [
    [strong('[Właściciel sieci]', 'e-mail właściciela'), pill('Administrator sklepu', 'brand') + ' ' + muted('Rapacz Market · 4 lok.', 12.5), pill('Aktywne', 'success'), 'dziś, 9:12', btn('Zmień rolę', 'secondary', small=True)],
    [strong('Anna W.', 'pracownik · Raba Wyżna'), pill('Pracownik sklepu', 'info') + ' ' + muted('Raba Wyżna', 12.5), pill('Aktywne', 'success'), 'dziś, 11:40', btn('Zmień rolę', 'secondary', small=True)],
    [strong('Marek N.', 'kurier Dowózka.pl'), pill('Dostawca', 'accent') + ' ' + muted('Dowózka.pl', 12.5), pill('Aktywne', 'success'), 'wczoraj', btn('Zmień rolę', 'secondary', small=True)],
    [strong('Tester W1', 'zaproszony tester'), pill('Klient · tester', 'neutral'), pill('Aktywne', 'success'), '28.11', btn('Zmień rolę', 'secondary', small=True)],
]
pend = ''.join(card(
    f'<div style="display: flex; align-items: center; gap: 12px"><span style="width: 40px; height: 40px; border-radius: 50%; background: {TINT}; '
    f'color: {DEEP}; display: flex; align-items: center; justify-content: center">{icon("user", 20)}</span>'
    f'<div style="flex: 1">{strong(n, d)}</div></div>'
    f'<div style="display: flex; flex-wrap: wrap; gap: 10px; align-items: flex-end; margin-top: 14px">'
    + field('Przypisz do', sel=['Dowózka.pl (kurier platformy)', 'Rapacz Market — własny dostawca'], fid=f'p{i}', w='250px')
    + btn('Zatwierdź', 'primary', 'check', small=True) + btn('Odrzuć', 'danger', small=True) + '</div>', pad='16px 18px')
    for i, (n, d) in enumerate([('Piotr K.', 'zgłoszenie z 30.11 · telefon podany · auto osobowe'),
                                ('Ewa S.', 'zgłoszenie z 1.12 · telefon podany · rower elektryczny')]))
a07 = header('Użytkownicy i role', 'Jedna osoba może mieć kilka ról — np. administrator platformy jest też kurierem Dowózka.pl.',
             btn('Zaproś osobę', 'primary', 'plus', small=True))
a07 += tabs([('Wszyscy', '5'), ('Dostawcy do weryfikacji', '2'), ('Zaproszenia', '0')], 'Wszyscy')
a07 += two(table(['Osoba', 'Rola i zakres', 'Konto', 'Ostatnio', ''], urows),
           f'<h2 style="margin: 0; {HFONT}; font-size: 18px; font-weight: 600">Dostawcy do weryfikacji</h2>' + pend)
put('A07-Uzytkownicy.dc.html', page('Użytkownicy i role — administrator', 'admin', 'uzytkownicy', a07, 940))

# ---------- A08 Rozliczenia ----------
rrows = [[strong('Rapacz Market', '4 lokalizacje'), 'A — dostawa Dowózka.pl', '0', '0', '[STAWKA]', pill('Pilotaż — nie rozliczamy', 'neutral'), btn('Szczegóły', 'secondary', small=True)]]
a08 = header('Rozliczenia', 'Faktury Dowózka.pl dla sklepów — klienci płacą bezpośrednio sklepom.',
             field('Miesiąc', sel=['Listopad 2026', 'Grudzień 2026'], fid='m', w='190px') + btn('Eksportuj', 'secondary', 'download', small=True))
a08 += row(kpi('Dostarczone zamówienia', '0', 'w listopadzie (rozliczane)', 'brand', 'truck'),
           kpi('Zamówienia testowe', '23', 'pilotaż W1 — bez opłat', 'neutral', 'receipt'),
           kpi('Do zafakturowania', '0,00 zł', 'za listopad', 'success', 'wallet'), cols=3)
a08 += table(['Sklep', 'Plan', 'Dostarczone', 'Prowizja', 'Stawka', 'Stan', ''], rrows)
a08 += note_line('wallet', 'Plan A: Dowózka.pl dowozi, sklep płaci stałą kwotę za dostarczone zamówienie. Plan B: sklep dowozi sam, '
                 'Dowózka.pl pobiera prowizję. Stawki dla Rapacz Market — do ustalenia po pilotażu.', 'brand')
put('A08-Rozliczenia.dc.html', page('Rozliczenia — administrator', 'admin', 'rozliczenia', a08, 860))

# ---------- A09 Konfiguracja ----------
sections = ['Rundy zakupowe', 'Aplikacja klienta i kody QR', 'Poczta e-mail', 'Logowanie Google', 'Ochrona formularzy',
            'Kategorie platformy', 'Pilotaż i testerzy', 'Zdarzenia systemowe']
secnav = ''.join(f'<a href="#" style="display: block; padding: 11px 14px; border-radius: 12px; text-decoration: none; font-size: 14px; '
                 f'{"background: " + TINT + "; color: " + DEEP + "; font-weight: 600" if s == "Rundy zakupowe" else "color: " + INK}">{s}</a>'
                 for s in sections)
rounds = ''.join(f'<div style="display: grid; grid-template-columns: 1fr 1fr 1fr 44px; gap: 12px; align-items: end; padding: 12px 0; border-top: 1px solid {LINE2}">'
                 + field('Zakupy o', value=a, fid=f'r{i}a') + field('Koniec zamówień', value=b, fid=f'r{i}b')
                 + field('Okno dostaw', value=c, fid=f'r{i}c')
                 + f'<button type="button" aria-label="Usuń rundę {a}" style="width: 44px; height: 44px; border-radius: 12px; border: 1px solid #F1C4C4; '
                   f'background: #FFFFFF; color: #B91C1C; cursor: pointer">{icon("x", 18)}</button></div>'
                 for i, (a, b, c) in enumerate([('12:00', '11:30', '13:00–15:00'), ('16:00', '15:30', '17:00–19:00')]))
days = ''.join(f'<label style="display: inline-flex; align-items: center; gap: 8px; min-height: 40px; padding: 0 12px; border: 1px solid {LINE}; '
               f'border-radius: 999px; font-size: 14px"><input type="checkbox" {"checked" if d != "nd" else ""} style="accent-color: {DEEP}">{d}</label>'
               for d in ['pn', 'wt', 'śr', 'cz', 'pt', 'sb', 'nd'])
cfg = card(h2('Rundy zakupowe', pill('wspólne dla sieci', 'brand'))
           + muted('Harmonogram dla wszystkich sklepów bez własnego. Klient widzi, do kiedy zamówić i kiedy sklep robi zakupy.')
           + f'<div style="margin-top: 10px">{rounds}</div>' + btn('Dodaj rundę', 'ghost', 'plus', small=True)
           + f'<h3 style="margin: 18px 0 10px; font-size: 14px">Dni z rundami</h3><div style="display: flex; flex-wrap: wrap; gap: 8px">{days}</div>'
           + f'<div style="display: grid; grid-template-columns: 1fr 1fr; gap: 14px; margin-top: 18px">'
           + field('Wyprzedzenie zamówienia', value='60 min', fid='lead', hint='najkrótszy czas od zamówienia do zakupów')
           + field('Limit zamówień na termin', value='20', fid='lim') + '</div>'
           + f'<div style="display: flex; gap: 10px; margin-top: 20px">{btn("Zapisz zmiany", "primary")}{btn("Anuluj", "secondary")}</div>')
a09 = header('Konfiguracja', 'Ustawienia platformy edytowane w panelu — bez zmian w kodzie.')
a09 += (f'<div style="display: flex; flex-wrap: wrap; gap: 18px; align-items: flex-start">'
        f'<div style="flex: 1 1 220px; max-width: 260px">{card(secnav, pad="8px")}</div>'
        f'<div style="flex: 999 1 520px; min-width: 0">{cfg}</div></div>')
put('A09-Konfiguracja.dc.html', page('Konfiguracja — administrator', 'admin', 'konfiguracja', a09, 940))

# ---------- A10 Uwagi i wsparcie ----------
fb = ''.join(f'<li style="padding: 13px 0; border-top: 1px solid {LINE2}"><div style="display: flex; gap: 8px; align-items: center">'
             f'{pill(t, tone)}<span style="font-size: 12.5px; color: {MUTED}">{w}</span><span style="margin-left: auto">{pill(s, st)}</span></div>'
             f'<p style="margin: 8px 0 0; font-size: 14px; line-height: 1.5">{txt}</p></li>'
             for t, tone, w, s, st, txt in [
                 ('Pomysł', 'brand', 'aplikacja · Koszyk · 30.11', 'Nowe', 'info', 'Przydałaby się lista ulubionych produktów z poprzednich zakupów.'),
                 ('Błąd', 'danger', 'aplikacja · Logowanie · 1.12', 'Naprawione', 'success', 'Po wejściu w logowanie z linku nie dało się wrócić.'),
                 ('Inne', 'neutral', 'panel · Oferta · 29.11', 'W toku', 'warning', 'Czy import może zachować zdjęcia produktów?')])
a10 = header('Uwagi i wsparcie', 'Zgłoszenia klientów i sklepów, pomoc przy logowaniu, zdarzenia systemowe.')
a10 += two(card(h2('Uwagi', tabs([('Nowe', '1'), ('W toku', '1'), ('Zamknięte', '1')], 'Nowe'))
                + f'<ul style="list-style: none; margin: 0; padding: 0">{fb}</ul>'),
           card(h2('Kod wsparcia sklepu') + muted('Sklep podaje kod z panelu „Start sklepu” — widzisz jego stan bez logowania na jego konto.')
                + f'<div style="display: flex; gap: 10px; align-items: flex-end; margin-top: 12px">{field("Kod", ph="np. K7X9PQ", fid="kod")}'
                  f'{btn("Sprawdź", "primary", small=False)}</div>')
           + card(h2('Zdarzenia systemowe', pill('0 odłożonych', 'success'))
                  + muted('Wiadomości między modułami (np. zamówienie → dostawa). Odłożone można ponowić ręcznie — widać tylko metadane, bez danych klientów.')
                  + f'<div style="margin-top: 12px">{sum_row("Ponawiane teraz", "0")}{sum_row("Ostatnie przetworzone", "12:44:07")}</div>'))
put('A10-Wsparcie.dc.html', page('Uwagi i wsparcie — administrator', 'admin', 'wsparcie', a10, 880))
