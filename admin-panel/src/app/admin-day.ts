import { Component, OnInit, inject } from '@angular/core';
import { CommonModule } from '@angular/common';
import { RouterLink } from '@angular/router';
import { forkJoin, of, Observable } from 'rxjs';
import { catchError, map } from 'rxjs/operators';
import { Api, OrderDto, StoreOrderDto, StoreTreeNode, TeamMemberDto, unwrapOrders } from './api';
import { RoundSummary } from './rounds';

interface BoardRow { id: string; status: string; handedOverAtUtc?: string; }
interface StoreData {
  store: StoreTreeNode; orders: OrderDto[]; board: BoardRow[]; rounds: RoundSummary[]; slots: number | null; failed: boolean;
}
interface RoundLine { store: string; text: string; done: number; total: number; }
interface RoundGroup { time: string; state: string; tone: string; lines: RoundLine[]; }
interface Attention { kind: 'order' | 'slots' | 'drivers' | 'events'; title: string; sub: string; order?: OrderDto; link?: string; }

/** Zamówienie bez potwierdzenia dłużej niż tyle minut trafia do „Wymaga uwagi” (wyróżnienie w panelu, nie reguła dla sklepów). */
const WAIT_MINUTES = 15;
/** Sklep bez wolnych terminów dostawy w tylu najbliższych dniach trafia do „Wymaga uwagi”. */
const SLOT_DAYS = 7;

/**
 * Administrator Dowózka.pl: pulpit dnia (makieta A01) — zamówienia, odbiory i dostawy we wszystkich sklepach,
 * rundy zakupowe per lokalizacja, „Wymaga uwagi” i stan systemu. Składany z istniejących odczytów API (bez nowych
 * uprawnień); jedyna akcja na miejscu to „Potwierdź” czekającego zamówienia (to samo przejście co w sklepie).
 */
