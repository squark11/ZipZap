import { Component, effect, inject, input } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { RouterLink } from '@angular/router';
import { forkJoin, of, Observable } from 'rxjs';
import { catchError, map } from 'rxjs/operators';
import { Api, StoreDto, StoreTreeNode, TeamMemberDto } from './api';

interface Zone { id: string; name: string; deliveryFee: number; isActive: boolean; postalCodes?: string[] | null; }
interface Loc { node: StoreTreeNode; zones: Zone[]; }
interface AuditRow { action: string; entityType: string; entityId?: string; storeId?: string; createdAtUtc: string; }
interface Member extends TeamMemberDto { where: string; }

const ROLE: Record<string, string> = { StoreAdmin: 'Administrator sklepu', StoreEmployee: 'Pracownik sklepu', Driver: 'Kierowca sklepu' };
const AUDIT: Record<string, string> = {
  'store.updated': 'zmiana danych sklepu', 'store.team.member_added': 'dodano osobę do zespołu',
  'store.team.member_removed': 'usunięto osobę z zespołu', 'delivery.assigned': 'przydzielono dostawę',
  'delivery.unassigned': 'zdjęto przydział dostawy', 'delivery.handed_over': 'wydano zakupy kurierowi',
  'delivery.route_reordered': 'zmieniono kolejność trasy', 'order.admin_override': 'zmiana awaryjna zamówienia (administrator)',
  'round.item.picked': 'kompletacja pozycji', 'user.created': 'utworzono konto', 'store.created': 'utworzono sklep', 'order.consent.accepted': 'klient zaakceptował regulamin',
};

/**
 * Administrator Dowózka.pl: sieć sklepów (makieta A06) — witryna dla klienta i jej lokalizacje: kody pocztowe stref,
 * priorytet wyboru, widoczność, opłata za dostawę; zasady wyboru lokalizacji, plan rozliczeń, zespół i historia zmian.
 * Zmiany to istniejące operacje katalogu (PATCH sklepu, nowa lokalizacja) — nic nie jest kasowane.
 */
