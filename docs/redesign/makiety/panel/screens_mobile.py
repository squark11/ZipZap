from gen import *

EMP_NAV = [('home', 'Dziś'), ('listcheck', 'Kompletacja'), ('receipt', 'Zamówienia'), ('package', 'Wydania')]
DRV_NAV = [('route', 'Trasa'), ('clock', 'Historia'), ('user', 'Konto')]


def check_row(text, sub, state):
    # state: 'kupiono' | 'brak' | 'todo'
    if state == 'kupiono':
        right = pill('Kupiono', 'success')
    elif state == 'brak':
        right = pill('Brak', 'danger')
    else:
        right = (f'<div style="display: flex; gap: 6px">{btn("Brak", "danger", small=True)}{btn("Kupiono", "primary", "check", small=True)}</div>')
    op = 'opacity: 0.62;' if state != 'todo' else ''
    return (f'<li style="display: flex; align-items: center; gap: 10px; padding: 11px 0; border-top: 1px solid {LINE2}; {op}">'
            f'<div style="flex: 1; min-width: 0">{strong(text, sub)}</div>{right}</li>')


# ---------- P01 Dziś ----------
top = ph_top('Raba Wyżna', 'Rapacz Market · Anna W. (pracownik)',
             right=f'<button type="button" aria-label="Powiadomienia" style="width: 44px; height: 44px; border-radius: 12px; border: 1px solid {LINE}; background: #FFFFFF; color: {INK}; cursor: pointer">{icon("bell", 20)}</button>')
rnd = card(f'<div style="display: flex; align-items: center; gap: 8px">{pill("Teraz", "info")}<span style="font-size: 12.5px; color: {MUTED}">runda 12:00 · dostawy 13:00–15:00</span></div>'
           f'<div style="{HFONT}; font-size: 22px; font-weight: 700; margin: 10px 0 4px">Kompletacja: 18 z 26</div>'
           f'{progress(18, 26)}<div style="font-size: 13px; color: {MUTED}; margin-top: 6px">4 zamówienia · 2 pozycje oznaczone jako brak</div>'
           f'<div style="margin-top: 14px">{btn("Kompletuj dalej", "primary", "listcheck", full=True)}</div>', pad='16px')
conf = card(h2('Do potwierdzenia', pill('1', 'danger'))
            + f'<div style="display: flex; justify-content: space-between; gap: 10px; align-items: center">{strong("#C81E02", "dziś 17–19 · 5 pozycji · 32,38 zł")}'
              f'{btn("Potwierdź", "primary", small=True)}</div>', pad='16px')
packed = card(h2('Spakowane — czekają na kuriera', pill('3', 'accent'))
              + muted('Kurier Dowózka.pl przyjedzie ok. 12:40. Wydanie potwierdzisz w zakładce „Wydania”.', 13)
              + f'<div style="margin-top: 12px">{btn("Wydaj kurierowi", "secondary", "package", full=True)}</div>', pad='16px')
put('P01-Dzis.dc.html', phone('Dziś — pracownik sklepu', top, rnd + conf + packed, EMP_NAV, 'Dziś'))

# ---------- P02 Kompletacja ----------
top = ph_top('Lista zakupów', 'Runda 12:00 · Raba Wyżna', back=True, right=pill('18/26', 'brand'))
groups = [
    ('Pieczywo', [('Bułka kajzerka', '× 10 szt · 3 zamówienia', 'kupiono'), ('Chleb wiejski 600 g', '× 3 szt · 2 zamówienia', 'kupiono')]),
    ('Nabiał', [('Jaja z wolnego wybiegu (10)', '× 2 op. · 2 zamówienia', 'brak'), ('Mleko 2% 1 l', '× 5 szt · 3 zamówienia', 'todo'),
                ('Masło 200 g', '× 2 szt · 2 zamówienia', 'todo')]),
    ('Owoce i warzywa', [('Jabłka', '× 3,5 kg · 3 zamówienia', 'todo')]),
]
lst = ''
for g, items in groups:
    lst += (f'<div style="font-size: 12px; font-weight: 600; letter-spacing: 0.08em; text-transform: uppercase; color: {MUTED}; margin-top: 8px">{g}</div>'
            f'<ul style="list-style: none; margin: 0; padding: 0">{"".join(check_row(*i) for i in items)}</ul>')
