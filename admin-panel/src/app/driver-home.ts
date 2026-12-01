import { Component, OnInit, inject } from '@angular/core';
import { CommonModule } from '@angular/common';
import { Api } from './api';
import { RouteLink, routeLinks, telHref } from './maps';

/** Dostawa kierowcy — adres/telefon są tylko w dostawach przypisanych mu i w realizacji (decyduje serwer). */
interface MyDelivery {
  id: string; orderCode: string; status: string; stopSequence?: number; version: number;
  deliveryDate?: string; windowStart?: string; windowEnd?: string;
  address?: string; phone?: string; itemCount: number; isTestOrder: boolean;
  pickedUpAtUtc?: string; deliveredAtUtc?: string;
  /** Skąd odebrać zakupy — kurier Dowózka.pl obsługuje wiele sklepów. */
  storeId?: string; pickupName?: string; pickupCity?: string; pickupAddress?: string; pickupPhone?: string;
  /** Liczba toreb ze sklepu (sprawdź przy odbiorze), godzina wydania przez sklep, kod klienta (K-…). */
  bagCount?: number; handedOverAtUtc?: string; customerCode?: string;
}
/** Kurs = jedno okno dostawy (dzień + godziny). */
interface Trip { key: string; label: string; items: MyDelivery[]; }
/** Przystanek trasy: odbiór w sklepie albo dostawa u klienta. */
interface Stop {
  kind: 'pickup' | 'drop'; key: string; title: string; sub: string; done: boolean;
  storeId?: string; delivery?: MyDelivery; address: string;
}
type View = { kind: 'route' } | { kind: 'pickup'; storeId: string } | { kind: 'drop'; id: string };

/**
 * Dostawca na telefonie (makiety D01 Trasa, D02 Odbiór w sklepie, D03 Dostawa u klienta).
 * Kolejność ustala operator; kurier potwierdza „Odebrano” (w sklepie) i „Dostarczono” (u klienta) — te same
 * endpointy co dotąd, bez wyjątków dla administratora.
 */