@Component({
  selector: 'app-chain',
  imports: [CommonModule, FormsModule, RouterLink],
  styles: [`
    .eyebrow { font-size:12px; font-weight:700; letter-spacing:.08em; text-transform:uppercase; color:var(--muted); }
    .grid { display:grid; grid-template-columns:minmax(0,1fr) 340px; gap:18px; align-items:start; }
    .grid2 { display:grid; grid-template-columns:minmax(0,1fr) minmax(0,1fr); gap:18px; align-items:start; margin-top:18px; }
    .card2 { background:#fff; border:1px solid var(--border); border-radius:16px; padding:16px 18px; margin-bottom:18px; }
    .card2 h2 { font-size:15px; margin:0 0 10px; display:flex; align-items:center; gap:10px; }
    .tbl { background:#fff; border:1px solid var(--border); border-radius:16px; overflow-x:auto; }
    table { width:100%; border-collapse:collapse; }
    th { text-align:left; font-size:11.5px; letter-spacing:.05em; text-transform:uppercase; color:var(--muted); padding:12px 14px; border-bottom:1px solid var(--border); white-space:nowrap; }
    td { padding:12px 14px; border-bottom:1px solid var(--border); font-size:14px; vertical-align:middle; }
    .sub { color:var(--muted); font-size:12.5px; }
    .chip { display:inline-block; background:rgba(20,185,186,.12); color:var(--zz-orange-600); font-size:12px; font-weight:700; padding:2px 8px; border-radius:999px; margin:2px 4px 2px 0; }
    .vis { font-size:12px; font-weight:700; color:#15803D; } .vis.off { color:#B4232A; }
    .acts { display:flex; gap:6px; flex-wrap:wrap; justify-content:flex-end; }
    .kv { display:flex; justify-content:space-between; gap:12px; padding:8px 0; border-top:1px solid var(--border); font-size:14px; }
    .kv span:first-child { color:var(--muted); } .kv span:last-child { font-weight:600; text-align:right; }
    ol.rules { margin:0; padding-left:20px; font-size:14px; line-height:1.7; }
    .form { display:flex; gap:10px; flex-wrap:wrap; align-items:flex-end; margin-bottom:14px; }
    .form label { display:flex; flex-direction:column; gap:5px; font-size:12px; font-weight:600; color:var(--muted); }
    .form input { padding:9px 11px; border:1px solid var(--border); border-radius:10px; font:inherit; font-size:14px; }
    .row { display:flex; justify-content:space-between; gap:10px; padding:8px 0; border-top:1px solid var(--border); font-size:14px; }
    .row:first-of-type { border-top:0; }
    .err { background:#FEECEC; color:#B4232A; border-radius:10px; padding:10px 14px; font-size:13px; margin-bottom:14px; }
    .empty { color:var(--muted); font-size:13.5px; }
    @media (max-width: 1100px) { .grid, .grid2 { grid-template-columns:1fr; } }
  `],
  template: `
  <a class="sub" routerLink="/stores">← Sklepy</a>
  @if (error) { <div class="err" style="margin-top:10px">{{ error }}</div> }
  @if (front; as f) {
    <div class="page-head" style="margin-top:6px">
      <div><div class="eyebrow">Sklepy i sieci</div><h1>{{ f.name }}</h1>
        <div class="sub">Sieć · {{ locs.length }} {{ pl(locs.length, 'lokalizacja', 'lokalizacje', 'lokalizacji') }} · <span class="vis" [class.off]="!f.isActive">{{ f.isActive ? 'widoczna dla klientów' : 'ukryta przed klientami' }}</span></div></div>
      <div class="controls">
        <button class="btn ghost sm" [disabled]="busy" (click)="toggle(f, 'sieć')">{{ f.isActive ? 'Ukryj sieć' : 'Pokaż sieć' }}</button>
        <button class="btn primary sm" (click)="adding = !adding">{{ adding ? 'Anuluj' : 'Dodaj lokalizację' }}</button>
      </div>
    </div>

    @if (adding) {
      <div class="card2"><div class="form">
        <label for="ln">Nazwa<input id="ln" [(ngModel)]="nl.name" placeholder="np. {{ f.name }} — Spytkowice" /></label>
        <label for="lc">Miejscowość<input id="lc" [(ngModel)]="nl.city" /></label>
        <label for="la">Adres<input id="la" [(ngModel)]="nl.address" /></label>
        <button class="btn primary" [disabled]="busy || !nl.name.trim() || !nl.city.trim()" (click)="addLocation(f)">Utwórz lokalizację</button>
      </div><div class="sub">Lokalizacja korzysta z oferty witryny. Strefy i terminy dostaw ustawia administrator sklepu.</div></div>
    }

    <div class="grid">
      <div class="tbl">
        <table>
          <thead><tr><th>Lokalizacja</th><th>Kody pocztowe</th><th>Priorytet</th><th>Dla klientów</th><th>Dostawa</th><th></th></tr></thead>
          <tbody>
            @for (l of locs; track l.node.id) {
              <tr>
                <td><b>{{ l.node.name }}</b><div class="sub">{{ place(l.node) }}</div></td>
                <td>@for (c of codes(l); track c) { <span class="chip">{{ c }}</span> } @empty { <span class="sub">{{ l.zones.length ? 'cała okolica' : 'brak stref' }}</span> }</td>
                <td>{{ l.node.fulfillmentPriority }}</td>
                <td><span class="vis" [class.off]="!l.node.isActive">{{ l.node.isActive ? 'widoczna' : 'ukryta' }}</span></td>
                <td>{{ fee(l) }}</td>
                <td><div class="acts">
                  <button class="btn ghost sm" [disabled]="busy" (click)="priority(l.node)">Priorytet</button>
                  <button class="btn ghost sm" [disabled]="busy" (click)="toggle(l.node, 'lokalizację')">{{ l.node.isActive ? 'Ukryj' : 'Pokaż' }}</button>
                </div></td>
              </tr>
            } @empty { <tr><td colspan="6" class="empty">Sieć nie ma jeszcze lokalizacji — dodaj pierwszą.</td></tr> }
          </tbody>
        </table>
      </div>
      <div>
        <div class="card2"><h2>Witryna dla klienta</h2>
          <div class="kv"><span>Nazwa w aplikacji</span><span>{{ f.name }}</span></div>
          <div class="kv"><span>Adres oferty</span><span>/s/{{ f.slug }}</span></div>
          <div class="kv"><span>Wspólna oferta</span><span>{{ products ?? '—' }} {{ products === null ? '' : pl(products, 'produkt', 'produkty', 'produktów') }}</span></div>
        </div>
        <div class="card2"><h2>Jak wybieramy lokalizację</h2>
          <ol class="rules"><li>ta, która obsługuje kod pocztowy klienta,</li><li>gdy kilka — najbliższa klientowi,</li><li>w pozostałych — według priorytetu z tabeli.</li></ol>
        </div>
        <div class="card2"><h2>Plan rozliczeń</h2>
          <div class="kv"><span>Plan</span><span>{{ planLabel }}</span></div>
        </div>
      </div>
    </div>

    <div class="grid2">
      <div class="card2"><h2>Zespół</h2>
        @for (m of team; track m.id + m.where + m.role) {
          <div class="row"><span><b>{{ m.fullName }}</b><div class="sub">{{ m.email }}</div></span><span class="sub" style="text-align:right">{{ role(m.role) }}<br>{{ m.where }}</span></div>
        } @empty { <div class="empty">Brak osób w zespole.</div> }
      </div>
      <div class="card2"><h2>Historia zmian</h2>
        @for (a of audit; track $index) {
          <div class="row"><span>{{ auditLabel(a.action) }}<div class="sub">{{ storeName(a.storeId) }}</div></span><span class="sub">{{ a.createdAtUtc | date:'dd.MM HH:mm' }}</span></div>
        } @empty { <div class="empty">Brak wpisów.</div> }
      </div>
    </div>
  } @else if (!error) { <div class="card2 empty" style="margin-top:10px">Wczytywanie sieci…</div> }
  `,
})
export class ChainComponent {
  private api = inject(Api);
  chain = input<string>('');