filt = (f'<div style="display: flex; gap: 8px">{pill("Do kupienia 8", "brand", 13)}{pill("Kupione 16", "neutral", 13)}{pill("Braki 2", "danger", 13)}</div>')
main = filt + card(lst, pad='6px 16px 12px') + note_line('alert', 'Brak oznacza, że klient nie dostanie tej pozycji — zamówienie zostanie skorygowane.', 'warning')
put('P02-Kompletacja.dc.html', phone('Kompletacja — pracownik sklepu', top, main, EMP_NAV, 'Kompletacja'))

# ---------- P03 Pakowanie ----------
top = ph_top('#4F2A91', 'Pakowanie · dziś 13:00–15:00', back=True, right=status('Kompletowane'))
lines = [('Chleb wiejski 600 g', '1 szt', True), ('Bułka kajzerka', '4 szt', True), ('Mleko 2% 1 l', '2 szt', True),
         ('Jabłka', '1,0 kg', True), ('Jaja z wolnego wybiegu (10)', 'brak w sklepie', False)]
chk = ''.join(f'<label style="display: flex; align-items: center; gap: 12px; min-height: 48px; border-top: 1px solid {LINE2}">'
              f'<input type="checkbox" {"checked" if ok else ""} {"disabled" if not ok else ""} style="width: 22px; height: 22px; accent-color: {DEEP}">'
              f'<span style="flex: 1; font-size: 14.5px; {"" if ok else "text-decoration: line-through; color: " + MUTED}">{n}</span>'
              f'<span style="font-size: 13px; color: {MUTED if ok else "#B91C1C"}">{q}</span></label>' for n, q, ok in lines)
bags = (f'<div style="display: flex; align-items: center; justify-content: space-between">{strong("Liczba toreb", "kurier sprawdzi przy odbiorze")}'
        f'<div style="display: flex; align-items: center; gap: 6px"><button type="button" aria-label="Mniej toreb" style="width: 44px; height: 44px; border-radius: 50%; border: 1px solid {LINE}; background: #FFFFFF; font-size: 20px; cursor: pointer">−</button>'
        f'<span style="{HFONT}; font-size: 22px; font-weight: 700; width: 30px; text-align: center">2</span>'
        f'<button type="button" aria-label="Więcej toreb" style="width: 44px; height: 44px; border-radius: 50%; border: 1px solid {LINE}; background: #FFFFFF; font-size: 20px; cursor: pointer">+</button></div></div>')
main = (card(f'<div style="display: flex; justify-content: space-between">{strong("Klient K-4F2A91", "kod pocztowy 34-721")}<span style="font-weight: 700">37,94 zł</span></div>', pad='14px 16px')
        + card(chk, pad='4px 16px 6px') + card(bags, pad='12px 16px')
        + btn('Spakowane — gotowe do odbioru', 'primary', 'package', full=True)
        + muted('Po oznaczeniu zamówienie pojawi się kurierowi Dowózka.pl do odbioru.', 12.5))
put('P03-Pakowanie.dc.html', phone('Pakowanie zamówienia — pracownik sklepu', top, main, EMP_NAV, 'Zamówienia'))

# ---------- P04 Wydanie kurierowi ----------
top = ph_top('Wydanie kurierowi', 'Raba Wyżna · runda 12:00', back=True)
who = card(f'<div style="display: flex; align-items: center; gap: 12px"><span style="width: 44px; height: 44px; border-radius: 50%; background: {TINT}; color: {DEEP}; '
           f'display: flex; align-items: center; justify-content: center">{icon("truck", 22)}</span>'
           f'<div style="flex: 1">{strong("Kurier Dowózka.pl", "przypisany do kursu 12:00 · na miejscu")}</div>{pill("Przyjechał", "success")}</div>', pad='14px 16px')
