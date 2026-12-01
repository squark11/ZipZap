import { Component, effect, inject, input } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { Api, StoreOrderDto } from './api';

interface Row {
  id: string; orderCode: string; customerCode: string; status: string; driverId?: string; driverName?: string;
  version: number; windowStart?: string; windowEnd?: string; bagCount?: number; handedOverAtUtc?: string; pickedUpAtUtc?: string;
}
interface Courier { id: string; name: string; rows: Row[]; }

/**
 * Pracownik sklepu: „Wydanie kurierowi” (makieta P04). Spakowane zamówienia przypisane kurierowi — pracownik zaznacza,
 * co oddał, i potwierdza (POST /delivery/stores/{id}/handover). Odbiór po swojej stronie potwierdza kurier.
 * Widok bez adresów i telefonów klientów (sklep nie potrzebuje ich do wydania).
 */
@Component({
  selector: 'app-handover',
  imports: [CommonModule, FormsModule],
  styles: [`
    :host { display:block; max-width:640px; }
    .bar2 { display:flex; gap:10px; align-items:center; flex-wrap:wrap; margin-bottom:14px; }
    .bar2 input[type=date] { padding:8px 10px; border:1px solid var(--border); border-radius:10px; font:inherit; }
    .card2 { background:#fff; border:1px solid var(--border); border-radius:16px; padding:14px 16px; margin-bottom:14px; }
    .card2 h2 { font-size:15px; margin:0 0 6px; display:flex; align-items:center; gap:8px; flex-wrap:wrap; }
    .who { display:flex; align-items:center; gap:12px; margin-bottom:6px; }
    .who .ic { width:44px; height:44px; border-radius:50%; background:rgba(20,185,186,.14); color:var(--zz-orange-600); display:grid; place-items:center; }
    .cnt { background:#EEF2F8; color:var(--graphite); border-radius:999px; font-size:12px; font-weight:700; padding:2px 9px; }
    .bag { background:rgba(20,185,186,.14); color:var(--zz-orange-600); border-radius:999px; font-size:12px; font-weight:700; padding:3px 10px; white-space:nowrap; }
    .chk { display:flex; align-items:center; gap:12px; min-height:56px; border-top:1px solid var(--border); }
    .chk input { width:22px; height:22px; accent-color:var(--zz-orange); }
    .chk .grow { flex:1; min-width:0; }
    .code { font-family:ui-monospace,monospace; font-weight:700; color:var(--blue); }
    .sub { color:var(--muted); font-size:13px; }
    .full { width:100%; justify-content:center; min-height:46px; margin-top:10px; }
    .note { background:#FFF3EA; color:#C2560A; border-radius:10px; padding:10px 14px; font-size:13px; margin-bottom:14px; }
    .ok { background:#E7F8EE; color:#15803D; border-radius:10px; padding:10px 14px; font-size:13px; margin-bottom:14px; }
    .err { background:#FEECEC; color:#B4232A; border-radius:10px; padding:10px 14px; font-size:13px; margin-bottom:14px; }
    .done { display:flex; justify-content:space-between; gap:10px; padding:9px 0; border-top:1px solid var(--border); font-size:13.5px; }
    .empty { color:var(--muted); font-size:13.5px; }
  `],
  template: `
  <div class="page-head"><h1>Wydania</h1><div class="controls"><button class="btn ghost sm" (click)="load()">Odśwież</button></div></div>
  <div class="bar2">
    <label class="sub" for="hday">Dzień dostawy</label>
    <input type="date" id="hday" [(ngModel)]="day" (ngModelChange)="load()" />
  </div>

  @if (!storeId()) { <div class="card2 empty">Wybierz sklep.</div> }
  @else {
    @if (okMessage) { <div class="ok">{{ okMessage }}</div> }
    @if (message) { <div class="err">{{ message }}</div> }
    @if (inPicking) { <div class="note">{{ inPicking }} {{ inPicking === 1 ? 'zamówienie jest' : 'zamówienia są' }} jeszcze w kompletacji — kurier zabierze je w kolejnym kursie albo poczeka.</div> }

    @for (c of couriers; track c.id) {
      <section class="card2">
        <div class="who">
          <span class="ic"><svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="1" y="3" width="15" height="13" rx="1"/><path d="M16 8h4l3 3v5h-7V8z"/><circle cx="5.5" cy="18.5" r="2.5"/><circle cx="18.5" cy="18.5" r="2.5"/></svg></span>
          <div style="flex:1"><b>{{ c.name }}</b><div class="sub">{{ c.rows.length }} zam. do wydania</div></div>
          <span class="cnt">{{ bagsOf(c) }}</span>
        </div>
        @for (r of c.rows; track r.id) {
          <label class="chk">
            <input type="checkbox" [checked]="sel.has(r.id)" (change)="toggle(r.id)" />
            <span class="grow"><span class="code">#{{ r.orderCode }}</span><div class="sub">{{ r.customerCode }} · {{ win(r) }}</div></span>
            <span class="bag">{{ bagLabel(r.bagCount) }}</span>
          </label>
        }
        <button class="btn primary full" [disabled]="busy || !selectedOf(c).length" (click)="handOver(c)">
          Potwierdź wydanie {{ selectedOf(c).length }} {{ plural(selectedOf(c).length) }}</button>
      </section>
    } @empty {
      @if (!loading) { <div class="card2 empty">Nic nie czeka na wydanie kurierowi w dniu {{ day | date:'dd.MM.yyyy' }}.</div> }
    }

    @if (unassigned.length) {
      <div class="card2"><h2>Spakowane, bez kuriera <span class="cnt">{{ unassigned.length }}</span></h2>
        <div class="sub">Czekają na przydział kuriera (Dostawy w sklepie albo Dowózka.pl).</div></div>
    }
    @if (handed.length) {
      <div class="card2"><h2>Wydane <span class="cnt">{{ handed.length }}</span></h2>
        @for (r of handed; track r.id) {
          <div class="done"><span><span class="code">#{{ r.orderCode }}</span> · {{ r.driverName }}</span>
            <span class="sub">wydano {{ r.handedOverAtUtc | date:'HH:mm' }}@if (r.pickedUpAtUtc) { · kurier odebrał {{ r.pickedUpAtUtc | date:'HH:mm' }} }</span></div>
        }
      </div>
    }
  }
  `,
})
export class HandoverComponent {
  private api = inject(Api);
  storeId = input<string>('');