  front: StoreTreeNode | null = null;
  locs: Loc[] = [];
  team: Member[] = [];
  audit: AuditRow[] = [];
  products: number | null = null;
  planLabel = '—';
  error = '';
  busy = false;
  adding = false;
  nl = { name: '', city: '', address: '' };
  private frontDto: StoreDto | null = null;

  constructor() {
    effect(() => { if (this.chain()) this.load(); });
  }

  load() {
    const id = this.chain();
    this.error = '';
    const safe = <T>(o: Observable<T>, fb: T) => o.pipe(catchError(() => of(fb)));
    this.api.get<StoreTreeNode[]>('/catalog/admin/store-tree').subscribe({
      next: tree => {
        const f = tree.find(s => s.id === id) ?? null;
        if (!f) { this.error = 'Nie znaleziono sieci.'; return; }
        this.front = f;
        const children = tree.filter(s => s.parentStoreId === id)
          .sort((a, b) => a.fulfillmentPriority - b.fulfillmentPriority || a.name.localeCompare(b.name, 'pl'));
        const all = [f, ...children];
        forkJoin({
          zones: children.length ? forkJoin(children.map(c => safe(this.api.get<Zone[]>(`/ordering/stores/${c.id}/zones`), [] as Zone[]))) : of([] as Zone[][]),
          team: forkJoin(all.map(s => safe(this.api.get<TeamMemberDto[]>(`/stores/${s.id}/team`), [] as TeamMemberDto[])
            .pipe(map(list => list.map(m => ({ ...m, where: s.id === id ? 'cała sieć' : s.name }) as Member))))),
          audit: forkJoin(all.map(s => safe(this.api.get<AuditRow[]>(`/audit?storeId=${s.id}&take=20`), [] as AuditRow[]))),
        }).subscribe(r => {
          this.locs = children.map((c, i) => ({ node: c, zones: r.zones[i] ?? [] }));
          this.team = r.team.flat();
          this.audit = r.audit.flat().sort((a, b) => b.createdAtUtc.localeCompare(a.createdAtUtc)).slice(0, 20);
        });
        this.tree = tree;
      },
      error: e => this.error = e?.error?.detail ?? 'Nie udało się wczytać sieci.',
    });
    this.api.getPublic<unknown[]>(`/catalog/stores/${id}/products`).subscribe({ next: p => this.products = p.length, error: () => this.products = null });
    this.api.get<{ plan: string }>(`/payments/stores/${id}/billing`).subscribe({
      next: b => this.planLabel = b.plan === 'B' ? 'B — prowizja od zamówień' : 'A — opłata za dostawę Dowózka.pl',
      error: () => this.planLabel = '—',
    });
    this.api.getPublic<StoreDto[]>('/catalog/stores?onlyActive=false').subscribe({
      next: list => this.frontDto = list.find(s => s.id === id) ?? null, error: () => this.frontDto = null,
    });
  }
  private tree: StoreTreeNode[] = [];