ords = ''.join(f'<label style="display: flex; align-items: center; gap: 12px; min-height: 56px; border-top: 1px solid {LINE2}">'
               f'<input type="checkbox" checked style="width: 22px; height: 22px; accent-color: {DEEP}">'
               f'<span style="flex: 1">{strong(n, s)}</span>{pill(b, "accent")}</label>'
               for n, s, b in [('#4F2A91', 'K-4F2A91 · 13:00–15:00', '2 torby'), ('#9B07C3', 'K-9B07C3 · 13:00–15:00', '1 torba'),
                               ('#5D10AE', 'K-5D10AE · 13:00–15:00', '1 torba')])
main = (who + card(h2('Spakowane zamówienia', pill('4 torby', 'neutral')) + ords, pad='14px 16px 8px')
        + note_line('alert', '#1A77B2 jeszcze w kompletacji — kurier zabierze je w kolejnym kursie albo poczeka.', 'warning')
        + btn('Potwierdź wydanie 3 zamówień', 'primary', 'check', full=True))
put('P04-Wydanie.dc.html', phone('Wydanie kurierowi — pracownik sklepu', top, main, EMP_NAV, 'Wydania'))

# ---------- D01 Trasa ----------
top = ph_top('Kurs 12:00', 'Wtorek, 1 grudnia · Marek N. (dostawca)', right=pill('3 z 8', 'brand'))
def tstop(n, a, b, kind, state):
    col = {'done': '#15803D', 'now': ACC, 'next': '#C9D6D6'}[state]
    ring = (f'background: {col}; color: {"#FFFFFF" if state == "done" else INK}' if state != 'next' else f'background: #FFFFFF; border: 2px solid {col}; color: {MUTED}')
    inner = icon('check', 15, '#FFFFFF', 3) if state == 'done' else str(n)
    k = pill('odbiór', 'accent') if kind == 'odbior' else pill('dostawa', 'brand')
    bg = 'background: #FFFBEB; border-radius: 14px; padding-left: 10px; padding-right: 10px;' if state == 'now' else ''
    return (f'<li style="display: flex; gap: 12px; align-items: center; padding: 11px 0; {bg}">'
            f'<span style="width: 30px; height: 30px; border-radius: 50%; {ring}; display: flex; align-items: center; justify-content: center; font-weight: 700; font-size: 13px; flex: none; box-sizing: border-box">{inner}</span>'
            f'<div style="flex: 1; min-width: 0">{strong(a, b)}</div>{k}</li>')
stops = [(1, 'Rapacz — Raba Wyżna', 'odebrano 12:44 · 4 torby', 'odbior', 'done'),
         (2, 'Rapacz — Spytkowice', 'teraz · 2 zamówienia, 3 torby', 'odbior', 'now'),
         (3, 'Rapacz — Klikuszowa', '1 zamówienie · w kompletacji', 'odbior', 'next'),
         (4, 'Raba Wyżna 312', 'K-4F2A91 · 13:00–15:00', 'dostawa', 'next'),
         (5, 'Raba Wyżna 88', 'K-9B07C3 · 13:00–15:00', 'dostawa', 'next'),
         (6, 'Spytkowice 201', 'K-21DD40 · 13:00–15:00', 'dostawa', 'next'),
         (7, 'Bielanka 12', 'K-5D10AE · 13:00–15:00', 'dostawa', 'next')]
main = (card(f'<div style="display: flex; gap: 10px">{btn("Nawiguj do Spytkowic", "primary", "nav", full=True)}</div>', pad='12px')
        + card(f'<ol style="list-style: none; margin: 0; padding: 0">{"".join(tstop(*s) for s in stops)}</ol>', pad='6px 14px')
        + muted('Kolejność ustala operator. Adres i telefon klienta widzisz tylko dla dostaw przypisanych do Ciebie.', 12.5))
put('D01-Trasa.dc.html', phone('Trasa kursu — dostawca', top, main, DRV_NAV, 'Trasa'))

