import { Component, OnInit, inject } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { forkJoin, of } from 'rxjs';
import { catchError, map } from 'rxjs/operators';
import { Api, StoreDto } from './api';
import { BoardDelivery } from './deliveries';
import { RouteLink, routeLinks } from './maps';

interface BoardDriver { id: string; fullName: string; isPlatformCourier?: boolean; }
interface Board { deliveries: BoardDelivery[]; drivers: BoardDriver[]; }
interface StoreBoard { store: StoreDto; board: Board | null; failed: boolean; }
/** Dostawa z informacją, z którego sklepu kurier ją odbiera. */
interface Stop extends BoardDelivery { storeId: string; storeName: string; storeCity: string; storeAddress?: string; }
interface Courier { id: string; name: string; platform: boolean; stops: Stop[]; }

/**
 * Administrator Dowózka.pl: odbiory zakupów ze wszystkich sklepów jednego dnia. Kurierzy platformy
 * (rola Driver bez sklepu) są oferowani w każdym sklepie — tu widać, co czeka na odbiór i kto co wiezie.
 * Akcje idą przez te same endpointy co tablica sklepu (assign / unassign) — bez wyjątków dla admina.
 */
@Component({
  selector: 'app-pickups',
  imports: [CommonModule, FormsModule],
  styles: [`
    .bar2 { display:flex; gap:10px; align-items:center; flex-wrap:wrap; margin-bottom:14px; }
    .bar2 input[type=date] { padding:8px 10px; border:1px solid var(--border); border-radius:10px; font:inherit; }
    .kpis { display:flex; gap:10px; flex-wrap:wrap; margin-bottom:16px; }
    .kpi { background:#fff; border:1px solid var(--border); border-radius:12px; padding:10px 14px; min-width:140px; }
    .kpi b { display:block; font-size:22px; font-variant-numeric:tabular-nums; }
    .kpi span { color:var(--muted); font-size:12.5px; }
    .kpi.warn b { color:#C2560A; }
    .sec { margin-bottom:18px; }
    .sec h2 { font-size:15px; margin:0; padding:14px 18px; border-bottom:1px solid var(--border); display:flex; gap:10px; align-items:center; flex-wrap:wrap; }
    .sec h2 .grow { flex:1; }
    .store-h { padding:10px 18px; background:#F6F8FB; border-bottom:1px solid var(--border); font-weight:600; font-size:13.5px; }
    .store-h .sub { font-weight:400; }
    .stop { display:grid; grid-template-columns:34px minmax(120px,.9fr) minmax(180px,1.6fr) auto; gap:8px 14px; align-items:center; padding:11px 18px; border-bottom:1px solid var(--border); }
    .stop:last-child { border-bottom:0; }
    .no { width:28px; height:28px; border-radius:50%; background:var(--zz-orange); color:#fff; font-weight:700; display:grid; place-items:center; font-variant-numeric:tabular-nums; }
    .no.off { background:#CBD2DD; }
    .code { font-family:ui-monospace,monospace; font-weight:700; color:var(--blue); }
    .sub { color:var(--muted); font-size:12.5px; }
    .acts { display:flex; gap:6px; flex-wrap:wrap; justify-content:flex-end; align-items:center; }
    .acts select { padding:6px 8px; border:1px solid var(--border); border-radius:8px; font:inherit; font-size:13px; max-width:220px; }
    .tag { font-size:11px; font-weight:700; padding:2px 7px; border-radius:6px; background:rgba(20,185,186,.12); color:var(--zz-orange-600); }
    .tag.store { background:#EEF1F5; color:var(--muted); }
    .maplink { font-weight:600; font-size:13px; color:var(--zz-orange-600); }
    .note { background:#FFF3EA; color:#C2560A; border-radius:10px; padding:10px 14px; font-size:13px; margin-bottom:14px; }
    .err { background:#FEECEC; color:#B4232A; border-radius:10px; padding:10px 14px; font-size:13px; margin-bottom:14px; }
    .badge-test { background:#EAF1FE; color:var(--blue); font-size:11px; font-weight:700; padding:2px 7px; border-radius:6px; }
    .empty { padding:22px 18px; color:var(--muted); }
    @media (max-width: 760px) { .stop { grid-template-columns:34px 1fr; } .stop .acts { grid-column:1 / -1; justify-content:flex-start; } }
  `],
  template: `
  <div class="page-head">
    <h1>Odbiory i trasy</h1>
    <div class="controls"><button class="btn ghost sm" (click)="load()">Odśwież</button></div>
  </div>

  <div class="bar2">
    <label class="sub" for="pday">Dzień dostawy</label>
    <input type="date" id="pday" [(ngModel)]="day" (ngModelChange)="load()" />
    <span class="sub">Zakupy gotowe do odbioru we wszystkich sklepach — przydziel je kurierom Dowózka.pl.</span>
  </div>

  @if (message) { <div class="err">{{ message }}</div> }
  @if (error) { <div class="err">{{ error }} <button class="btn sm" (click)="load()">Spróbuj ponownie</button></div> }
  @else if (loading && !boards) { <div class="card empty">Wczytywanie odbiorów…</div> }
  @else if (boards) {
    @if (failedCount()) { <div class="note">Nie udało się wczytać {{ failedCount() }} sklep(ów) — dane mogą być niepełne.</div> }
    @if (!platformCouriers().length) {
      <div class="note">Brak aktywnych kurierów Dowózka.pl. Zatwierdź dostawcę w „Dostawcy” z opcją „Dowózka.pl — kurier platformy”
        (albo nadaj sobie rolę kuriera w „Użytkownicy”, jeśli sam odbierasz zakupy).</div>
    }

    <div class="kpis">
      <div class="kpi" [class.warn]="waitingCount()"><b>{{ waitingCount() }}</b><span>czeka na odbiór</span></div>
      <div class="kpi"><b>{{ couriers().length }}</b><span>kurierów w trasie</span></div>
      <div class="kpi"><b>{{ inTransitCount() }}</b><span>w drodze do klienta</span></div>
      <div class="kpi"><b>{{ deliveredCount() }}</b><span>dostarczonych</span></div>
    </div>

    <section class="card sec">
      <h2>Do odbioru <span class="sub">({{ waitingCount() }})</span></h2>
      @if (!waitingCount()) { <div class="empty">Nic nie czeka na odbiór w dniu {{ day }}.</div> }
      @for (sb of waitingStores(); track sb.store.id) {
        <div class="store-h">{{ sb.store.name }} <span class="sub">· {{ pickupLine(sb.store) }}</span></div>
        @for (d of waiting(sb); track d.id) {
          <div class="stop">
            <span class="no off">–</span>
            <div><span class="code">#{{ d.orderCode }}</span>
              <div class="sub">okno {{ win(d) }} · {{ d.itemCount }} poz. @if (d.isTestOrder) { <span class="badge-test">testowe</span> }</div></div>
            <div>{{ d.address || '—' }}</div>
            <div class="acts">
              <select [(ngModel)]="pick[d.id]" [attr.aria-label]="'Kurier dla #' + d.orderCode" [disabled]="!sb.board!.drivers.length">
                <option [ngValue]="undefined">— kurier —</option>
                @for (k of sorted(sb.board!.drivers); track k.id) {
                  <option [ngValue]="k.id">{{ k.fullName }}{{ k.isPlatformCourier ? ' (Dowózka.pl)' : ' (kierowca sklepu)' }}</option>
                }
              </select>
              <button class="btn primary sm" [disabled]="!pick[d.id] || busy" (click)="assign(sb.store.id, d)">Przydziel</button>
            </div>
          </div>
        }
      }
    </section>

    @for (c of couriers(); track c.id) {
      <section class="card sec">
        <h2>{{ c.name }} @if (c.platform) { <span class="tag">kurier Dowózka.pl</span> } @else { <span class="tag store">kierowca sklepu</span> }
          <span class="sub">{{ c.stops.length }} dost. · odbiór z {{ pickupCount(c) }} skl.</span>
          <span class="grow"></span>
          @for (l of links(c); track l.url) { <a class="maplink" [href]="l.url" target="_blank" rel="noopener noreferrer">{{ l.label }} ↗</a> }
        </h2>
        @for (d of c.stops; track d.id) {
          <div class="stop">
            <span class="no" [class.off]="d.status === 'InTransit'">{{ d.stopSequence ?? '•' }}</span>
            <div><span class="code">#{{ d.orderCode }}</span> <span class="pill" [attr.data-status]="d.status === 'InTransit' ? 'Shipped' : 'Accepted'">{{ d.status === 'InTransit' ? 'W drodze' : 'Do odbioru' }}</span>
              <div class="sub">okno {{ win(d) }}</div></div>
            <div><span class="sub">odbiór:</span> {{ d.storeName }}, {{ d.storeCity }} <div class="sub">do: {{ d.address || '—' }}</div></div>
            <div class="acts">
              @if (d.status === 'Assigned') { <button class="btn ghost sm" [disabled]="busy" (click)="unassign(d)">Zdejmij</button> }
            </div>
          </div>
        }
      </section>
    }
  }
  `,
})
export class PickupsComponent implements OnInit {
  private api = inject(Api);
  day = new Date().toLocaleDateString('sv-SE');
  boards: StoreBoard[] | null = null;
  loading = false;
  busy = false;
  error = '';
  message = '';
  pick: Record<string, string | undefined> = {};
  private courierCache: Courier[] = [];

