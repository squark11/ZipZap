import { Component, effect, inject, input } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { Router } from '@angular/router';
import { forkJoin, of } from 'rxjs';
import { catchError } from 'rxjs/operators';
import { Api, StoreDto, StoreTreeNode, TeamMemberDto } from './api';

interface Zone { id: string; deliveryFee: number; isActive: boolean; postalCodes?: string[] | null; }
interface Slot { date: string; startTime: string; endTime: string; remainingCapacity: number; }
interface Card { node: StoreTreeNode; zones: Zone[]; slots: Slot[]; staff: TeamMemberDto[]; }

/**
 * Administrator sklepu / właściciel sieci (makieta S05): lokalizacje i dostawa w jednym miejscu — kody pocztowe,
 * opłata, priorytet, pracownicy i najbliższe terminy każdej lokalizacji. Edycja stref i terminów — w „Start”
 * wybranej lokalizacji; wstrzymanie przyjmowania zamówień = status „Niedostępny” (wznawia się ręcznie).
 */
@Component({
  selector: 'app-locations',
  imports: [CommonModule, FormsModule],
  styles: [`
    .lead { color:var(--muted); font-size:13.5px; margin:-6px 0 16px; max-width:760px; }
    .cards { display:grid; grid-template-columns:repeat(auto-fill, minmax(300px, 1fr)); gap:16px; }
    .card2 { background:#fff; border:1px solid var(--border); border-radius:16px; padding:16px 18px; display:flex; flex-direction:column; }
    .top { display:flex; justify-content:space-between; gap:10px; align-items:flex-start; }
    .sub { color:var(--muted); font-size:12.5px; }
    .lbl { color:var(--muted); font-size:12.5px; margin:14px 0 6px; }
    .chips { display:flex; flex-wrap:wrap; gap:6px; }
    .chip { background:rgba(20,185,186,.12); color:var(--zz-orange-600); font-size:12px; font-weight:700; padding:3px 9px; border-radius:999px; }
    .kv { display:flex; justify-content:space-between; gap:12px; padding:7px 0; border-top:1px solid var(--border); font-size:14px; }
    .kv span:first-child { color:var(--muted); } .kv span:last-child { font-weight:600; text-align:right; }
    .state { font-size:12px; font-weight:700; padding:3px 10px; border-radius:999px; background:#E7F8EE; color:#15803D; white-space:nowrap; }
    .state.off { background:#FDECEC; color:#B4232A; }
    .acts { display:flex; gap:8px; flex-wrap:wrap; margin-top:auto; padding-top:12px; }
    .warn { background:#FFF3EA; color:#C2560A; border-radius:10px; padding:9px 12px; font-size:13px; margin-top:10px; }
    .err { background:#FEECEC; color:#B4232A; border-radius:10px; padding:10px 14px; font-size:13px; margin-bottom:14px; }
    .form { display:flex; gap:10px; flex-wrap:wrap; align-items:flex-end; background:#fff; border:1px solid var(--border); border-radius:16px; padding:14px 16px; margin-bottom:16px; }
    .form label { display:flex; flex-direction:column; gap:5px; font-size:12px; font-weight:600; color:var(--muted); }
    .form input { padding:9px 11px; border:1px solid var(--border); border-radius:10px; font:inherit; font-size:14px; }
    .empty { color:var(--muted); }
  `],
  template: `
  <div class="page-head">
    <h1>Lokalizacje i dostawa</h1>
    <div class="controls">
      <button class="btn ghost sm" (click)="load()">Odśwież</button>
      <button class="btn primary sm" (click)="adding = !adding">{{ adding ? 'Anuluj' : 'Dodaj lokalizację' }}</button>
    </div>
  </div>
  @if (front) {
    <p class="lead">Klient widzi jedną witrynę „{{ front.name }}” — zamówienie trafia do lokalizacji, która obsługuje jego kod pocztowy
      (gdy kilka — najbliższej, potem według priorytetu).</p>
  }
  @if (error) { <div class="err">{{ error }}</div> }

  @if (adding) {
    <div class="form">
      <label for="nln">Nazwa (widoczna tylko dla sklepu)<input id="nln" [(ngModel)]="nl.name" placeholder="np. Spytkowice" /></label>
      <label for="nlc">Miejscowość<input id="nlc" [(ngModel)]="nl.city" /></label>
      <button class="btn primary" [disabled]="busy || !nl.name.trim() || !nl.city.trim()" (click)="addLocation()">Utwórz lokalizację</button>
      @if (single()) { <div class="warn" style="flex-basis:100%">Pierwsza lokalizacja zamienia sklep w sieć: strefy i terminy samego sklepu przestaną działać,
        a zamówienia będą trafiać do lokalizacji według ich stref. Do czasu ustawienia stref i terminów nowej lokalizacji sklep nie przyjmie zamówień.
        Tej zmiany nie można cofnąć.</div> }
    </div>
  }

  @if (loading && !cards.length) { <div class="empty">Wczytywanie…</div> }
  <div class="cards">
    @for (c of cards; track c.node.id) {
      <div class="card2">
        <div class="top"><div><b>{{ c.node.name }}</b><div class="sub">{{ place(c.node) }}</div></div>
          <span class="state" [class.off]="!accepting(c)">{{ stateLabel(c) }}</span></div>
        <div class="lbl">Dowozi pod kody</div>
        <div class="chips">@for (k of codes(c); track k) { <span class="chip">{{ k }}</span> }
          @if (!codes(c).length) { <span class="sub">{{ c.zones.length ? 'cała okolica (bez listy kodów)' : 'brak stref dostawy' }}</span> }</div>
        <div style="margin-top:12px">
          <div class="kv"><span>Opłata za dostawę</span><span>{{ fee(c) }}</span></div>
          @if (!single()) { <div class="kv"><span>Priorytet</span><span>{{ c.node.fulfillmentPriority }}</span></div> }
          <div class="kv"><span>Pracownicy</span><span>{{ staffLabel(c) }}</span></div>
          <div class="kv"><span>Najbliższy termin</span><span>{{ nextSlot(c) }}</span></div>
          <div class="kv"><span>Wolne terminy (7 dni)</span><span>{{ slots7(c) }}</span></div>
        </div>
        @if (!c.zones.length || !slots7(c)) { <div class="warn">{{ !c.zones.length ? 'Dodaj strefę dostawy i terminy' : 'Dodaj terminy dostaw' }} — bez nich lokalizacja nie przyjmie zamówień.</div> }
        <div class="acts">
          <button class="btn sm" (click)="edit(c.node)">Strefy i terminy</button>
          @if (c.node.canManage) {
            <button class="btn ghost sm" [disabled]="busy" (click)="pause(c.node)">{{ c.node.status === 'Open' ? 'Wstrzymaj zamówienia' : 'Wznów zamówienia' }}</button>
          }
        </div>
      </div>
    }
  </div>
  `,
})
export class LocationsComponent {
  private api = inject(Api);
  private router = inject(Router);
  storeId = input<string>('');