@Component({
  selector: 'app-admin-day',
  imports: [CommonModule, RouterLink],
  styles: [`
    .kpis { display:grid; grid-template-columns:repeat(4, minmax(0,1fr)); gap:14px; margin-bottom:18px; }
    .kpi { background:#fff; border:1px solid var(--border); border-radius:16px; padding:14px 16px; }
    .kpi b { display:block; font-size:28px; font-variant-numeric:tabular-nums; line-height:1.15; }
    .kpi .l { font-weight:600; font-size:13px; }
    .kpi .s { color:var(--muted); font-size:12.5px; }
    .kpi.warn b { color:#C2560A; }
    .grid { display:grid; grid-template-columns:minmax(0,1.5fr) minmax(0,1fr); gap:18px; align-items:start; }
    .card2 { background:#fff; border:1px solid var(--border); border-radius:16px; padding:16px 18px; margin-bottom:18px; }
    .card2 h2 { font-size:15px; margin:0 0 8px; display:flex; align-items:center; gap:10px; flex-wrap:wrap; }
    .rhead { display:flex; align-items:center; gap:12px; margin-bottom:6px; }
    .rhead .t { font-size:24px; font-weight:700; }
    .tag { font-size:12px; font-weight:700; padding:3px 10px; border-radius:999px; background:#EEF2F8; color:var(--graphite); }
    .tag.info { background:#EAF1FE; color:var(--blue); }
    .tag.brand { background:rgba(20,185,186,.14); color:var(--zz-orange-600); }
    .rl { display:grid; grid-template-columns:150px 1fr 64px; gap:14px; align-items:center; padding:9px 0; border-top:1px solid var(--border); font-size:14px; }
    .rl .n { font-weight:600; }
    .bar { height:7px; background:#EEF2F8; border-radius:999px; overflow:hidden; }
    .bar i { display:block; height:100%; background:var(--zz-orange); }
    .sub { color:var(--muted); font-size:12.5px; }
    .num { text-align:right; font-weight:600; font-variant-numeric:tabular-nums; }
    ul.att { list-style:none; margin:0; padding:0; }
    .att li { display:flex; gap:12px; align-items:center; padding:11px 0; border-top:1px solid var(--border); }
    .att li:first-child { border-top:0; }
    .att .ic { width:30px; height:30px; border-radius:50%; flex:none; display:grid; place-items:center; font-weight:800; font-size:14px; }
    .ic.order { background:#FDECEC; color:#DC2626; } .ic.slots { background:#FFF3EA; color:#C2560A; }
    .ic.drivers { background:#EAF1FE; color:var(--blue); } .ic.events { background:#FDECEC; color:#DC2626; }
    .att .grow { flex:1; min-width:0; }
    .att b { display:block; font-size:14px; }
    .kv { display:flex; justify-content:space-between; gap:12px; padding:8px 0; border-top:1px solid var(--border); font-size:14px; }
    .kv span:first-child { color:var(--muted); }
    .kv span:last-child { font-weight:600; text-align:right; }
    .ok { color:#15803D; } .bad { color:#B4232A; }
    .note { background:#FFF3EA; color:#C2560A; border-radius:10px; padding:10px 14px; font-size:13px; margin-bottom:14px; }
    .empty { color:var(--muted); font-size:13.5px; }
    @media (max-width: 1100px) { .kpis { grid-template-columns:repeat(2, minmax(0,1fr)); } .grid { grid-template-columns:1fr; } }
    @media (max-width: 520px) { .rl { grid-template-columns:1fr 54px; } .rl .bar-cell { grid-column:1 / -1; grid-row:2; } }
  `],
  template: `
  <div class="page-head">
    <div><h1>Pulpit dnia</h1><div class="sub">{{ todayLabel }} · wszystkie sklepy</div></div>
    <div class="controls">
      <button class="btn ghost sm" (click)="load()">Odśwież</button>
      <a class="btn primary sm" routerLink="/pickups">Otwórz odbiory</a>
    </div>
  </div>

  @if (failedCount()) { <div class="note">Nie udało się wczytać danych {{ failedCount() }} sklep(ów) — liczby mogą być niepełne.</div> }
  @if (loading && !data) { <div class="card2 empty">Wczytywanie…</div> }
  @else if (data) {
    <div class="kpis">
      <div class="kpi"><span class="l">Zamówienia dziś</span><b>{{ ordersToday().length }}</b>
        <span class="s">{{ count(ordersToday(), 'Delivered', 'Completed') }} dostarczonych, {{ count(ordersToday(), 'Cancelled') }} anulowanych</span></div>
      <div class="kpi"><span class="l">Do odbioru teraz</span><b>{{ toPickUp() }}</b><span class="s">spakowane, przed odbiorem kuriera</span></div>
      <div class="kpi"><span class="l">W dostawie</span><b>{{ inTransit() }}</b><span class="s">{{ deliveredToday() }} dostarczonych dziś</span></div>
      <div class="kpi" [class.warn]="attention().length"><span class="l">Wymaga uwagi</span><b>{{ attention().length }}</b>
        <span class="s">{{ attention().length ? 'zobacz listę „Wymaga uwagi”' : 'wszystko w porządku' }}</span></div>
    </div>

    <div class="grid">
      <div>
        @if (roundsDayLabel() && roundGroups().length) { <div class="sub" style="margin:0 0 8px">Dziś brak rund z zamówieniami — najbliższe: <b>{{ roundsDayLabel() }}</b></div> }
        @for (g of roundGroups(); track g.time) {
          <section class="card2">
            <div class="rhead"><span class="t">{{ g.time }}</span><span class="tag" [ngClass]="g.tone">{{ g.state }}</span></div>
            @for (l of g.lines; track l.store) {
              <div class="rl"><span class="n">{{ l.store }}</span>
                <div class="bar-cell">@if (l.total) { <div class="bar"><i [style.width.%]="l.done * 100 / l.total"></i></div> }<div class="sub">{{ l.text }}</div></div>
                <span class="num">{{ l.done }}/{{ l.total }}</span></div>
            }
          </section>
        } @empty {
          <section class="card2"><h2>Rundy zakupowe</h2><div class="empty">Dziś żaden sklep nie ma zamówień w rundach.</div></section>
        }
      </div>
      <div>
        <section class="card2">
          <h2>Wymaga uwagi</h2>
          <ul class="att">
            @for (a of attention(); track $index) {
              <li><span class="ic" [ngClass]="a.kind">!</span>
                <div class="grow"><b>{{ a.title }}</b><span class="sub">{{ a.sub }}</span></div>
                @if (a.order) { <button class="btn primary sm" [disabled]="busy" (click)="confirm(a.order)">Potwierdź</button> }
                @else if (a.link) { <a class="btn ghost sm" [routerLink]="a.link">Sprawdź</a> }
              </li>
            } @empty { <li class="empty">Nic nie wymaga uwagi.</li> }
          </ul>
        </section>
        <section class="card2">
          <h2>Stan systemu</h2>
          <div class="kv"><span>Zdarzenia odłożone</span><span [class.bad]="deadLettered">{{ deadLettered ?? '—' }}</span></div>
          <div class="kv"><span>Wysyłka e-maili</span><span>{{ emailLabel }}</span></div>
          <div class="kv"><span>Serwer API</span><span [class.ok]="apiMs != null" [class.bad]="apiMs == null">{{ apiMs != null ? 'działa · ' + apiMs + ' ms' : 'brak odpowiedzi' }}</span></div>
        </section>
      </div>
    </div>
  }
  `,
})
export class AdminDayComponent implements OnInit {
  private api = inject(Api);
  data: StoreData[] | null = null;
  pendingDrivers = 0;
  deadLettered: number | null = null;
  emailLabel = '—';
  apiMs: number | null = null;
  loading = false;
  busy = false;
  private today = new Date().toLocaleDateString('sv-SE');
  todayLabel = new Date().toLocaleDateString('pl-PL', { weekday: 'long', day: 'numeric', month: 'long' });