@Component({
  selector: 'app-driver-home',
  imports: [CommonModule],
  styles: [`
    :host { display:block; max-width:640px; }
    .card2 { background:#fff; border:1px solid var(--border); border-radius:16px; padding:14px 16px; margin-bottom:14px; }
    .card2 h2 { font-size:15px; margin:0 0 6px; display:flex; align-items:center; gap:8px; flex-wrap:wrap; }
    .tabs { display:flex; gap:8px; flex-wrap:wrap; margin-bottom:12px; }
    .tab { background:#fff; border:1px solid var(--border); border-radius:999px; padding:7px 13px; font-weight:600; font-size:13px; }
    .tab.on { border-color:var(--zz-orange); color:var(--zz-orange-600); background:rgba(20,185,186,.08); }
    .cnt { background:rgba(20,185,186,.14); color:var(--zz-orange-600); border-radius:999px; font-size:12px; font-weight:700; padding:3px 10px; white-space:nowrap; }
    .cnt.n { background:#EEF2F8; color:var(--graphite); }
    ol.stops { list-style:none; margin:0; padding:0; }
    .st { display:flex; gap:12px; align-items:center; padding:11px 8px; border-radius:14px; cursor:pointer; }
    .st:hover { background:#F6F8FB; }
    .st.now { background:#FFFBEB; }
    .dot { width:30px; height:30px; border-radius:50%; flex:none; display:grid; place-items:center; font-weight:700; font-size:13px; box-sizing:border-box;
      background:#fff; border:2px solid #C9D6D6; color:var(--muted); }
    .st.now .dot { background:var(--zz-orange); border-color:var(--zz-orange); color:#fff; }
    .st.done .dot { background:#15803D; border-color:#15803D; color:#fff; }
    .st .grow { flex:1; min-width:0; }
    .st b { display:block; font-size:14.5px; }
    .kind { font-size:11.5px; font-weight:700; padding:3px 9px; border-radius:999px; }
    .kind.pickup { background:rgba(20,185,186,.14); color:var(--zz-orange-600); }
    .kind.drop { background:#EAF1FE; color:var(--blue); }
    .sub { color:var(--muted); font-size:13px; }
    .code { font-family:ui-monospace,monospace; font-weight:700; color:var(--blue); }
    .full { display:flex; width:100%; box-sizing:border-box; justify-content:center; align-items:center; min-height:48px; margin-top:10px; text-decoration:none; }
    .pair { display:grid; grid-template-columns:1fr 1fr; gap:10px; }
    .pair .btn { display:flex; align-items:center; justify-content:center; text-align:center; min-height:46px; text-decoration:none; }
    .back { background:none; border:0; color:var(--muted); font-weight:600; padding:0; margin-bottom:10px; cursor:pointer; }
    .head { font-size:21px; font-weight:700; margin:0; }
    .chk { display:flex; align-items:center; gap:12px; min-height:56px; border-top:1px solid var(--border); }
    .chk input { width:22px; height:22px; accent-color:var(--zz-orange); }
    .chk .grow { flex:1; min-width:0; }
    .kv { display:flex; justify-content:space-between; gap:12px; padding:9px 0; border-top:1px solid var(--border); font-size:14px; }
    .kv span:first-child { color:var(--muted); }
    .kv span:last-child { text-align:right; font-weight:600; }
    .win { font-size:24px; font-weight:700; }
    .note { background:rgba(20,185,186,.10); color:var(--zz-orange-600); border-radius:10px; padding:10px 14px; font-size:13px; margin-bottom:12px; }
    .warn { background:#FFF3EA; color:#C2560A; border-radius:10px; padding:10px 14px; font-size:13px; margin-bottom:12px; }
    .err { background:#FEECEC; color:#B4232A; border-radius:10px; padding:10px 14px; font-size:13px; margin-bottom:14px; }
    .badge-test { background:#EAF1FE; color:var(--blue); font-size:11px; font-weight:700; padding:2px 7px; border-radius:6px; }
    .maplink { font-weight:600; font-size:13px; color:var(--zz-orange-600); }
    .empty { color:var(--muted); font-size:14px; }
  `],
  template: `
  @if (message) { <div class="err">{{ message }}</div> }
  @if (error) { <div class="err">{{ error }} <button class="btn sm" (click)="load()">Spróbuj ponownie</button></div> }

  @switch (view.kind) {
    @case ('pickup') {
      <!-- D02 Odbiór w sklepie -->
      @if (pickupItems(); as list) {
        <button class="back" (click)="go({ kind: 'route' })">← Trasa</button>
        <div class="card2">
          <p class="head">{{ list[0]?.pickupName ?? 'Sklep' }}</p>
          <div class="sub">{{ pickupLine(list[0]) }}</div>
          <div class="pair" style="margin-top:12px">
            <a class="btn" [href]="navUrl(pickupLine(list[0]))" target="_blank" rel="noopener noreferrer">Nawiguj</a>
            @if (list[0]?.pickupPhone) { <a class="btn" [href]="tel(list[0].pickupPhone)">Zadzwoń do sklepu</a> }
          </div>
        </div>
        @if (toPick(list).length) {
          <div class="card2">
            <h2>Do odebrania <span class="cnt n">{{ bagSum(toPick(list)) }}</span></h2>
            @for (d of toPick(list); track d.id) {
              <label class="chk">
                <input type="checkbox" [checked]="sel.has(d.id)" (change)="toggle(d.id)" />
                <span class="grow"><span class="code">#{{ d.orderCode }}</span>
                  <div class="sub">{{ d.customerCode }} · dostawa {{ win(d) }}@if (d.handedOverAtUtc) { · sklep wydał {{ d.handedOverAtUtc | date:'HH:mm' }} }</div></span>
                <span class="cnt">{{ bags(d.bagCount) }}</span>
              </label>
            }
          </div>
          <div class="note">Sprawdź numer zamówienia na torbie. Sklep widzi Twoje potwierdzenie od razu.</div>
          <button class="btn primary full" [disabled]="busy || !selectedIn(list).length" (click)="pickUp(list)">
            {{ busy ? 'Zapisuję…' : 'Odebrano ' + selectedIn(list).length + ' ' + ordersAcc(selectedIn(list).length) }}</button>
        } @else {
          <div class="card2 empty">Wszystko z tego sklepu jest odebrane.</div>
        }
      }
    }
    @case ('drop') {
      <!-- D03 Dostawa u klienta -->
      @if (dropItem(); as d) {
        <button class="back" (click)="go({ kind: 'route' })">← Trasa</button>
        <div class="card2">
          <p class="head">{{ d.address || 'Adres niedostępny' }}</p>
          <div class="sub" style="margin-top:4px"><span class="pill" [attr.data-status]="d.status === 'InTransit' ? 'InDelivery' : 'Confirmed'">{{ d.status === 'InTransit' ? 'W dostawie' : 'Do odbioru w sklepie' }}</span></div>
        </div>
        <div class="card2">
          <div class="sub">Okno dostawy</div>
          <div class="win">{{ win(d) }}</div>
          <div style="margin-top:8px">
            <div class="kv"><span>Klient</span><span>{{ d.customerCode || '—' }}</span></div>
            <div class="kv"><span>Torby</span><span>{{ d.bagCount ? bags(d.bagCount) : 'nie podano' }} · #{{ d.orderCode }}</span></div>
            <div class="kv"><span>Płatność</span><span>{{ d.isTestOrder ? 'zamówienie testowe — nic nie pobierasz' : 'online przy zamówieniu' }}</span></div>
          </div>
        </div>
        <div class="pair">
          <a class="btn" [href]="navUrl(d.address ?? '')" target="_blank" rel="noopener noreferrer">Nawiguj</a>
          <a class="btn" [href]="tel(d.phone)">Zadzwoń</a>
        </div>
        @if (d.status === 'InTransit') {
          <button class="btn primary full" [disabled]="busy" (click)="deliver(d)">{{ busy ? 'Zapisuję…' : 'Dostarczono' }}</button>
        } @else {
          <div class="warn" style="margin-top:12px">Najpierw odbierz zakupy w sklepie ({{ d.pickupName }}).</div>
          @if (d.storeId) { <button class="btn full" (click)="go({ kind: 'pickup', storeId: d.storeId })">Przejdź do odbioru</button> }
        }
        <p class="sub" style="margin-top:10px">Telefon klienta działa tylko w trakcie tej dostawy.
          @if (d.pickupPhone) { Problem z dostawą? <a [href]="tel(d.pickupPhone)">Zadzwoń do sklepu</a>. }</p>
      }
    }
    @default {
      <!-- D01 Trasa kursu -->
      <div class="page-head"><h1>{{ trip() ? 'Kurs ' + trip()!.label : 'Moje dostawy' }}</h1>
        <div class="controls">@if (trip()) { <span class="cnt">{{ doneCount() }} z {{ stops().length }}</span> }
          <button class="btn ghost sm" (click)="load()">Odśwież</button></div></div>

      @if (loading && !items) { <div class="card2 empty">Wczytywanie…</div> }
      @else if (items && !trips().length) {
        <div class="card2 empty">Nie masz przypisanych dostaw. Operator sklepu lub Dowózka.pl przydzieli Ci kurs — pojawi się tutaj z odbiorami w sklepach i adresami klientów.</div>
      } @else if (trip(); as t) {
        @if (trips().length > 1) {
          <div class="tabs">@for (x of trips(); track x.key) { <button class="tab" [class.on]="x.key === t.key" (click)="tripKey = x.key">{{ x.label }}</button> }</div>
        }
        @if (current(); as c) {
          <div class="card2" style="padding:12px">
            <a class="btn primary full" style="margin-top:0" [href]="navUrl(c.address)" target="_blank" rel="noopener noreferrer">Nawiguj: {{ c.title }}</a>
            @for (l of links(t); track l.url) { <div style="margin-top:8px;text-align:center"><a class="maplink" [href]="l.url" target="_blank" rel="noopener noreferrer">{{ l.label }} ↗</a></div> }
          </div>
        }
        <div class="card2" style="padding:6px 8px">
          <ol class="stops">
            @for (s of stops(); track s.key; let i = $index) {
              <li class="st" [class.done]="s.done" [class.now]="current()?.key === s.key" (click)="open(s)">
                <span class="dot">@if (s.done) { ✓ } @else { {{ i + 1 }} }</span>
                <div class="grow"><b>{{ s.title }}</b><span class="sub">{{ s.sub }}</span></div>
                <span class="kind" [class.pickup]="s.kind === 'pickup'" [class.drop]="s.kind === 'drop'">{{ s.kind === 'pickup' ? 'odbiór' : 'dostawa' }}</span>
              </li>
            }
          </ol>
        </div>
        <p class="sub">Kolejność ustala operator. Adres i telefon klienta widzisz tylko dla dostaw przypisanych do Ciebie.</p>
      }
    }
  }
  `,
})
export class DriverHomeComponent implements OnInit {
  private api = inject(Api);
  items: MyDelivery[] | null = null;
  loading = false;
  busy = false;
  error = '';
  message = '';
  view: View = { kind: 'route' };
  tripKey = '';
  sel = new Set<string>();