  front: StoreTreeNode | null = null;
  cards: Card[] = [];
  loading = false;
  busy = false;
  error = '';
  adding = false;
  nl = { name: '', city: '' };

  constructor() {
    effect(() => { if (this.storeId()) this.load(); });
  }

  /** Witryna wybranego sklepu (dla lokalizacji — jej sieć) i jej lokalizacje; sklep pojedynczy = jedna karta. */
  load() {
    const id = this.storeId();
    if (!id) return;
    this.loading = true; this.error = '';
    this.api.get<StoreTreeNode[]>('/catalog/admin/store-tree').subscribe({
      next: tree => {
        const sel = tree.find(n => n.id === id);
        const frontId = sel?.parentStoreId ?? id;
        this.front = tree.find(n => n.id === frontId) ?? sel ?? null;
        const children = tree.filter(n => n.parentStoreId === frontId)
          .sort((a, b) => a.fulfillmentPriority - b.fulfillmentPriority || a.name.localeCompare(b.name, 'pl'));
        const nodes = children.length ? children : (this.front ? [this.front] : []);
        if (!nodes.length) { this.cards = []; this.loading = false; return; }
        forkJoin(nodes.map(n => forkJoin({
          zones: this.api.get<Zone[]>(`/ordering/stores/${n.id}/zones`).pipe(catchError(() => of([] as Zone[]))),
          slots: this.api.get<Slot[]>(`/ordering/stores/${n.id}/slots`).pipe(catchError(() => of([] as Slot[]))),
          staff: this.api.get<TeamMemberDto[]>(`/stores/${n.id}/team`).pipe(catchError(() => of([] as TeamMemberDto[]))),
        }))).subscribe(list => {
          this.cards = nodes.map((n, i) => ({ node: n, ...list[i] }));
          this.loading = false;
        });
      },
      error: e => { this.loading = false; this.error = e?.error?.detail ?? 'Nie udało się wczytać lokalizacji.'; },
    });
  }