  // ---------- Widok ----------
  codes(l: Loc) { return [...new Set(l.zones.filter(z => z.isActive).flatMap(z => z.postalCodes ?? []))]; }
  fee(l: Loc) {
    const fees = [...new Set(l.zones.filter(z => z.isActive).map(z => z.deliveryFee))].sort((a, b) => a - b);
    if (!fees.length) return '—';
    const f = (n: number) => n.toLocaleString('pl-PL', { minimumFractionDigits: 2, maximumFractionDigits: 2 }) + ' zł';
    return fees.length === 1 ? f(fees[0]) : `${f(fees[0])}–${f(fees[fees.length - 1])}`;
  }
  pl(n: number, one: string, few: string, many: string) {
    return n === 1 ? one : (n % 10 >= 2 && n % 10 <= 4 && (n % 100 < 12 || n % 100 > 14)) ? few : many;
  }
  place(n: StoreTreeNode) { return [n.address, n.city].filter(Boolean).join(', '); }
  role(r: string) { return ROLE[r] ?? r; }
  auditLabel(a: string) { return AUDIT[a] ?? a; }
  storeName(id?: string) { return this.tree.find(s => s.id === id)?.name ?? ''; }

  // ---------- Akcje (istniejące operacje katalogu) ----------
  toggle(s: StoreTreeNode, what: string) {
    const q = s.isActive
      ? `Ukryć ${what} „${s.name}” przed klientami? Dane i zamówienia zostają — można przywrócić jednym kliknięciem.`
      : `Pokazać ${what} „${s.name}” klientom?`;
    if (!confirm(q)) return;
    this.patch(s.id, { isActive: !s.isActive });
  }

  priority(s: StoreTreeNode) {
    const v = prompt(`Priorytet lokalizacji „${s.name}” (mniejsza liczba = wybierana wcześniej, gdy kod pocztowy i odległość nie rozstrzygają):`,
      String(s.fulfillmentPriority));
    if (v === null) return;
    const n = Number(v);
    if (!Number.isInteger(n) || n < 0 || n > 1000) { alert('Podaj liczbę całkowitą 0–1000.'); return; }
    this.patch(s.id, { fulfillmentPriority: n });
  }

  addLocation(f: StoreTreeNode) {
    this.busy = true; this.error = '';
    this.api.post('/catalog/stores', {
      name: this.nl.name.trim(), city: this.nl.city.trim(), address: this.nl.address.trim() || null, parentStoreId: f.id,
      commissionRate: this.frontDto?.commissionRate ?? 0, minimumOrderValue: this.frontDto?.minimumOrderValue ?? 0,
    }).subscribe({
      next: () => { this.busy = false; this.adding = false; this.nl = { name: '', city: '', address: '' }; this.load(); },
      error: e => { this.busy = false; this.error = e?.error?.detail ?? 'Nie udało się utworzyć lokalizacji.'; },
    });
  }

  private patch(id: string, body: Record<string, unknown>) {
    this.busy = true; this.error = '';
    this.api.patch(`/catalog/stores/${id}`, body).subscribe({
      next: () => { this.busy = false; this.load(); },
      error: e => { this.busy = false; this.error = e?.error?.detail ?? 'Nie udało się zapisać zmiany.'; },
    });
  }
}