  ngOnInit() { this.load(); }

  load() {
    this.loading = true; this.error = '';
    this.api.get<MyDelivery[]>('/delivery/mine').subscribe({
      next: d => { this.items = d; this.loading = false; },
      error: e => { this.loading = false; this.error = e?.error?.detail ?? 'Nie udało się wczytać dostaw.'; },
    });
  }

  go(v: View) {
    this.view = v; this.message = '';
    if (v.kind === 'pickup') this.sel = new Set(this.toPick(this.pickupItems() ?? []).map(d => d.id));
    window.scrollTo?.(0, 0);
  }

  // ---------- Kursy i przystanki ----------
  /** Kursy z aktywnymi dostawami (przypisane / w drodze); dostarczone z tego samego okna zostają jako „zrobione”. */
  trips(): Trip[] {
    const map = new Map<string, Trip>();
    for (const d of this.items ?? []) {
      const key = `${d.deliveryDate}|${d.windowStart}|${d.windowEnd}`;
      if (!map.has(key)) map.set(key, { key, label: this.tripLabel(d), items: [] });
      map.get(key)!.items.push(d);
    }
    return [...map.values()].filter(t => t.items.some(d => d.status === 'Assigned' || d.status === 'InTransit'));
  }
  trip(): Trip | null { const all = this.trips(); return all.find(t => t.key === this.tripKey) ?? all[0] ?? null; }