# ---------- D02 Odbiór w sklepie ----------
top = ph_top('Rapacz — Spytkowice', 'Odbiór · przystanek 2 z 8', back=True)
addr = card(f'<div style="display: flex; gap: 12px; align-items: flex-start">{icon("pin", 22, DEEP)}<div style="flex: 1">{strong("Spytkowice 14B", "34-745 Spytkowice · wejście od parkingu")}</div></div>'
            f'<div style="display: flex; gap: 10px; margin-top: 12px">{btn("Nawiguj", "secondary", "nav")}{btn("Zadzwoń do sklepu", "secondary", "phone")}</div>', pad='14px 16px')
pk = ''.join(f'<label style="display: flex; align-items: center; gap: 12px; min-height: 56px; border-top: 1px solid {LINE2}">'
             f'<input type="checkbox" {"checked" if c else ""} style="width: 22px; height: 22px; accent-color: {DEEP}">'
             f'<span style="flex: 1">{strong(n, s)}</span>{pill(b, "accent")}</label>'
             for n, s, b, c in [('#21DD40', 'K-21DD40 · dostawa 13:00–15:00', '2 torby', True), ('#5D10AE', 'K-5D10AE · dostawa 13:00–15:00', '1 torba', False)])
main = (addr + card(h2('Do odebrania', pill('3 torby', 'neutral')) + pk, pad='14px 16px 8px')
        + note_line('package', 'Sprawdź numer na torbie. Sklep widzi Twoje potwierdzenie od razu.', 'accent')
        + btn('Odebrano 2 zamówienia', 'primary', 'check', full=True))
put('D02-Odbior.dc.html', phone('Odbiór w sklepie — dostawca', top, main, DRV_NAV, 'Trasa'))

# ---------- D03 Dostawa u klienta ----------
top = ph_top('Raba Wyżna 312', 'Dostawa · przystanek 4 z 8', back=True, right=status('W dostawie'))
main = (card(f'<div style="font-size: 12.5px; color: {MUTED}">Okno dostawy</div><div style="{HFONT}; font-size: 24px; font-weight: 700">13:00–15:00</div>'
             f'<div style="margin-top: 10px">{sum_row("Klient", "K-4F2A91")}{sum_row("Torby", "2 · zamówienie #4F2A91")}{sum_row("Płatność", "zamówienie testowe — nic nie pobierasz")}</div>', pad='14px 16px')
        + card(f'<div style="display: flex; gap: 10px; align-items: flex-start">{icon("message", 20, DEEP)}<div>{strong("Uwagi klienta")}'
               f'{muted("Dom z zieloną bramą, proszę dzwonić — dzwonek nie działa.", 13.5)}</div></div>', pad='14px 16px')
        + f'<div style="display: grid; grid-template-columns: 1fr 1fr; gap: 10px">{btn("Nawiguj", "secondary", "nav", full=True)}{btn("Zadzwoń", "secondary", "phone", full=True)}</div>'
        + btn('Dostarczono', 'primary', 'check', full=True) + btn('Problem z dostawą', 'ghost', 'alert', full=True)
        + muted('Telefon klienta działa tylko w trakcie tej dostawy.', 12.5))
put('D03-Dostawa.dc.html', phone('Dostawa u klienta — dostawca', top, main, DRV_NAV, 'Trasa'))

# ---------- D04 Zgłoszenie dostawcy ----------
top = f'<div style="padding: 4px 0">{logo(22)}</div>'
steps = ''.join(f'<li style="display: flex; gap: 12px; padding: 10px 0">'
                f'<span style="width: 28px; height: 28px; border-radius: 50%; flex: none; display: flex; align-items: center; justify-content: center; '
                f'{"background: #15803D" if d else "border: 2px solid #C9D6D6; box-sizing: border-box"}">{icon("check", 14, "#FFFFFF", 3) if d else ""}</span>'
                f'<div>{strong(t, s)}</div></li>'
                for t, s, d in [('Zgłoszenie wysłane', '1 grudnia, 10:12', True), ('Weryfikacja przez Dowózka.pl', 'zwykle do 2 dni roboczych', False),
                                ('Przypisanie do kursów', 'dostaniesz e-mail i zobaczysz trasę w panelu', False)])
