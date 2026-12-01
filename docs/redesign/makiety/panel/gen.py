# Generator makiet panelu Dowózka.pl (kanwa Design): wspólne klocki -> pliki project/*.dc.html + canvas.json.
import io, json, os, re

ROOT = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(ROOT, 'project')
os.makedirs(OUT, exist_ok=True)

INK, MUTED, SURF, CARD, LINE, LINE2 = '#1F2A37', '#5B6675', '#F3F8F8', '#FFFFFF', '#E3EBEB', '#EEF3F3'
BRAND, DEEP, TINT, ACC = '#14B9BA', '#097778', '#E6F7F7', '#FFB703'
TONES = {
    'brand': ('#E6F7F7', '#097778'), 'info': ('#EFF6FF', '#1D4ED8'), 'success': ('#E9F7EE', '#15803D'),
    'warning': ('#FEF3E2', '#B45309'), 'danger': ('#FDECEC', '#B91C1C'), 'neutral': ('#EEF2F2', '#3D4A57'),
    'accent': ('#FFF1CC', '#7A4E00'),
}
STATUS = {'Złożone': 'brand', 'Potwierdzone': 'brand', 'Kompletowane': 'info', 'Spakowane': 'accent',
          'W dostawie': 'brand', 'Dostarczone': 'success', 'Anulowane': 'danger'}
HFONT = 'font-family: Poppins, Inter, system-ui, sans-serif'