  /** Najpierw odbiory w sklepach (kolejność wg pierwszego przystanku sklepu), potem dostawy wg kolejności operatora. */
  stops(): Stop[] {
    const t = this.trip();
    if (!t) return [];
    const seq = (d: MyDelivery) => d.stopSequence ?? 999;
    const drops = [...t.items].sort((a, b) => seq(a) - seq(b));
    const stores = new Map<string, MyDelivery[]>();
    for (const d of drops) { const k = d.storeId ?? '-'; if (!stores.has(k)) stores.set(k, []); stores.get(k)!.push(d); }
    const pickups: Stop[] = [...stores.entries()].map(([storeId, list]) => {
      const done = list.every(d => d.status !== 'Assigned');
      const waiting = list.filter(d => d.status === 'Assigned');
      const last = list.map(d => d.pickedUpAtUtc ?? '').sort().pop();
      const sub = done
        ? `odebrano ${last ? new Date(last).toLocaleTimeString('pl-PL', { hour: '2-digit', minute: '2-digit' }) : ''} · ${this.bagSum(list)}`
        : `${waiting.length} ${this.ordersAcc(waiting.length)} · ${this.bagSum(waiting)}`;
      return { kind: 'pickup', key: 'p:' + storeId, storeId, title: list[0].pickupName ?? 'Sklep', sub, done, address: this.pickupLine(list[0]) };
    });
    const dropStops: Stop[] = drops.map(d => ({
      kind: 'drop', key: 'd:' + d.id, delivery: d, done: d.status === 'Delivered',
      title: d.address ?? `#${d.orderCode}`, sub: `${d.customerCode ?? '#' + d.orderCode} · ${this.win(d)}`, address: d.address ?? '',
    }));
    return [...pickups, ...dropStops];
  }
  current(): Stop | null { return this.stops().find(s => !s.done) ?? null; }
  doneCount() { return this.stops().filter(s => s.done).length; }

  open(s: Stop) {
    if (s.kind === 'pickup' && s.storeId) this.go({ kind: 'pickup', storeId: s.storeId });
    else if (s.delivery && !s.done) this.go({ kind: 'drop', id: s.delivery.id });
  }