main = (card(f'<div style="width: 52px; height: 52px; border-radius: 16px; background: {TINT}; display: flex; align-items: center; justify-content: center">{icon("truck", 26, DEEP)}</div>'
             f'<div style="{HFONT}; font-size: 22px; font-weight: 700; margin-top: 14px">Dziękujemy za zgłoszenie</div>'
             f'{muted("Sprawdzimy dane i aktywujemy konto dostawcy. Do tego czasu panel pokazuje tylko ten ekran.", 14)}', pad='18px')
        + card(f'<ol style="list-style: none; margin: 0; padding: 0">{steps}</ol>', pad='8px 16px')
        + btn('Wyloguj', 'secondary', 'logout', full=True))
put('D04-Zgloszenie.dc.html', phone('Zgłoszenie dostawcy — oczekiwanie', top, main, [], ''))

# ---------- Main: Logowanie ----------
roles = ''.join(f'<li style="display: flex; gap: 12px; align-items: flex-start">{icon(ic, 22, "#BFF1F1")}'
                f'<div><div style="font-weight: 600; color: #FFFFFF">{t}</div><div style="font-size: 14px; color: #CDEDED; line-height: 1.5">{d}</div></div></li>'
                for ic, t, d in [('route', 'Zespół Dowózka.pl', 'sklepy, zamówienia, odbiory i trasy'),
                                 ('store', 'Administrator sklepu', 'oferta, lokalizacje, zespół, płatności'),
                                 ('listcheck', 'Pracownik sklepu', 'kompletacja, pakowanie, wydanie kurierowi'),
                                 ('truck', 'Dostawca', 'trasa, odbiory w sklepach, dostawy')])
body = (f'<div style="min-height: 900px; display: flex; flex-wrap: wrap; background: {SURF}; color: {INK}; font-family: Inter, system-ui, sans-serif">'
        f'<section style="flex: 1 1 420px; background: {DEEP}; padding: 48px 56px; box-sizing: border-box; display: flex; flex-direction: column; gap: 36px">'
        f'{logo(30, light=True)}<div style="margin-top: auto"><h1 style="margin: 0; {HFONT}; font-size: 40px; line-height: 1.15; color: #FFFFFF; max-width: 460px">Panel dla sklepów, dostawców i zespołu Dowózka.pl</h1>'
        f'<p style="margin: 14px 0 0; font-size: 16px; color: #CDEDED; max-width: 460px; line-height: 1.55">Jedno logowanie — każdy widzi tylko swoje sekcje.</p></div>'
        f'<ul style="list-style: none; margin: 0 0 auto; padding: 0; display: flex; flex-direction: column; gap: 18px">{roles}</ul></section>'
        f'<section style="flex: 1.2 1 420px; display: flex; align-items: center; justify-content: center; padding: 48px 24px; box-sizing: border-box">'
        f'<form style="width: 100%; max-width: 400px; display: flex; flex-direction: column; gap: 16px">'
        f'<h2 style="margin: 0; {HFONT}; font-size: 28px; font-weight: 700">Zaloguj się</h2>'
        + field('E-mail', ph='adres e-mail', fid='le', typ='email') + field('Hasło', ph='hasło', fid='lp', typ='password')
        + f'<div style="display: flex; justify-content: space-between; align-items: center"><label style="display: flex; gap: 8px; align-items: center; font-size: 14px">'
          f'<input type="checkbox" style="accent-color: {DEEP}">Zapamiętaj mnie</label><a href="#" style="font-size: 14px; font-weight: 600">Nie pamiętasz hasła?</a></div>'
        + btn('Zaloguj się', 'primary', full=True)
        + f'<div style="border-top: 1px solid {LINE}; padding-top: 16px; display: flex; flex-direction: column; gap: 10px">'
          f'{muted("Nie masz konta?", 14)}<div style="display: grid; grid-template-columns: 1fr 1fr; gap: 10px">'
          f'{btn("Załóż konto sklepu", "secondary", "store", full=True)}{btn("Zostań dostawcą", "secondary", "truck", full=True)}</div>'
          f'{muted("Klienci zamawiają w aplikacji Dowózka.pl — nie potrzebują panelu.", 12.5)}</div>'
        + '</form></section></div>')
put('Main.dc.html', doc('Logowanie do panelu', body, 1440, 900))
