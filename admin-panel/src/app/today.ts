import { Component, effect, inject, input } from '@angular/core';
import { CommonModule } from '@angular/common';
import { RouterLink } from '@angular/router';
import { Api, OrderDto, StoreOrderDto, unwrapOrders } from './api';
import { PickLine, RoundDetail, RoundSummary } from './rounds';

interface PackLine { name: string; qty: string; missing: boolean; }
interface BoardRow { id: string; status: string; driverId?: string; handedOverAtUtc?: string; }

/**
 * Pracownik sklepu na telefonie (makiety P01 „Dziś” i P03 „Pakowanie”): bieżąca runda, zamówienia do potwierdzenia,
 * do spakowania (lista pozycji + liczba toreb → „Spakowane — gotowe do odbioru”) i spakowane czekające na kuriera.
 * Wszystkie akcje to istniejące przejścia zamówienia (confirm / start-picking / ready) — bez nowych uprawnień.
 */
@Component({
  selector: 'app-today',
  imports: [CommonModule, RouterLink],
  styles: [`
    :host { display:block; max-width:640px; }
    .card2 { background:#fff; border:1px solid var(--border); border-radius:16px; padding:16px; margin-bottom:14px; }
    .card2 h2 { font-size:15px; margin:0 0 10px; display:flex; align-items:center; gap:8px; }
    .cnt { background:#EEF2F8; color:var(--graphite); border-radius:999px; font-size:12px; font-weight:700; padding:2px 9px; }
    .cnt.hot { background:#FDECEC; color:#DC2626; }
    .cnt.ok { background:rgba(20,185,186,.14); color:var(--zz-orange-600); }
    .big { font-size:22px; font-weight:700; margin:8px 0 6px; }
    .bar { height:8px; background:#EEF2F8; border-radius:999px; overflow:hidden; }
    .bar i { display:block; height:100%; background:var(--zz-orange); border-radius:999px; }
    .sub { color:var(--muted); font-size:13px; }
    .row { display:flex; align-items:center; gap:10px; padding:10px 0; border-top:1px solid var(--border); }
    .row:first-of-type { border-top:0; }
    .row .grow { flex:1; min-width:0; }
    .code { font-family:ui-monospace,monospace; font-weight:700; color:var(--blue); }
    .full { display:flex; width:100%; box-sizing:border-box; justify-content:center; align-items:center; min-height:46px; margin-top:14px; text-decoration:none; }
    .btn.lg { min-height:44px; padding:0 16px; }
    .err { background:#FEECEC; color:#B4232A; border-radius:10px; padding:10px 14px; font-size:13px; margin-bottom:12px; }
    .empty { color:var(--muted); font-size:13.5px; }
    .back { background:none; border:0; color:var(--muted); font-weight:600; padding:0; margin-bottom:10px; cursor:pointer; }
    .chk { display:flex; align-items:center; gap:12px; min-height:48px; border-top:1px solid var(--border); }
    .chk:first-child { border-top:0; }
    .chk input { width:22px; height:22px; accent-color:var(--zz-orange); }
    .chk .n { flex:1; font-size:14.5px; }
    .chk.miss .n { text-decoration:line-through; color:var(--muted); }
    .chk .q { font-size:13px; color:var(--muted); }
    .chk.miss .q { color:#B91C1C; }
    .bags { display:flex; align-items:center; justify-content:space-between; gap:10px; }
    .stepper { display:flex; align-items:center; gap:6px; }
    .stepper button { width:44px; height:44px; border-radius:50%; border:1px solid var(--border); background:#fff; font-size:20px; cursor:pointer; }
    .stepper b { font-size:22px; width:34px; text-align:center; font-variant-numeric:tabular-nums; }
  `],
  template: `
  @if (!storeId()) { <div class="card2 empty">Wybierz sklep.</div> }
  @else if (packing; as o) {
    <!-- P03 Pakowanie -->
    <button class="back" (click)="packing = null">← Dziś</button>
    <div class="card2">
      <h2><span class="code">#{{ code(o) }}</span> <span class="pill" [attr.data-status]="o.status">{{ statusLabel(o.status) }}</span></h2>
      <div class="sub">Klient {{ customerCode(o) }}@if (window(o)) { · {{ window(o) }} } · {{ o.total | number:'1.2-2' }} zł</div>
    </div>
    <div class="card2" style="padding:4px 16px">
      @for (l of packLines(o); track $index) {
        <label class="chk" [class.miss]="l.missing">
          <input type="checkbox" [checked]="l.missing ? false : checked.has($index)" [disabled]="l.missing" (change)="toggle($index)" />
          <span class="n">{{ l.name }}</span><span class="q">{{ l.missing ? 'brak w sklepie' : l.qty }}</span>
        </label>
      }
    </div>
    <div class="card2 bags">
      <div><b>Liczba toreb</b><div class="sub">kurier sprawdzi przy odbiorze</div></div>
      <div class="stepper">
        <button type="button" aria-label="Mniej toreb" [disabled]="bags <= 1" (click)="bags = bags - 1">−</button>
        <b>{{ bags }}</b>
        <button type="button" aria-label="Więcej toreb" [disabled]="bags >= 30" (click)="bags = bags + 1">+</button>
      </div>
    </div>
    @if (message) { <div class="err">{{ message }}</div> }
    <button class="btn primary full" [disabled]="busy || !allPacked(o)" (click)="packed(o)">
      {{ busy ? 'Zapisuję…' : 'Spakowane — gotowe do odbioru' }}</button>
    <p class="sub" style="margin-top:8px">@if (!allPacked(o)) { Zaznacz wszystkie pozycje w torbach. }
      Po oznaczeniu zamówienie trafia do dostaw — przydział kuriera i wydanie w „Wydania”.</p>
  } @else {
    <div class="page-head"><h1>Dziś</h1><div class="controls"><button class="btn ghost sm" (click)="load()">Odśwież</button></div></div>
    @if (error) { <div class="err">{{ error }} <button class="btn sm" (click)="load()">Spróbuj ponownie</button></div> }

    <!-- Bieżąca runda zakupowa -->
    <div class="card2">
      @if (round; as r) {
        <div class="sub">runda {{ hm(r.round.localTime) }} · {{ r.stateLabel }}</div>
        <div class="big">Kompletacja: {{ done(r) }} z {{ r.progress.lines }}</div>
        <div class="bar"><i [style.width.%]="r.progress.lines ? done(r) * 100 / r.progress.lines : 0"></i></div>
        <div class="sub" style="margin-top:6px">{{ r.orderCount }} zam. · {{ r.progress.unavailable }} poz. oznaczonych jako brak</div>
        <a class="btn primary full" routerLink="/rounds" queryParamsHandling="preserve">Kompletuj dalej</a>
      } @else {
        <div class="empty">Brak bieżącej rundy z zamówieniami.</div>
      }
    </div>

    <div class="card2">
      <h2>Do potwierdzenia <span class="cnt" [class.hot]="byStatus('Placed').length">{{ byStatus('Placed').length }}</span></h2>
      @for (o of byStatus('Placed'); track o.id) {
        <div class="row"><div class="grow"><span class="code">#{{ code(o) }}</span><div class="sub">@if (window(o)) { {{ window(o) }} · }{{ o.items.length }} poz. · {{ o.total | number:'1.2-2' }} zł</div></div>
          <button class="btn primary lg" [disabled]="busy" (click)="confirm(o)">Potwierdź</button></div>
      } @empty { <div class="empty">Nic nie czeka na potwierdzenie.</div> }
    </div>

    <div class="card2">
      <h2>Do spakowania <span class="cnt">{{ toPack().length }}</span></h2>
      @for (o of toPack(); track o.id) {
        <div class="row"><div class="grow"><span class="code">#{{ code(o) }}</span> <span class="pill" [attr.data-status]="o.status">{{ statusLabel(o.status) }}</span>
          <div class="sub">@if (window(o)) { {{ window(o) }} · }{{ o.items.length }} poz.</div></div>
          <button class="btn lg" (click)="startPacking(o)">Pakuj</button></div>
      } @empty { <div class="empty">Brak zamówień do spakowania.</div> }
    </div>

    <div class="card2">
      <h2>Spakowane — czekają na kuriera <span class="cnt ok">{{ waitingForCourier() }}</span></h2>
      <div class="sub">Wydanie potwierdzisz w zakładce „Wydania”, gdy kurier odbierze torby.</div>
      <a class="btn full" routerLink="/handover" queryParamsHandling="preserve">Wydaj kurierowi</a>
    </div>
  }
  `,
})
export class TodayComponent {
  private api = inject(Api);
  storeId = input<string>('');