ICONS = {
    'home': '<path d="M3 10.5 12 3l9 7.5V20a1 1 0 0 1-1 1h-5v-6h-6v6H4a1 1 0 0 1-1-1z"/>',
    'receipt': '<path d="M6 3h12v18l-3-2-3 2-3-2-3 2z"/><path d="M9 8h6M9 12h6M9 16h4"/>',
    'truck': '<path d="M3 6h11v10H3zM14 9h4l3 3v4h-7"/><circle cx="7" cy="18" r="2"/><circle cx="17" cy="18" r="2"/>',
    'bag': '<path d="M6 7h12l-1 13H7z"/><path d="M9 7a3 3 0 0 1 6 0"/>',
    'store': '<path d="M4 9l1.5-5h13L20 9"/><path d="M4 9h16v2a3 3 0 0 1-5 2 3 3 0 0 1-6 0 3 3 0 0 1-5-2z"/><path d="M5 13v8h14v-8"/><path d="M10 21v-5h4v5"/>',
    'users': '<circle cx="9" cy="8" r="3.5"/><path d="M2.5 20a6.5 6.5 0 0 1 13 0"/><path d="M16 4.5a3.5 3.5 0 0 1 0 7M18 14a6 6 0 0 1 3.5 6"/>',
    'wallet': '<rect x="3" y="6" width="18" height="14" rx="2"/><path d="M3 10h18M16 15h2"/>',
    'help': '<circle cx="12" cy="12" r="9"/><path d="M9.5 9.5a2.5 2.5 0 1 1 3.5 2.3c-.6.3-1 .9-1 1.6V14M12 17.5v.01"/>',
    'sliders': '<path d="M4 6h10M18 6h2M4 12h4M12 12h8M4 18h12"/><circle cx="16" cy="6" r="2"/><circle cx="10" cy="12" r="2"/><circle cx="18" cy="18" r="2"/>',
    'activity': '<path d="M3 12h4l3-8 4 16 3-8h4"/>',
    'grid': '<rect x="4" y="4" width="7" height="7" rx="1.5"/><rect x="13" y="4" width="7" height="7" rx="1.5"/><rect x="4" y="13" width="7" height="7" rx="1.5"/><rect x="13" y="13" width="7" height="7" rx="1.5"/>',
    'qr': '<rect x="3" y="3" width="7" height="7" rx="1"/><rect x="14" y="3" width="7" height="7" rx="1"/><rect x="3" y="14" width="7" height="7" rx="1"/><path d="M14 14h3v3h-3zM20 14v.01M14 20h.01M17 20h4v-3"/>',
    'doc': '<path d="M14 3H7a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V8z"/><path d="M14 3v5h5M9 13h6M9 17h6"/>',
    'check': '<path d="m5 12 5 5 9-10"/>',
    'x': '<path d="M6 6l12 12M18 6 6 18"/>',
    'clock': '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
    'pin': '<path d="M12 21s-7-6.2-7-11a7 7 0 0 1 14 0c0 4.8-7 11-7 11z"/><circle cx="12" cy="10" r="2.5"/>',
    'phone': '<path d="M5 4h4l2 5-2.5 1.5a11 11 0 0 0 5 5L15 13l5 2v4a2 2 0 0 1-2 2A16 16 0 0 1 3 6a2 2 0 0 1 2-2"/>',
    'nav': '<path d="M3 11 21 3l-8 18-2-8z"/>',
    'search': '<circle cx="11" cy="11" r="7"/><path d="m20 20-3.5-3.5"/>',
    'plus': '<path d="M12 5v14M5 12h14"/>',
    'upload': '<path d="M12 16V4M7 9l5-5 5 5M4 20h16"/>',
    'download': '<path d="M12 4v12M7 11l5 5 5-5M4 20h16"/>',
    'chevd': '<path d="m6 9 6 6 6-6"/>',
    'chevr': '<path d="m9 6 6 6-6 6"/>',
    'chevl': '<path d="m15 6-6 6 6 6"/>',
    'up': '<path d="m6 15 6-6 6 6"/>',
    'bell': '<path d="M6 8a6 6 0 0 1 12 0c0 7 3 9 3 9H3s3-2 3-9"/><path d="M10.3 21a1.94 1.94 0 0 0 3.4 0"/>',
    'alert': '<path d="M12 3 2 20h20z"/><path d="M12 10v4M12 17.5v.01"/>',
    'package': '<path d="m21 8-9-5-9 5 9 5z"/><path d="M3 8v8l9 5 9-5V8M12 13v8"/>',
    'route': '<circle cx="6" cy="19" r="2"/><circle cx="18" cy="5" r="2"/><path d="M6 17V9a4 4 0 0 1 4-4h2M18 7v8a4 4 0 0 1-4 4h-2"/>',
    'logout': '<path d="M15 4h4v16h-4M10 8l-4 4 4 4M6 12h10"/>',
    'refresh': '<path d="M20 11a8 8 0 1 0-2.3 5.7M20 4v7h-7"/>',
    'user': '<circle cx="12" cy="8" r="4"/><path d="M4 21a8 8 0 0 1 16 0"/>',
    'eyeoff': '<path d="M3 3l18 18M10.6 6.1A9.8 9.8 0 0 1 12 6c6 0 10 6 10 6a17 17 0 0 1-3.2 3.8M6.6 6.6A17 17 0 0 0 2 12s4 6 10 6a9.6 9.6 0 0 0 4.4-1.1"/>',
    'mail': '<rect x="3" y="5" width="18" height="14" rx="2"/><path d="m3 7 9 6 9-6"/>',
    'lock': '<rect x="5" y="11" width="14" height="10" rx="2"/><path d="M8 11V7a4 4 0 0 1 8 0v4"/>',
    'listcheck': '<path d="M8 6h13M8 12h13M8 18h13"/><path d="m3 6 1 1 2-2M3 12l1 1 2-2M3 18l1 1 2-2"/>',
    'message': '<path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"/>',
    'grip': '<circle cx="9" cy="6" r="1"/><circle cx="15" cy="6" r="1"/><circle cx="9" cy="12" r="1"/><circle cx="15" cy="12" r="1"/><circle cx="9" cy="18" r="1"/><circle cx="15" cy="18" r="1"/>',
    'shield': '<path d="M12 3 4 6v6c0 5 3.5 8 8 9 4.5-1 8-4 8-9V6z"/>',
    'tag': '<path d="M3 12V4h8l10 10-8 8z"/><circle cx="7.5" cy="8.5" r="1.5"/>',
    'calendar': '<rect x="3" y="5" width="18" height="16" rx="2"/><path d="M3 10h18M8 3v4M16 3v4"/>',
    'dots': '<circle cx="5" cy="12" r="1"/><circle cx="12" cy="12" r="1"/><circle cx="19" cy="12" r="1"/>',
    'image': '<rect x="3" y="4" width="18" height="16" rx="2"/><circle cx="9" cy="10" r="2"/><path d="m21 17-5-5-9 8"/>',
    'flag': '<path d="M5 21V4h11l-2 4 2 4H5"/>',
}


