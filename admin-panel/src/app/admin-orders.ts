import { Component, OnInit, inject } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { forkJoin, of } from 'rxjs';
import { catchError, map } from 'rxjs/operators';
import { Api, OrderDto, StoreOrderDto, StoreTreeNode, unwrapOrders } from './api';

/** Zamówienie z listy sklepu + dane do widoku administratora. */
type Row = OrderDto & {
  customerId?: string; deliveryDate?: string; deliveryStartTime?: string; deliveryEndTime?: string;
  purchasingRound?: { localTime: string } | null; storeName: string;
};

const STATUS: Record<string, string> = {
  Placed: 'Złożone', Confirmed: 'Potwierdzone', Picking: 'Kompletowane', ReadyForPickup: 'Spakowane',
  InDelivery: 'W dostawie', Delivered: 'Dostarczone', Completed: 'Zakończone', Cancelled: 'Anulowane',
};
/** Awaryjne przejścia dostępne administratorowi (odbiór i dostarczenie prowadzi moduł dostaw). */
const ACTIONS: Record<string, { key: string; label: string }[]> = {
  Placed: [{ key: 'confirm', label: 'Potwierdź' }, { key: 'cancel', label: 'Anuluj' }],
  Confirmed: [{ key: 'start-picking', label: 'Rozpocznij kompletację' }, { key: 'cancel', label: 'Anuluj' }],
  Picking: [{ key: 'ready', label: 'Oznacz jako spakowane' }, { key: 'cancel', label: 'Anuluj' }],
  ReadyForPickup: [{ key: 'cancel', label: 'Anuluj' }],
};

/**
 * Administrator Dowózka.pl: zamówienia wszystkich sklepów i lokalizacji (makieta A04). Lista z filtrami, szczegóły
 * i awaryjna zmiana statusu za sklep — zawsze z powodem (10–300 znaków), który trafia do dziennika zdarzeń.
 */