  ngOnInit() { this.load(); }

  load() {
    this.loading = true; this.error = '';
    this.api.get<StoreDto[]>('/catalog/admin/store-tree').subscribe({
      next: stores => {
        // Dostawy należą do sklepów / lokalizacji; witryny sieci zwykle nie mają własnych — pusta tablica nie szkodzi.
        const active = stores.filter(s => s.isActive);
        if (!active.length) { this.boards = []; this.loading = false; this.courierCache = []; return; }
        forkJoin(active.map(s => this.api.get<Board>(`/delivery/stores/${s.id}/board?date=${this.day}`).pipe(
          map(b => ({ store: s, board: b, failed: false } as StoreBoard)),
          catchError(() => of({ store: s, board: null, failed: true } as StoreBoard)),
        ))).subscribe(list => {
          this.boards = list; this.loading = false; this.courierCache = this.buildCouriers(list);
        });
      },
      error: e => { this.loading = false; this.boards = null; this.error = e?.error?.detail ?? 'Nie udało się wczytać sklepów.'; },
    });
  }

  // ---------- Widok ----------
  private all(): Stop[] { return this.flatten(this.boards ?? []); }
  private flatten(list: StoreBoard[]): Stop[] {
    return list.flatMap(sb => (sb.board?.deliveries ?? []).map(d => ({
      ...d, storeId: sb.store.id, storeName: sb.store.name, storeCity: sb.store.city, storeAddress: sb.store.address,
    })));
  }
  failedCount() { return (this.boards ?? []).filter(b => b.failed).length; }
  waiting(sb: StoreBoard) { return (sb.board?.deliveries ?? []).filter(d => d.status === 'AvailableForPickup'); }
  waitingStores() { return (this.boards ?? []).filter(sb => this.waiting(sb).length); }
  waitingCount() { return this.all().filter(d => d.status === 'AvailableForPickup').length; }
  inTransitCount() { return this.all().filter(d => d.status === 'InTransit').length; }
  deliveredCount() { return this.all().filter(d => d.status === 'Delivered').length; }
  couriers() { return this.courierCache; }