def icon(name, size=20, color='currentColor', sw=2, label=None):
    a11y = f'role="img" aria-label="{label}"' if label else 'aria-hidden="true"'
    return (f'<svg width="{size}" height="{size}" viewBox="0 0 24 24" fill="none" stroke="{color}" stroke-width="{sw}" '
            f'stroke-linecap="round" stroke-linejoin="round" {a11y} style="flex: none">{ICONS[name]}</svg>')


_LOGO_PATHS = re.findall(r'd="([^"]+)"', io.open(os.path.join(ROOT, 'logo_mark.svg'), encoding='utf-8').read())


def logo(h=26, word=True, light=False):
    mark = (f'<svg height="{h}" viewBox="785 8147 19414 13407" role="img" aria-label="Dowózka.pl" style="flex: none">'
            + ''.join(f'<path fill="{"#FFFFFF" if light else BRAND}" d="{d}"/>' for d in _LOGO_PATHS) + '</svg>')
    if not word:
        return mark
    c1 = '#FFFFFF' if light else INK
    c2 = '#BFF1F1' if light else BRAND
    return (f'<div style="display: flex; align-items: center; gap: 9px">{mark}'
            f'<span style="{HFONT}; font-weight: 700; font-size: {round(h * 0.78)}px; color: {c1}; letter-spacing: -0.01em">Dowózka<span style="color: {c2}">.pl</span></span></div>')


def pill(text, tone='neutral', size=12.5):
    bg, fg = TONES[tone]
    return (f'<span style="display: inline-flex; align-items: center; gap: 6px; padding: 4px 10px; border-radius: 999px; '
            f'background: {bg}; color: {fg}; font-size: {size}px; font-weight: 600; white-space: nowrap">{text}</span>')


def status(text):
    return pill(text, STATUS.get(text, 'neutral'))


def btn(text, kind='primary', ic=None, small=False, full=False):
    base = (f'display: inline-flex; align-items: center; justify-content: center; gap: 8px; border-radius: 999px; '
            f'font-family: Inter, system-ui, sans-serif; font-weight: 600; font-size: {13.5 if small else 14.5}px; '
            f'min-height: {36 if small else 44}px; padding: 0 {14 if small else 18}px; cursor: pointer; white-space: nowrap; box-sizing: border-box')
    if full:
        base += '; width: 100%'
    kinds = {
        'primary': f'background: {DEEP}; color: #FFFFFF; border: 0',
        'secondary': f'background: #FFFFFF; color: {INK}; border: 1px solid #D3DEDE',
        'ghost': f'background: transparent; color: {DEEP}; border: 0',
        'danger': 'background: #FFFFFF; color: #B91C1C; border: 1px solid #F1C4C4',
        'accent': f'background: {ACC}; color: {INK}; border: 0',
        'dark': f'background: {INK}; color: #FFFFFF; border: 0',
    }
    inner = (icon(ic, 18) if ic else '') + text
    return f'<button type="button" style="{base}; {kinds[kind]}">{inner}</button>'


def card(inner, pad='20px 22px', extra=''):
    return (f'<section style="background: {CARD}; border: 1px solid {LINE}; border-radius: 20px; padding: {pad}; '
            f'box-sizing: border-box; min-width: 0; {extra}">{inner}</section>')


def h2(text, right=''):
    return (f'<div style="display: flex; align-items: center; justify-content: space-between; gap: 12px; margin-bottom: 14px">'
            f'<h2 style="margin: 0; {HFONT}; font-size: 18px; font-weight: 600; color: {INK}">{text}</h2>{right}</div>')