@Component({
  selector: 'app-admin-orders',
  imports: [CommonModule, FormsModule],
  styles: [`
    .filters { display:flex; flex-wrap:wrap; gap:12px; align-items:flex-end; margin-bottom:16px; }
    .filters label { display:flex; flex-direction:column; gap:5px; font-size:12px; font-weight:600; color:var(--muted); }
    .filters input, .filters select { padding:9px 11px; border:1px solid var(--border); border-radius:10px; font:inherit; font-size:14px; background:#fff; color:var(--text); }
    .filters .q { width:300px; }
    .layout { display:grid; grid-template-columns:minmax(0,1fr) 360px; gap:18px; align-items:start; }
    .tbl { background:#fff; border:1px solid var(--border); border-radius:16px; overflow-x:auto; }
    table { width:100%; border-collapse:collapse; }
    th { text-align:left; font-size:11.5px; letter-spacing:.05em; text-transform:uppercase; color:var(--muted); padding:12px 14px; border-bottom:1px solid var(--border); white-space:nowrap; }
    td { padding:11px 14px; border-bottom:1px solid var(--border); font-size:14px; vertical-align:middle; }
    tr.row { cursor:pointer; }
    tr.row:hover td { background:#F6F8FB; }
    tr.sel td { background:rgba(20,185,186,.08); }
    .code { font-family:ui-monospace,monospace; font-weight:700; color:var(--blue); }
    .sub { color:var(--muted); font-size:12.5px; }
    .num { text-align:right; font-variant-numeric:tabular-nums; white-space:nowrap; }
    .test { background:#EEF2F8; color:var(--graphite); font-size:11.5px; font-weight:700; padding:2px 8px; border-radius:999px; }
    .detail { background:#fff; border:1px solid var(--border); border-radius:16px; padding:18px 20px; position:sticky; top:84px; }
    .detail h3 { font-size:14px; margin:18px 0 8px; }
    .kv { display:flex; justify-content:space-between; gap:12px; padding:8px 0; border-top:1px solid var(--border); font-size:14px; }
    .kv span:first-child { color:var(--muted); }
    .kv span:last-child { text-align:right; font-weight:600; }
    .kv.total span:last-child { font-size:16px; }
    .wait { background:#FDECEC; color:#B4232A; border-radius:10px; padding:9px 12px; font-size:13px; margin-top:12px; }
    .acts { display:flex; flex-wrap:wrap; gap:8px; }
    .acts .on { border-color:#DC2626; color:#B4232A; background:#FDECEC; }
    textarea { width:100%; box-sizing:border-box; border:1px solid var(--border); border-radius:10px; padding:9px 11px; font:inherit; font-size:14px; min-height:70px; margin-top:8px; }
    .err { background:#FEECEC; color:#B4232A; border-radius:10px; padding:9px 12px; font-size:13px; margin-top:10px; }
    .ok { background:#E7F8EE; color:#15803D; border-radius:10px; padding:9px 12px; font-size:13px; margin-top:10px; }
    .hist { list-style:none; margin:0; padding:0; font-size:13px; }
    .hist li { display:flex; justify-content:space-between; gap:10px; padding:5px 0; color:var(--muted); }
    .empty { color:var(--muted); padding:22px 16px; }
    @media (max-width: 1180px) { .layout { grid-template-columns:1fr; } .detail { position:static; } }
  `],
  template: `
  <div class="page-head">
    <div><h1>Zamówienia</h1><div class="sub">Wszystkie sklepy i lokalizacje</div></div>
    <div class="controls"><button class="btn ghost sm" (click)="load()">Odśwież</button></div>
  </div>

  <div class="filters">
    <label for="aq">Szukaj<input id="aq" class="q" [(ngModel)]="q" placeholder="numer zamówienia lub kod klienta" /></label>
    <label for="as">Sklep<select id="as" [(ngModel)]="store"><option value="">Wszystkie sklepy</option>
      @for (s of storeNames(); track s) { <option [value]="s">{{ s }}</option> }</select></label>
    <label for="al">Lokalizacja<select id="al" [(ngModel)]="location"><option value="">Wszystkie</option>
      @for (l of locations(); track l) { <option [value]="l">{{ l }}</option> }</select></label>
    <label for="ast">Status<select id="ast" [(ngModel)]="status"><option value="">Wszystkie</option>
      @for (k of statusKeys; track k) { <option [value]="k">{{ label(k) }}</option> }</select></label>
    <label for="ad">Dzień dostawy<input id="ad" type="date" [(ngModel)]="day" /></label>
    @if (q || store || location || status || day) { <button class="btn ghost sm" (click)="q = ''; store = ''; location = ''; status = ''; day = ''">Wyczyść</button> }
  </div>

  @if (failed) { <div class="err" style="margin:0 0 12px">Nie udało się wczytać zamówień {{ failed }} sklep(ów) — lista może być niepełna.</div> }
  <div class="layout">
    <div class="tbl">
      @if (loading && !rows) { <div class="empty">Wczytywanie…</div> }
      @else {
        <table>
          <thead><tr><th>Numer</th><th>Klient</th><th>Sklep</th><th>Runda · okno</th><th class="num">Kwota</th><th>Płatność</th><th>Status</th></tr></thead>
          <tbody>
            @for (o of shown(); track o.id) {
              <tr class="row" [class.sel]="selected?.id === o.id" (click)="select(o)">
                <td><span class="code">#{{ code(o) }}</span><div class="sub">{{ o.placedAtUtc | date:'dd.MM HH:mm' }}</div></td>
                <td>{{ customer(o) }}</td>
                <td><b>{{ o.storeName }}</b>@if (o.fulfillmentStoreName && o.fulfillmentStoreName !== o.storeName) { <div class="sub">{{ o.fulfillmentStoreName }}</div> }</td>
                <td>{{ slot(o) }}</td>
                <td class="num">{{ o.total | number:'1.2-2' }} zł</td>
                <td>@if (o.paymentMode === 'test') { <span class="test">Testowe</span> } @else { <span class="sub">online</span> }</td>
                <td><span class="pill" [attr.data-status]="o.status">{{ label(o.status) }}</span></td>
              </tr>
            } @empty { <tr><td colspan="7" class="empty">Brak zamówień dla wybranych filtrów.</td></tr> }
          </tbody>
        </table>
        @if (filtered().length > limit) { <div class="empty">Pokazano {{ limit }} z {{ filtered().length }} — zawęź filtry.</div> }
      }
    </div>

    <aside class="detail">
      @if (selected; as o) {
        <div style="display:flex;justify-content:space-between;gap:10px;align-items:flex-start">
          <div><span class="code" style="font-size:16px">#{{ code(o) }}</span>
            <div class="sub">{{ o.storeName }}@if (o.fulfillmentStoreName && o.fulfillmentStoreName !== o.storeName) { · lokalizacja {{ o.fulfillmentStoreName }} }</div></div>
          <span class="pill" [attr.data-status]="o.status">{{ label(o.status) }}</span>
        </div>
        <div style="margin-top:12px">
          <div class="kv"><span>Klient</span><span>{{ customer(o) }}</span></div>
          <div class="kv"><span>Termin</span><span>{{ slotLong(o) }}</span></div>
          <div class="kv"><span>Kod pocztowy</span><span>{{ postal(o) }}</span></div>
          <div class="kv"><span>Produkty</span><span>{{ o.items.length }} poz. · {{ o.subtotal | number:'1.2-2' }} zł</span></div>
          <div class="kv"><span>Dostawa</span><span>{{ o.deliveryFee | number:'1.2-2' }} zł</span></div>
          <div class="kv total"><span>Razem</span><span>{{ o.total | number:'1.2-2' }} zł</span></div>
          <div class="kv"><span>Płatność</span><span>{{ o.paymentMode === 'test' ? 'zamówienie testowe (W1)' : 'online' }}</span></div>
        </div>
        @if (o.status === 'Placed') { <div class="wait">Czeka na potwierdzenie sklepu od {{ waited(o) }}.</div> }

        @if (actions(o).length) {
          <h3>Zmiana awaryjna (za sklep)</h3>
          <div class="acts">
            @for (a of actions(o); track a.key) { <button class="btn sm" [class.on]="action === a.key" (click)="action = a.key; okMsg = ''; errMsg = ''">{{ a.label }}</button> }
          </div>
          @if (action) {
            <label class="sub" for="areason" style="display:block;margin-top:10px">Powód (10–300 znaków, bez danych klienta) — trafi do dziennika zdarzeń</label>
            <textarea id="areason" [(ngModel)]="reason" maxlength="300" placeholder="np. sklep potwierdził telefonicznie"></textarea>
            <button class="btn danger" style="margin-top:8px;width:100%;justify-content:center" [disabled]="busy || reason.trim().length < 10" (click)="override(o)">
              {{ busy ? 'Zapisuję…' : 'Zapisz zmianę awaryjną' }}</button>
          }
        }
        @if (errMsg) { <div class="err">{{ errMsg }}</div> }
        @if (okMsg) { <div class="ok">{{ okMsg }}</div> }

        <h3>Historia statusu</h3>
        <ul class="hist">@for (h of o.history; track $index) { <li><span>{{ label(h.toStatus) }}</span><span>{{ h.changedAtUtc | date:'dd.MM HH:mm' }}</span></li> }</ul>
      } @else {
        <div class="sub">Wybierz zamówienie z listy, aby zobaczyć szczegóły i działania administratora.</div>
      }
    </aside>
  </div>
  `,
})
export class AdminOrdersComponent implements OnInit {
  private api = inject(Api);
  rows: Row[] | null = null;
  loading = false;
  failed = 0;
  selected: Row | null = null;
  q = ''; store = ''; location = ''; status = ''; day = '';
  action = ''; reason = ''; busy = false; okMsg = ''; errMsg = '';
  readonly limit = 200;
  readonly statusKeys = Object.keys(STATUS);