  orders: OrderDto[] = [];
  round: RoundSummary | null = null;
  private roundDetail: RoundDetail | null = null;
  private board: BoardRow[] = [];
  error = '';
  message = '';
  busy = false;
  packing: OrderDto | null = null;
  checked = new Set<number>();
  bags = 1;

  constructor() {
    effect(() => { if (this.storeId()) this.load(); });
  }

  load() {
    const id = this.storeId();
    if (!id) return;
    this.error = '';
    this.api.get<StoreOrderDto[]>(`/ordering/stores/${id}/orders`).subscribe({
      next: o => this.orders = unwrapOrders(o),
      error: e => this.error = e?.error?.detail ?? 'Nie udało się wczytać zamówień.',
    });
    this.api.get<RoundSummary[]>(`/ordering/stores/${id}/purchasing-rounds?pastDays=1`).subscribe({
      next: list => {
        this.round = list.find(r => r.id && (r.state === 'to_shop' || r.state === 'shopping'))
          ?? list.filter(r => r.id && r.orderCount).pop() ?? null;
        this.roundDetail = null;
        if (this.round?.id) this.api.get<RoundDetail>(`/ordering/stores/${id}/purchasing-rounds/${this.round.id}`)
          .subscribe({ next: d => this.roundDetail = d, error: () => this.roundDetail = null });
      },
      error: () => this.round = null,
    });
    const today = new Date().toLocaleDateString('sv-SE');
    this.api.get<{ deliveries: BoardRow[] }>(`/delivery/stores/${id}/board?date=${today}`).subscribe({
      next: b => this.board = b.deliveries, error: () => this.board = [],
    });
  }