def muted(text, size=13.5):
    return f'<p style="margin: 0; font-size: {size}px; line-height: 1.5; color: {MUTED}">{text}</p>'


def kpi(label, value, note, tone='brand', ic='receipt'):
    bg, fg = TONES[tone]
    return card(
        f'<div style="display: flex; align-items: center; gap: 10px"><span style="width: 36px; height: 36px; border-radius: 10px; '
        f'background: {bg}; display: flex; align-items: center; justify-content: center">{icon(ic, 19, fg)}</span>'
        f'<span style="font-size: 13.5px; color: {MUTED}; font-weight: 500">{label}</span></div>'
        f'<div style="{HFONT}; font-size: 32px; font-weight: 700; margin-top: 12px; font-variant-numeric: tabular-nums">{value}</div>'
        f'<div style="font-size: 13px; color: {MUTED}; margin-top: 2px">{note}</div>', pad='18px 20px')


def table(cols, rows, widths=None):
    th = ''.join(f'<th style="text-align: left; padding: 12px 16px; font-size: 12.5px; font-weight: 600; color: {MUTED}; '
                 f'border-bottom: 1px solid {LINE}; white-space: nowrap">{c}</th>' for c in cols)
    body = ''
    for r in rows:
        sel = isinstance(r, dict)
        cells = r['cells'] if sel else r
        bgrow = f' style="background: {TINT}"' if sel and r.get('selected') else ''
        body += f'<tr{bgrow}>' + ''.join(
            f'<td style="padding: 13px 16px; border-bottom: 1px solid {LINE2}; font-size: 14px; vertical-align: middle; '
            f'font-variant-numeric: tabular-nums">{c}</td>' for c in cells) + '</tr>'
    return (f'<div style="overflow-x: auto; background: {CARD}; border: 1px solid {LINE}; border-radius: 20px">'
            f'<table style="width: 100%; border-collapse: collapse; min-width: 720px"><thead><tr>{th}</tr></thead><tbody>{body}</tbody></table></div>')


def strong(t, sub=None):
    s = f'<div style="font-weight: 600; color: {INK}">{t}</div>'
    if sub:
        s += f'<div style="font-size: 12.5px; color: {MUTED}; margin-top: 2px">{sub}</div>'
    return s


def field(label, value='', ph='', fid='f', typ='text', hint=None, sel=None, w=None):
    st = (f'height: 44px; border: 1px solid #D3DEDE; border-radius: 12px; padding: 0 14px; font-size: 14px; '
          f'font-family: Inter, system-ui, sans-serif; color: {INK}; background: #FFFFFF; box-sizing: border-box; width: 100%')
    if sel:
        ctrl = f'<select id="{fid}" style="{st}">' + ''.join(f'<option>{o}</option>' for o in sel) + '</select>'
    else:
        ctrl = f'<input id="{fid}" type="{typ}" value="{value}" placeholder="{ph}" style="{st}">'
    h = f'<span style="font-size: 12.5px; color: {MUTED}">{hint}</span>' if hint else ''
    wd = f'width: {w}; ' if w else ''
    return (f'<div style="{wd}display: flex; flex-direction: column; gap: 6px; min-width: 0">'
            f'<label for="{fid}" style="font-size: 13px; font-weight: 600; color: {INK}">{label}</label>{ctrl}{h}</div>')


def header(title, sub=None, actions='', eyebrow=None):
    eb = (f'<div style="font-size: 12.5px; font-weight: 600; letter-spacing: 0.08em; text-transform: uppercase; color: {DEEP}; '
          f'margin-bottom: 6px">{eyebrow}</div>') if eyebrow else ''
    sb = f'<p style="margin: 6px 0 0; font-size: 14.5px; color: {MUTED}">{sub}</p>' if sub else ''
    return (f'<header style="display: flex; flex-wrap: wrap; align-items: flex-end; justify-content: space-between; gap: 16px">'
            f'<div>{eb}<h1 style="margin: 0; {HFONT}; font-size: 28px; font-weight: 700; letter-spacing: -0.01em">{title}</h1>{sb}</div>'
            f'<div style="display: flex; flex-wrap: wrap; gap: 10px; align-items: center">{actions}</div></header>')