  single() { return this.cards.length === 1 && this.cards[0].node.id === this.front?.id; }

  // ---------- Widok ----------
  place(n: StoreTreeNode) { return [n.address, n.city].filter(Boolean).join(', '); }
  codes(c: Card) { return [...new Set(c.zones.filter(z => z.isActive).flatMap(z => z.postalCodes ?? []))]; }
  fee(c: Card) {
    const fees = [...new Set(c.zones.filter(z => z.isActive).map(z => z.deliveryFee))].sort((a, b) => a - b);
    const f = (n: number) => n.toLocaleString('pl-PL', { minimumFractionDigits: 2, maximumFractionDigits: 2 }) + ' zł';
    return !fees.length ? '—' : fees.length === 1 ? f(fees[0]) : `${f(fees[0])}–${f(fees[fees.length - 1])}`;
  }
  staffLabel(c: Card) {
    const people = [...new Map(c.staff.map(m => [m.id, m.fullName])).values()];
    return people.length ? people.join(', ') : '—';
  }
  private in7(s: Slot) { return s.date <= new Date(Date.now() + 7 * 86400_000).toLocaleDateString('sv-SE'); }
  slots7(c: Card) { return c.slots.filter(s => this.in7(s)).length; }
  nextSlot(c: Card) {
    const s = c.slots[0];
    if (!s) return 'brak';
    const d = new Date(s.date + 'T00:00:00').toLocaleDateString('pl-PL', { weekday: 'short', day: '2-digit', month: '2-digit' });
    return `${d} ${s.startTime.substring(0, 5)}–${s.endTime.substring(0, 5)}`;
  }
  accepting(c: Card) { return c.node.isActive && c.node.status === 'Open'; }
  stateLabel(c: Card) { return !c.node.isActive ? 'Ukryta' : c.node.status === 'Open' ? 'Przyjmuje' : 'Wstrzymana'; }

  // ---------- Akcje ----------
  /** Strefy i terminy lokalizacji ustawia się w „Start” — przełączamy wybrany sklep na tę lokalizację. */
  edit(n: StoreTreeNode) { this.router.navigate(['/onboarding'], { queryParams: { storeId: n.id } }); }

  pause(n: StoreTreeNode) {
    const open = n.status === 'Open';
    const q = open
      ? `Wstrzymać przyjmowanie zamówień w „${n.name}”? Klienci nie złożą nowych zamówień do tej lokalizacji, dopóki nie wznowisz. Złożone zamówienia zostają.`
      : `Wznowić przyjmowanie zamówień w „${n.name}”?`;
    if (!confirm(q)) return;
    this.busy = true; this.error = '';
    this.api.patch(`/catalog/stores/${n.id}`, { status: open ? 'TemporarilyUnavailable' : 'Open' }).subscribe({
      next: () => { this.busy = false; this.api.reloadStoreTree().subscribe({ next: () => this.load(), error: () => this.load() }); },
      error: e => { this.busy = false; this.error = e?.error?.detail ?? 'Nie udało się zapisać zmiany.'; },
    });
  }

  addLocation() {
    if (!this.front) return;
    this.busy = true; this.error = '';
    this.api.post<StoreDto>('/merchant/stores', {
      name: this.nl.name.trim(), city: this.nl.city.trim(), commissionRate: 0.10, minimumOrderValue: 0, parentStoreId: this.front.id,
    }).subscribe({
      next: () => {
        // Token nie zawiera jeszcze nowego sklepu — odśwież sesję i drzewo, potem pokaż kartę.
        this.api.refresh().subscribe({
          next: () => this.api.reloadStoreTree().subscribe({ next: () => this.done(), error: () => this.done() }),
          error: () => this.done(),
        });
      },
      error: e => { this.busy = false; this.error = e?.error?.detail ?? 'Nie udało się dodać lokalizacji.'; },
    });
  }

  private done() { this.busy = false; this.adding = false; this.nl = { name: '', city: '' }; this.load(); }
}