  /** Cała trasa kursu w Mapach: sklepy jeszcze do odbioru, potem klienci jeszcze do dostarczenia. */
  links(t: Trip): RouteLink[] {
    return routeLinks(this.stops().filter(s => !s.done).map(s => s.address));
  }

  // ---------- Odbiór ----------
  pickupItems(): MyDelivery[] | null {
    if (this.view.kind !== 'pickup') return null;
    const id = this.view.storeId;
    const list = (this.trip()?.items ?? this.items ?? []).filter(d => (d.storeId ?? '-') === id);
    return list.length ? list : (this.items ?? []).filter(d => d.storeId === id);
  }
  toPick(list: MyDelivery[]) { return list.filter(d => d.status === 'Assigned'); }
  selectedIn(list: MyDelivery[]) { return this.toPick(list).filter(d => this.sel.has(d.id)); }
  toggle(id: string) { this.sel.has(id) ? this.sel.delete(id) : this.sel.add(id); }

  /** „Odebrano” dla zaznaczonych zamówień — po kolei, przy pierwszym błędzie przerywamy i pokazujemy komunikat. */
  async pickUp(list: MyDelivery[]) {
    const chosen = this.selectedIn(list);
    this.busy = true; this.message = '';
    for (const d of chosen) {
      const ok = await new Promise<boolean>(res => this.api.post(`/delivery/${d.id}/pick-up`, {}).subscribe({
        next: () => res(true),
        error: e => { this.message = `#${d.orderCode}: ` + (e?.error?.detail ?? 'nie udało się zapisać odbioru.'); res(false); },
      }));
      if (!ok) break;
    }
    this.busy = false;
    if (!this.message) this.view = { kind: 'route' };
    this.load();
  }

  // ---------- Dostawa ----------
  dropItem(): MyDelivery | null {
    const v = this.view;
    return v.kind === 'drop' ? (this.items ?? []).find(d => d.id === v.id) ?? null : null;
  }

  deliver(d: MyDelivery) {
    this.busy = true; this.message = '';
    this.api.post(`/delivery/${d.id}/delivered`, {}).subscribe({
      next: () => { this.busy = false; this.view = { kind: 'route' }; this.load(); },
      error: e => { this.busy = false; this.message = e?.error?.detail ?? 'Nie udało się zapisać.'; this.load(); },
    });
  }

  // ---------- Format ----------
  pickupLine(d?: MyDelivery) { return d ? [d.pickupAddress, d.pickupCity].filter(Boolean).join(', ') : ''; }
  navUrl(address: string) { return routeLinks([address])[0]?.url ?? '#'; }
  tel(p?: string) { return telHref(p); }
  win(d: MyDelivery) { return d.windowStart ? `${d.windowStart.substring(0, 5)}–${(d.windowEnd ?? '').substring(0, 5)}` : 'bez terminu'; }
  bags(n?: number) {
    if (!n) return 'torby: ?';
    return n === 1 ? '1 torba' : (n % 10 >= 2 && n % 10 <= 4 && (n % 100 < 12 || n % 100 > 14)) ? `${n} torby` : `${n} toreb`;
  }
  bagSum(list: MyDelivery[]) {
    const n = list.reduce((s, d) => s + (d.bagCount ?? 0), 0);
    return list.every(d => d.bagCount) ? this.bags(n) : (n ? this.bags(n) + ' + ?' : 'torby: ?');
  }
  ordersAcc(n: number) {
    return n === 1 ? 'zamówienie' : (n % 10 >= 2 && n % 10 <= 4 && (n % 100 < 12 || n % 100 > 14)) ? 'zamówienia' : 'zamówień';
  }

  private tripLabel(d: MyDelivery): string {
    const hm = (t?: string) => (t ?? '').substring(0, 5);
    const date = d.deliveryDate ? new Date(d.deliveryDate + 'T00:00:00').toLocaleDateString('pl-PL', { weekday: 'short', day: '2-digit', month: '2-digit' }) : 'bez daty';
    return d.windowStart ? `${date}, ${hm(d.windowStart)}–${hm(d.windowEnd)}` : date;
  }
}