  platformCouriers() {
    const ids = new Set<string>();
    for (const sb of this.boards ?? []) for (const d of sb.board?.drivers ?? []) if (d.isPlatformCourier) ids.add(d.id);
    return [...ids];
  }

  /** Kurierzy platformy najpierw — to oni odbierają zakupy z wielu sklepów. */
  sorted(ds: BoardDriver[]) {
    return [...ds].sort((a, b) => Number(!!b.isPlatformCourier) - Number(!!a.isPlatformCourier) || a.fullName.localeCompare(b.fullName, 'pl'));
  }

  private buildCouriers(list: StoreBoard[]): Courier[] {
    const platform = new Set<string>();
    for (const sb of list) for (const d of sb.board?.drivers ?? []) if (d.isPlatformCourier) platform.add(d.id);
    const map = new Map<string, Courier>();
    for (const d of this.flatten(list).filter(x => x.status === 'Assigned' || x.status === 'InTransit')) {
      const id = d.driverId!;
      if (!map.has(id)) map.set(id, { id, name: d.driverName ?? 'kurier', platform: platform.has(id), stops: [] });
      map.get(id)!.stops.push(d);
    }
    for (const c of map.values()) c.stops.sort((a, b) => (a.windowStart ?? '').localeCompare(b.windowStart ?? '')
      || a.storeName.localeCompare(b.storeName, 'pl') || (a.stopSequence ?? 999) - (b.stopSequence ?? 999));
    return [...map.values()].sort((a, b) => Number(b.platform) - Number(a.platform) || a.name.localeCompare(b.name, 'pl'));
  }

  pickupCount(c: Courier) { return new Set(c.stops.map(s => s.storeId)).size; }
  pickupLine(s: StoreDto) { return [s.address, s.city].filter(Boolean).join(', '); }

  /** Trasa: najpierw sklepy (odbiory, bez powtórzeń), potem adresy klientów. */
  links(c: Courier): RouteLink[] {
    const pickups = [...new Map(c.stops.filter(s => s.status === 'Assigned')
      .map(s => [s.storeId, [s.storeAddress, s.storeCity].filter(Boolean).join(', ')])).values()];
    return routeLinks([...pickups, ...c.stops.map(s => s.address ?? '')]);
  }

  // ---------- Akcje (te same endpointy co tablica sklepu) ----------
  assign(storeId: string, d: BoardDelivery) {
    this.run(this.api.post(`/delivery/stores/${storeId}/deliveries/${d.id}/assign`, { driverId: this.pick[d.id], expectedVersion: d.version }));
  }

  unassign(d: Stop) {
    this.run(this.api.post(`/delivery/stores/${d.storeId}/deliveries/${d.id}/unassign`, { expectedVersion: d.version }));
  }

  private run(req: import('rxjs').Observable<unknown>) {
    this.busy = true; this.message = '';
    req.subscribe({
      next: () => { this.busy = false; this.pick = {}; this.load(); },
      error: e => { this.busy = false; this.message = e?.error?.detail ?? 'Nie udało się zapisać zmiany.'; this.load(); },
    });
  }

  win(d: BoardDelivery) {
    const hm = (t?: string) => (t ?? '').substring(0, 5);
    return d.windowStart ? `${hm(d.windowStart)}–${hm(d.windowEnd)}` : 'bez terminu';
  }
}