  day = new Date().toLocaleDateString('sv-SE');
  couriers: Courier[] = [];
  unassigned: Row[] = [];
  handed: Row[] = [];
  sel = new Set<string>();
  inPicking = 0;
  loading = false;
  busy = false;
  message = '';
  okMessage = '';

  constructor() {
    effect(() => { if (this.storeId()) this.load(); });
  }

  load() {
    const id = this.storeId();
    if (!id) return;
    this.loading = true; this.message = '';
    this.api.get<{ deliveries: Row[] }>(`/delivery/stores/${id}/board?date=${this.day}`).subscribe({
      next: b => {
        this.loading = false;
        const rows = b.deliveries;
        const map = new Map<string, Courier>();
        for (const r of rows.filter(x => x.status === 'Assigned' && !x.handedOverAtUtc && x.driverId)) {
          if (!map.has(r.driverId!)) map.set(r.driverId!, { id: r.driverId!, name: r.driverName ?? 'kurier', rows: [] });
          map.get(r.driverId!)!.rows.push(r);
        }
        this.couriers = [...map.values()];
        // Domyślnie zaznaczone wszystko, co czeka — pracownik odznacza to, czego nie oddaje.
        this.sel = new Set(this.couriers.flatMap(c => c.rows.map(r => r.id)));
        this.unassigned = rows.filter(x => x.status === 'AvailableForPickup');
        this.handed = rows.filter(x => !!x.handedOverAtUtc).sort((a, c) => (c.handedOverAtUtc ?? '').localeCompare(a.handedOverAtUtc ?? ''));
      },
      error: e => { this.loading = false; this.message = e?.error?.detail ?? 'Nie udało się wczytać wydań.'; },
    });
    this.api.get<StoreOrderDto[]>(`/ordering/stores/${id}/orders`).subscribe({
      next: list => this.inPicking = list.filter(x => {
        const o = x.order as typeof x.order & { deliveryDate?: string };
        return (o.status === 'Picking' || o.status === 'Confirmed') && (!o.deliveryDate || o.deliveryDate === this.day);
      }).length,
      error: () => this.inPicking = 0,
    });
  }

  toggle(id: string) { this.sel.has(id) ? this.sel.delete(id) : this.sel.add(id); }
  selectedOf(c: Courier) { return c.rows.filter(r => this.sel.has(r.id)); }
  bagsOf(c: Courier) {
    const known = c.rows.filter(r => r.bagCount);
    const n = known.reduce((s, r) => s + (r.bagCount ?? 0), 0);
    return known.length === c.rows.length ? this.bagLabel(n) : `${this.bagLabel(n)} + ?`;
  }
  bagLabel(n?: number) {
    if (!n) return 'torby: ?';
    return n === 1 ? '1 torba' : (n % 10 >= 2 && n % 10 <= 4 && (n % 100 < 12 || n % 100 > 14)) ? `${n} torby` : `${n} toreb`;
  }
  /** „Potwierdź wydanie N …” (dopełniacz). */
  plural(n: number) { return n === 1 ? 'zamówienia' : 'zamówień'; }
  /** „Wydano: N …” (mianownik). */
  ordersNom(n: number) {
    return n === 1 ? 'zamówienie' : (n % 10 >= 2 && n % 10 <= 4 && (n % 100 < 12 || n % 100 > 14)) ? 'zamówienia' : 'zamówień';
  }
  win(r: Row) { return r.windowStart ? `${r.windowStart.substring(0, 5)}–${(r.windowEnd ?? '').substring(0, 5)}` : 'bez terminu'; }

  handOver(c: Courier) {
    const items = this.selectedOf(c).map(r => ({ deliveryId: r.id, expectedVersion: r.version }));
    this.busy = true; this.message = ''; this.okMessage = '';
    this.api.post(`/delivery/stores/${this.storeId()}/handover`, { driverId: c.id, items }).subscribe({
      next: () => { this.busy = false; this.okMessage = `Wydano: ${items.length} ${this.ordersNom(items.length)} — ${c.name}.`; this.load(); },
      error: e => { this.busy = false; this.message = e?.error?.detail ?? 'Nie udało się potwierdzić wydania.'; this.load(); },
    });
  }
}