def tabs(items, active):
    out = ''
    for t in items:
        on = t == active or (isinstance(t, tuple) and t[0] == active)
        label, count = (t if isinstance(t, tuple) else (t, None))
        cnt = f' <span style="color: {MUTED}; font-weight: 500">{count}</span>' if count is not None else ''
        stl = (f'border-bottom: 2px solid {DEEP}; color: {DEEP}; font-weight: 600' if on
               else f'border-bottom: 2px solid transparent; color: {MUTED}; font-weight: 500')
        out += (f'<button type="button" style="background: none; border: 0; border-radius: 0; padding: 10px 2px; font-size: 14.5px; '
                f'font-family: Inter, system-ui, sans-serif; cursor: pointer; {stl}">{label}{cnt}</button>')
    return f'<div role="tablist" style="display: flex; flex-wrap: wrap; gap: 22px; border-bottom: 1px solid {LINE}">{out}</div>'


# ---------- nawigacja boczna ----------
NAV = {
    'admin': [
        ('Operacje', [('pulpit', 'Pulpit dnia', 'home', None), ('odbiory', 'Odbiory i trasy', 'route', '5'),
                      ('kurs', 'Mój kurs', 'truck', None), ('zamowienia', 'Zamówienia', 'receipt', None)]),
        ('Sklepy', [('sklepy', 'Sklepy i sieci', 'store', None), ('kategorie', 'Kategorie', 'grid', None)]),
        ('Ludzie', [('uzytkownicy', 'Użytkownicy i role', 'users', '2')]),
        ('Pieniądze', [('rozliczenia', 'Rozliczenia', 'wallet', None)]),
        ('Pomoc i system', [('wsparcie', 'Uwagi i wsparcie', 'help', None), ('konfiguracja', 'Konfiguracja', 'sliders', None)]),
    ],
    'sklep': [
        ('Dziś', [('pulpit', 'Pulpit', 'home', None), ('zamowienia', 'Zamówienia', 'receipt', '2'),
                  ('rundy', 'Zakupy w rundach', 'listcheck', None)]),
        ('Sklep', [('oferta', 'Oferta', 'tag', None), ('lokalizacje', 'Lokalizacje i dostawa', 'pin', None),
                   ('qr', 'Kody QR', 'qr', None)]),
        ('Zarządzanie', [('zespol', 'Zespół', 'users', None), ('platnosci', 'Płatności i dokumenty', 'wallet', None),
                         ('start', 'Start sklepu', 'flag', '4/6')]),
    ],
}
CONTEXT = {
    'admin': ('Dowózka.pl', 'Administrator platformy', None),
    'sklep': ('Rapacz Market', 'Administrator sklepu', 'Wszystkie lokalizacje (4)'),
}