  ngOnInit() { this.load(); }

  load() {
    this.loading = true;
    this.today = new Date().toLocaleDateString('sv-SE');
    const started = performance.now();
    this.api.get<{ emailChannel?: string; email: boolean }>('/admin/config/status').subscribe({
      next: s => { this.apiMs = Math.round(performance.now() - started); this.emailLabel = this.emailText(s); },
      error: () => { this.apiMs = null; this.emailLabel = '—'; },
    });
    this.api.get<TeamMemberDto[]>('/admin/drivers/pending').subscribe({ next: d => this.pendingDrivers = d.length, error: () => this.pendingDrivers = 0 });
    this.api.get<{ summary: { deadLettered: number } }>('/admin/outbox').subscribe({
      next: o => this.deadLettered = o.summary.deadLettered, error: () => this.deadLettered = null,
    });
    this.api.get<StoreTreeNode[]>('/catalog/admin/store-tree').subscribe({
      next: tree => {
        const active = tree.filter(s => s.isActive);
        if (!active.length) { this.data = []; this.loading = false; return; }
        const parents = new Set(active.map(s => s.parentStoreId).filter(Boolean));
        forkJoin(active.map(s => this.storeData(s, !s.parentStoreId, !parents.has(s.id)))).subscribe(list => {
          this.data = list; this.loading = false;
        });
      },
      error: () => { this.data = []; this.loading = false; },
    });
  }

  /**
   * Dane sklepu. Zamówienia tylko dla sklepów najwyższego poziomu (witryna sieci zwraca też zamówienia lokalizacji —
   * bez podwójnego liczenia); terminy dostaw tylko dla „liści” (lokalizacji i pojedynczych sklepów — tam są terminy).
   */
  private storeData(s: StoreTreeNode, top: boolean, leaf: boolean): Observable<StoreData> {
    const safe = <T>(o: Observable<T>, fb: T) => o.pipe(catchError(() => of(fb)));
    const in7 = new Date(Date.now() + SLOT_DAYS * 86400_000).toLocaleDateString('sv-SE');
    return forkJoin({
      orders: top ? this.api.get<StoreOrderDto[]>(`/ordering/stores/${s.id}/orders`).pipe(map(unwrapOrders), map(o => ({ ok: true, o })),
        catchError(() => of({ ok: false, o: [] as OrderDto[] }))) : of({ ok: true, o: [] as OrderDto[] }),
      board: safe(this.api.get<{ deliveries: BoardRow[] }>(`/delivery/stores/${s.id}/board?date=${this.today}`).pipe(map(b => b.deliveries)), [] as BoardRow[]),
      rounds: safe(this.api.get<RoundSummary[]>(`/ordering/stores/${s.id}/purchasing-rounds?pastDays=0`), [] as RoundSummary[]),
      slots: leaf ? safe(this.api.get<{ date: string }[]>(`/ordering/stores/${s.id}/slots`)
        .pipe(map(list => list.filter(x => x.date <= in7).length)), null as number | null) : of(null),
    }).pipe(map(r => ({ store: s, orders: r.orders.o, board: r.board, rounds: r.rounds, slots: r.slots, failed: !r.orders.ok })));
  }

  // ---------- KPI ----------
  private all<T>(f: (d: StoreData) => T[]): T[] { return (this.data ?? []).flatMap(f); }
  failedCount() { return (this.data ?? []).filter(d => d.failed).length; }
  ordersToday() { return this.all(d => d.orders).filter(o => new Date(o.placedAtUtc).toLocaleDateString('sv-SE') === this.today); }
  count(list: OrderDto[], ...statuses: string[]) { return list.filter(o => statuses.includes(o.status)).length; }
  toPickUp() { return this.all(d => d.board).filter(b => b.status === 'AvailableForPickup' || b.status === 'Assigned').length; }
  inTransit() { return this.all(d => d.board).filter(b => b.status === 'InTransit').length; }
  deliveredToday() { return this.all(d => d.board).filter(b => b.status === 'Delivered').length; }