  ngOnInit() { this.load(); }

  /** Zamówienia z sklepów najwyższego poziomu: witryna sieci zwraca też zamówienia swoich lokalizacji. */
  load() {
    this.loading = true;
    this.api.get<StoreTreeNode[]>('/catalog/admin/store-tree').subscribe({
      next: tree => {
        const top = tree.filter(s => !s.parentStoreId);
        if (!top.length) { this.rows = []; this.loading = false; return; }
        forkJoin(top.map(s => this.api.get<StoreOrderDto[]>(`/ordering/stores/${s.id}/orders`).pipe(
          map(list => ({ ok: true, rows: unwrapOrders(list).map(o => ({ ...o, storeName: s.name } as Row)) })),
          catchError(() => of({ ok: false, rows: [] as Row[] }))))).subscribe(res => {
          this.failed = res.filter(r => !r.ok).length;
          this.rows = res.flatMap(r => r.rows).sort((a, b) => b.placedAtUtc.localeCompare(a.placedAtUtc));
          this.loading = false;
          if (this.selected) this.selected = this.rows.find(r => r.id === this.selected!.id) ?? null;
        });
      },
      error: () => { this.rows = []; this.loading = false; },
    });
  }

  // ---------- Filtry ----------
  storeNames() { return [...new Set((this.rows ?? []).map(r => r.storeName))].sort((a, b) => a.localeCompare(b, 'pl')); }
  locations() {
    return [...new Set((this.rows ?? []).filter(r => !this.store || r.storeName === this.store)
      .map(r => r.fulfillmentStoreName).filter((x): x is string => !!x))].sort((a, b) => a.localeCompare(b, 'pl'));
  }
  filtered(): Row[] {
    const q = this.q.trim().toLowerCase().replace(/^#/, '');
    return (this.rows ?? []).filter(o =>
      (!this.store || o.storeName === this.store) &&
      (!this.location || o.fulfillmentStoreName === this.location) &&
      (!this.status || o.status === this.status) &&
      (!this.day || o.deliveryDate === this.day) &&
      (!q || this.code(o).toLowerCase().includes(q) || this.customer(o).toLowerCase().includes(q)));
  }
  shown() { return this.filtered().slice(0, this.limit); }

  select(o: Row) { this.selected = o; this.action = ''; this.reason = ''; this.okMsg = ''; this.errMsg = ''; }

  // ---------- Akcje ----------
  actions(o: Row) { return ACTIONS[o.status] ?? []; }

  override(o: Row) {
    this.busy = true; this.errMsg = ''; this.okMsg = '';
    const label = this.actions(o).find(a => a.key === this.action)?.label ?? this.action;
    this.api.post(`/ordering/admin/orders/${o.id}/override`, { action: this.action, reason: this.reason.trim() }).subscribe({
      next: () => { this.busy = false; this.okMsg = `Zapisano: ${label}. Wpis jest w dzienniku zdarzeń.`; this.action = ''; this.reason = ''; this.load(); },
      error: e => { this.busy = false; this.errMsg = e?.error?.detail ?? 'Nie udało się zapisać zmiany.'; },
    });
  }

  // ---------- Format ----------
  label(s: string) { return STATUS[s] ?? s; }
  code(o: Row) { return o.id.substring(0, 8); }
  customer(o: Row) { return o.customerId ? 'K-' + o.customerId.replace(/-/g, '').substring(0, 6).toUpperCase() : '—'; }
  postal(o: Row) { return o.deliveryAddress?.match(/\b\d{2}-\d{3}\b/)?.[0] ?? '—'; }
  private hm(t?: string) { return (t ?? '').substring(0, 5); }
  slot(o: Row) {
    if (!o.deliveryStartTime) return '—';
    const r = o.purchasingRound ? this.hm(o.purchasingRound.localTime) + ' · ' : '';
    return `${r}${this.hm(o.deliveryStartTime)}–${this.hm(o.deliveryEndTime)}`;
  }
  slotLong(o: Row) {
    if (!o.deliveryDate) return '—';
    const d = new Date(o.deliveryDate + 'T00:00:00').toLocaleDateString('pl-PL', { weekday: 'short', day: '2-digit', month: '2-digit' });
    const r = o.purchasingRound ? ` · runda ${this.hm(o.purchasingRound.localTime)}` : '';
    return `${d} ${this.hm(o.deliveryStartTime)}–${this.hm(o.deliveryEndTime)}${r}`;
  }
  waited(o: Row) {
    const m = Math.max(0, Math.floor((Date.now() - new Date(o.placedAtUtc).getTime()) / 60000));
    return m >= 120 ? `${Math.floor(m / 60)} h` : `${m} min`;
  }
}