def sidebar(role, active):
    org, rl, loc = CONTEXT[role]
    ctx = (f'<div style="background: {SURF}; border-radius: 14px; padding: 12px 14px">'
           f'<div style="font-size: 14px; font-weight: 600">{org}</div><div style="font-size: 12.5px; color: {MUTED}; margin-top: 2px">{rl}</div>')
    if loc:
        ctx += (f'<label for="lok-{role}" style="display: block; font-size: 12px; color: {MUTED}; margin-top: 10px">Lokalizacja</label>'
                f'<select id="lok-{role}" style="margin-top: 4px; width: 100%; height: 40px; border: 1px solid #D3DEDE; border-radius: 10px; '
                f'padding: 0 10px; font-size: 13.5px; font-family: Inter, system-ui, sans-serif; background: #FFFFFF; color: {INK}">'
                f'<option>{loc}</option><option>Raba Wyżna</option><option>Spytkowice</option><option>Rabka-Zdrój</option>'
                f'<option>Klikuszowa</option></select>')
    ctx += '</div>'
    groups = ''
    for gname, items in NAV[role]:
        links = ''
        for iid, label, ic, badge in items:
            on = iid == active
            st = (f'background: {TINT}; color: {DEEP}; font-weight: 600' if on else f'color: #33404F; font-weight: 500')
            bd = (f'<span style="margin-left: auto; font-size: 12px; font-weight: 700; background: {"#FFFFFF" if on else TINT}; '
                  f'color: {DEEP}; border-radius: 999px; padding: 2px 8px">{badge}</span>') if badge else ''
            cur = ' aria-current="page"' if on else ''
            links += (f'<a href="#" {cur} style="display: flex; align-items: center; gap: 12px; min-height: 42px; padding: 0 12px; '
                      f'border-radius: 12px; text-decoration: none; font-size: 14.5px; {st}">{icon(ic, 19)}{label}{bd}</a>')
        groups += (f'<div style="display: flex; flex-direction: column; gap: 2px"><div style="font-size: 11.5px; font-weight: 600; '
                   f'letter-spacing: 0.08em; text-transform: uppercase; color: {MUTED}; padding: 0 12px 6px">{gname}</div>{links}</div>')
    who = ('Administrator Dowózka.pl' if role == 'admin' else 'Właściciel sklepu')
    user = (f'<div style="margin-top: auto; display: flex; align-items: center; gap: 10px; padding: 12px; border-top: 1px solid {LINE}">'
            f'<span style="width: 34px; height: 34px; border-radius: 50%; background: {TINT}; color: {DEEP}; display: flex; '
            f'align-items: center; justify-content: center; font-weight: 700; font-size: 13px">{who[0]}</span>'
            f'<span style="font-size: 13.5px; font-weight: 500">{who}</span>'
            f'<button type="button" aria-label="Wyloguj" style="margin-left: auto; background: none; border: 0; color: {MUTED}; '
            f'width: 40px; height: 40px; cursor: pointer">{icon("logout", 18)}</button></div>')
    return (f'<nav aria-label="Nawigacja panelu" style="flex: 1 1 232px; max-width: 260px; background: #FFFFFF; border-right: 1px solid {LINE}; '
            f'padding: 22px 14px 14px; box-sizing: border-box; display: flex; flex-direction: column; gap: 20px">'
            f'<div style="padding: 0 8px">{logo(24)}</div>{ctx}{groups}{user}</nav>')


HELMET = ('<helmet><link rel="preconnect" href="https://fonts.googleapis.com">'
          '<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700&amp;family=Poppins:wght@500;600;700&amp;display=swap">'
          '<style>body{margin:0}a{color:#097778}a:hover{color:#075C5D}</style></helmet>')


def doc(title, body, w, h):
    props = json.dumps({'$preview': {'width': w, 'height': h}})
    return (f'<!doctype html>\n<html lang="pl">\n<head>\n<meta charset="utf-8">\n<title>{title}</title>\n'
            f'<script src="./support.js"></script>\n</head>\n<body>\n<x-dc>\n{HELMET}\n{body}\n</x-dc>\n'
            f"<script type=\"text/x-dc\" data-dc-script data-props='{props}'>\n"
            f'class Component extends DCLogic {{\n  renderVals() {{\n    return {{}};\n  }}\n}}\n</script>\n</body>\n</html>\n')


def page(title, role, active, main, h=1000):
    body = (f'<div style="min-height: {h}px; display: flex; flex-wrap: wrap; background: {SURF}; color: {INK}; '
            f'font-family: Inter, system-ui, sans-serif">{sidebar(role, active)}'
            f'<main style="flex: 999 1 560px; min-width: 0; padding: 30px 36px 40px; box-sizing: border-box; display: flex; '
            f'flex-direction: column; gap: 22px">{main}</main></div>')
    return doc(title, body, 1440, h)