  // ---------- Rundy ----------
  /** Rundy dnia pogrupowane po godzinie; wiersz = lokalizacja z zamówieniami w rundzie. */
  /** Dzień pokazanych rund: dziś, a gdy dziś nie ma rund z zamówieniami — najbliższy dzień, który je ma. */
  roundsDay(): string {
    const rounds = (this.data ?? []).flatMap(d => d.rounds).filter(r => r.orderCount);
    if (rounds.some(r => r.round.localDate === this.today)) return this.today;
    return rounds.map(r => r.round.localDate).filter(x => x > this.today).sort()[0] ?? this.today;
  }

  roundsDayLabel(): string {
    const d = this.roundsDay();
    return d === this.today ? '' : new Date(d + 'T00:00:00').toLocaleDateString('pl-PL', { weekday: 'long', day: 'numeric', month: 'long' });
  }

  roundGroups(): RoundGroup[] {
    const map2 = new Map<string, RoundGroup>();
    const day = this.roundsDay();
    for (const d of this.data ?? []) {
      for (const r of d.rounds.filter(x => x.round.localDate === day && (x.orderCount || x.id))) {
        const time = r.round.localTime.substring(0, 5);
        if (!map2.has(time)) map2.set(time, { time, state: r.stateLabel, tone: this.tone(r.state), lines: [] });
        const done = r.progress.bought + r.progress.unavailable + r.progress.substituted;
        const text = r.orderCount
          ? `${r.orderCount} zam. · ${r.progress.pending ? r.progress.pending + ' poz. do kupienia' : 'skompletowane'}`
          : 'brak zamówień w tej rundzie';
        map2.get(time)!.lines.push({ store: d.store.name, text, done, total: r.progress.lines });
      }
    }
    return [...map2.values()].sort((a, b) => a.time.localeCompare(b.time));
  }
  private tone(state: string) { return state === 'shopping' || state === 'to_shop' ? 'info' : state === 'accepting' ? 'brand' : ''; }

  // ---------- Wymaga uwagi ----------
  attention(): Attention[] {
    const out: Attention[] = [];
    const now = Date.now();
    for (const d of this.data ?? []) {
      for (const o of d.orders.filter(x => x.status === 'Placed')) {
        const min = Math.floor((now - new Date(o.placedAtUtc).getTime()) / 60000);
        if (min >= WAIT_MINUTES) out.push({ kind: 'order', order: o, title: `Zamówienie #${o.id.substring(0, 8)} czeka ${this.minutes(min)}`,
          sub: `${o.fulfillmentStoreName ?? d.store.name} · nikt go jeszcze nie potwierdził` });
      }
      if (d.slots === 0) out.push({ kind: 'slots', title: 'Brak terminów dostawy', sub: `${d.store.name}: brak wolnych terminów w najbliższych ${SLOT_DAYS} dniach` });
    }
    if (this.pendingDrivers) out.push({ kind: 'drivers', link: '/drivers',
      title: `${this.pendingDrivers} ${this.pendingDrivers === 1 ? 'dostawca czeka' : 'dostawców czeka'} na weryfikację`, sub: 'zgłoszenia z formularza na stronie' });
    if (this.deadLettered) out.push({ kind: 'events', link: '/outbox', title: `${this.deadLettered} odłożonych zdarzeń`, sub: 'wymagają ponowienia w „Zdarzenia”' });
    return out;
  }

  /** Potwierdzenie za sklep = zmiana awaryjna administratora: z powodem, wpis w dzienniku zdarzeń. */
  confirm(o: OrderDto) {
    const reason = prompt(`Potwierdzasz zamówienie #${o.id.substring(0, 8)} za sklep.
` +
      'Podaj powód (min. 10 znaków, bez danych klienta) — trafi do dziennika zdarzeń:');
    if (reason === null) return;
    this.busy = true;
    this.api.post(`/ordering/admin/orders/${o.id}/override`, { action: 'confirm', reason: reason.trim() }).subscribe({
      next: () => { this.busy = false; this.load(); },
      error: e => { this.busy = false; alert(e?.error?.detail ?? 'Nie udało się potwierdzić.'); this.load(); },
    });
  }

  private minutes(m: number) { return m >= 120 ? `${Math.floor(m / 60)} h` : `${m} min`; }
  private emailText(s: { emailChannel?: string; email: boolean }) {
    const c = (s.emailChannel ?? '').toLowerCase();
    if (c === 'none' || c === '') return 'tryb testowy (wiadomości nie są wysyłane)';
    return `działa (${s.emailChannel})`;
  }
}