  // ---------- Widok ----------
  byStatus(s: string) { return this.orders.filter(o => o.status === s); }
  toPack() { return this.orders.filter(o => o.status === 'Confirmed' || o.status === 'Picking'); }
  waitingForCourier() { return this.board.filter(d => (d.status === 'AvailableForPickup' || d.status === 'Assigned') && !d.handedOverAtUtc).length; }
  done(r: RoundSummary) { return r.progress.bought + r.progress.unavailable + r.progress.substituted; }

  code(o: OrderDto) { return o.id.substring(0, 8); }
  customerCode(o: OrderDto) {
    const c = (o as OrderDto & { customerId?: string }).customerId ?? '';
    return c ? 'K-' + c.replace(/-/g, '').substring(0, 6).toUpperCase() : '—';
  }
  /** Okno dostawy: z zamówienia albo z rundy (lista zamówień sklepu nie zawsze je niesie); brak = nie pokazujemy. */
  window(o: OrderDto) {
    const r = this.roundDetail?.orders.find(x => x.orderId === o.id);
    const x = { ...(o as OrderDto & { deliveryDate?: string; deliveryStartTime?: string; deliveryEndTime?: string }) };
    if (!x.deliveryStartTime && r) { x.deliveryDate = r.deliveryDate; x.deliveryStartTime = r.deliveryStartTime; x.deliveryEndTime = r.deliveryEndTime; }
    if (!x.deliveryStartTime) return '';
    const today = new Date().toLocaleDateString('sv-SE');
    const day = x.deliveryDate === today ? 'dziś' : (x.deliveryDate ?? '').substring(5).split('-').reverse().join('.');
    return `${day} ${this.hm(x.deliveryStartTime)}–${this.hm(x.deliveryEndTime)}`;
  }
  hm(t?: string) { return (t ?? '').substring(0, 5); }
  statusLabel(s: string) {
    return ({ Placed: 'Złożone', Confirmed: 'Potwierdzone', Picking: 'Kompletowane', ReadyForPickup: 'Spakowane' } as Record<string, string>)[s] ?? s;
  }

  // ---------- Pakowanie ----------
  /** Pozycje zamówienia; z kompletacji rundy wiadomo, czego zabrakło (Niedostępne) i czym zastąpiono. */
  packLines(o: OrderDto): PackLine[] {
    const picks = new Map<string, PickLine>();
    for (const l of this.roundDetail?.orders.find(r => r.orderId === o.id)?.items ?? []) picks.set(l.productId, l);
    return o.items.map(i => {
      const p = picks.get(i.productId);
      if (p?.pick.status === 'Unavailable') return { name: i.productName, qty: '', missing: true };
      if (p?.pick.status === 'Substituted')
        return { name: `${p.pick.substituteProductName ?? 'zamiennik'} (zamiast: ${i.productName})`, qty: `${p.pick.substituteQuantity ?? ''} ${p.pick.substituteUnit ?? ''}`.trim(), missing: false };
      return { name: i.productName, qty: `${p?.pick.status === 'Bought' ? p.pick.pickedQuantity : i.quantity} ${p?.unit ?? 'szt'}`, missing: false };
    });
  }

  startPacking(o: OrderDto) { this.packing = o; this.checked = new Set(); this.bags = 1; this.message = ''; }
  toggle(i: number) { this.checked.has(i) ? this.checked.delete(i) : this.checked.add(i); }
  allPacked(o: OrderDto) { return this.packLines(o).every((l, i) => l.missing || this.checked.has(i)); }

  /** Potwierdzone → (Kompletowane) → Spakowane: brakujące przejście „start-picking” robimy po drodze. */
  packed(o: OrderDto) {
    this.busy = true; this.message = '';
    const ready = () => this.api.post(`/ordering/orders/${o.id}/ready`, { bagCount: this.bags }).subscribe({
      next: () => { this.busy = false; this.packing = null; this.load(); },
      error: e => { this.busy = false; this.message = e?.error?.detail ?? 'Nie udało się zapisać.'; },
    });
    if (o.status === 'Picking') { ready(); return; }
    this.api.post(`/ordering/orders/${o.id}/start-picking`, {}).subscribe({
      next: () => ready(),
      error: e => { this.busy = false; this.message = e?.error?.detail ?? 'Nie udało się zapisać.'; },
    });
  }

  confirm(o: OrderDto) {
    this.busy = true; this.error = '';
    this.api.post(`/ordering/orders/${o.id}/confirm`, {}).subscribe({
      next: () => { this.busy = false; this.load(); },
      error: e => { this.busy = false; this.error = e?.error?.detail ?? 'Nie udało się potwierdzić.'; },
    });
  }
}