def phone(title, top, main, nav_items, nav_active, h=844):
    navh = ''
    for ic, label in nav_items:
        on = label == nav_active
        col = DEEP if on else MUTED
        bub = f'background: {TINT};' if on else ''
        cur = ' aria-current="page"' if on else ''
        navh += (f'<a href="#" {cur} style="flex: 1; display: flex; flex-direction: column; align-items: center; gap: 4px; '
                 f'text-decoration: none; color: {col}; font-size: 12px; font-weight: {600 if on else 500}; padding-top: 8px">'
                 f'<span style="{bub} border-radius: 999px; width: 56px; height: 30px; display: flex; align-items: center; '
                 f'justify-content: center">{icon(ic, 21, col)}</span>{label}</a>')
    nav = (f'<nav aria-label="Nawigacja" style="height: 74px; background: #FFFFFF; border-top: 1px solid {LINE}; display: flex; '
           f'flex: none">{navh}</nav>') if nav_items else ''
    body = (f'<div style="width: 390px; height: {h}px; overflow: hidden; background: {SURF}; color: {INK}; display: flex; '
            f'flex-direction: column; font-family: Inter, system-ui, sans-serif">'
            f'<header style="background: #FFFFFF; border-bottom: 1px solid {LINE}; padding: 16px 18px 14px; flex: none">{top}</header>'
            f'<main style="flex: 1; overflow: hidden; padding: 16px; display: flex; flex-direction: column; gap: 12px">{main}</main>{nav}</div>')
    return doc(title, body, 390, h)


def ph_top(title, sub, back=False, right=''):
    b = (f'<button type="button" aria-label="Wstecz" style="background: none; border: 0; width: 44px; height: 44px; margin-left: -10px; '
         f'color: {INK}; cursor: pointer">{icon("chevl", 22)}</button>') if back else ''
    return (f'<div style="display: flex; align-items: center; gap: 6px">{b}<div style="flex: 1; min-width: 0">'
            f'<div style="font-size: 12.5px; color: {MUTED}">{sub}</div>'
            f'<div style="{HFONT}; font-size: 20px; font-weight: 700; margin-top: 2px">{title}</div></div>{right}</div>')


FILES = {}


def put(name, content):
    FILES[name] = content
    io.open(os.path.join(OUT, name), 'w', encoding='utf-8', newline='\n').write(content)


def row(*cells, gap=16, cols=None, minw=240):
    tmpl = f'repeat({cols}, minmax(0, 1fr))' if cols else f'repeat(auto-fit, minmax({minw}px, 1fr))'
    return f'<div style="display: grid; grid-template-columns: {tmpl}; gap: {gap}px">{"".join(cells)}</div>'


def two(a, b, left='1.55fr', right='1fr'):
    return (f'<div style="display: flex; flex-wrap: wrap; gap: 18px; align-items: flex-start">'
            f'<div style="flex: 1.55 1 520px; min-width: 0; display: flex; flex-direction: column; gap: 18px">{a}</div>'
            f'<div style="flex: 1 1 340px; min-width: 0; display: flex; flex-direction: column; gap: 18px">{b}</div></div>')


def note_line(ic, text, tone='brand'):
    bg, fg = TONES[tone]
    return (f'<div style="display: flex; gap: 12px; align-items: flex-start; background: {bg}; border-radius: 14px; padding: 13px 16px">'
            f'{icon(ic, 20, fg)}<div style="font-size: 14px; line-height: 1.5; color: {INK}">{text}</div></div>')


def progress(done, total, color=DEEP):
    pct = round(100 * done / total)
    return (f'<div style="height: 8px; background: #E3ECEC; border-radius: 999px; overflow: hidden">'
            f'<div style="width: {pct}%; height: 100%; background: {color}; border-radius: 999px"></div></div>')


def sum_row(k, v, bold=False):
    fw = '700' if bold else '500'
    return (f'<div style="display: flex; justify-content: space-between; gap: 12px; font-size: 14px; padding: 6px 0">'
            f'<span style="color: {MUTED}">{k}</span><span style="font-weight: {fw}; font-variant-numeric: tabular-nums">{v}</span></div>')
