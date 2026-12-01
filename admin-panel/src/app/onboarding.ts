import { Component, effect, inject, input } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { Router } from '@angular/router';
import { Api, StoreDto } from './api';

interface ReadyStep { key: string; label: string; done: boolean; required: boolean; hint: string; }
interface Readiness { storeId: string; readyToSell: boolean; steps: ReadyStep[]; }
interface Zone { id: string; name: string; deliveryFee: number; isActive: boolean; }
interface Slot {
  id: string; deliveryZoneId: string; date: string; startTime: string; endTime: string;
  maxOrders: number; remainingCapacity: number;
}

@Component({
  selector: 'app-onboarding',
  imports: [CommonModule, FormsModule],
  styles: [`
    .steps { display:flex; flex-direction:column; gap:8px; }
    .step { display:flex; align-items:flex-start; gap:10px; }
    .mark { width:22px; height:22px; border-radius:50%; display:inline-flex; align-items:center; justify-content:center;
            font-size:13px; font-weight:700; background:#FEECEC; color:#B4232A; flex:none; }
    .mark.on { background:#E9FBF0; color:#128040; }
    .lbl { display:block; font-size:13px; font-weight:600; color:#3A3F4B; margin:0 0 6px; }
    .ok-msg { color:#128040; font-size:13px; font-weight:600; margin-right:6px; }
    h3 { color:#3A3F4B; }
    .support { display:flex; align-items:center; gap:14px; flex-wrap:wrap; }
    .eyebrow { font-size:12px; font-weight:700; letter-spacing:.08em; text-transform:uppercase; color:#6B7280; }
    .start-grid { display:grid; grid-template-columns:minmax(0,1.6fr) minmax(0,1fr); gap:16px; align-items:start; margin-bottom:16px; }
    @media (max-width: 1000px) { .start-grid { grid-template-columns:1fr; } }
    .prog { display:flex; align-items:center; gap:16px; margin-bottom:6px; }
    .prog .big { font-size:30px; font-weight:700; white-space:nowrap; }
    .prog .bar { flex:1; height:8px; background:#EEF2F8; border-radius:999px; overflow:hidden; }
    .prog .bar i { display:block; height:100%; background:var(--zz-orange); }
    ol.slist { list-style:none; margin:0; padding:0; }
    .slist li { display:flex; align-items:center; gap:14px; padding:14px 0; border-top:1px solid #EEF0F3; }
    .slist .num { width:32px; height:32px; border-radius:50%; flex:none; display:grid; place-items:center; font-weight:700; font-size:14px;
                  border:2px solid #C9D6D6; color:#6B7280; box-sizing:border-box; }
    .slist .num.on { background:#15803D; border-color:#15803D; color:#fff; }
    .slist .grow { flex:1; min-width:0; }
    .okpill { font-size:12px; font-weight:700; padding:3px 10px; border-radius:999px; background:#E7F8EE; color:#15803D; white-space:nowrap; }
    .support .code { font-family:'JetBrains Mono',monospace; font-size:22px; font-weight:700; letter-spacing:.14em;
                     color:#0F2A2A; background:#EAF9F9; border:1px solid #BFECEC; border-radius:10px; padding:8px 16px; }
  `],
  template: `
  <div class="page-head">
    <div><div class="eyebrow">{{ storeName() }}</div><h1>Start sklepu</h1>
      <div class="muted" style="font-size:13px">Kroki do pierwszego zamówienia. Postęp widzi też zespół Dowózka.pl.</div></div>
    <div class="controls"><button class="btn ghost sm" (click)="load()">Odśwież</button></div>
  </div>

  <div class="start-grid">
    <div class="card pad">
      @if (ready) {
        <div class="prog"><span class="big">{{ doneCount() }} z {{ steps().length }}</span>
          <div class="bar"><i [style.width.%]="steps().length ? doneCount() * 100 / steps().length : 0"></i></div></div>
        <ol class="slist">
          @for (s of steps(); track s.key; let i = $index) {
            <li>
              <span class="num" [class.on]="s.done">{{ s.done ? '✓' : i + 1 }}</span>
              <div class="grow"><b>{{ s.label }}</b>@if (!s.required) { <span class="muted" style="font-size:12px"> (opcjonalne)</span> }
                <div class="muted" style="font-size:12.5px">{{ s.done ? doneText(s) : hint(s) }}</div></div>
              @if (s.done) { <span class="okpill">Gotowe</span> }
              @else { <button class="btn sm" [class.primary]="s.required" (click)="go(s)">{{ action(s) }}</button> }
            </li>
          }
        </ol>
      } @else { <div class="muted">Ładowanie…</div> }
    </div>

    <div>
      <div class="card pad" style="margin-bottom:16px">
        <h2 style="font-size:16px;margin:0 0 6px">Publikacja</h2>
        @if (published()) {
          <p style="margin:0;font-size:13.5px;color:#128040;font-weight:600">✓ Sklep jest opublikowany — klienci widzą go w aplikacji.</p>
        } @else {
          <p class="muted" style="margin:0;font-size:13px">Po publikacji sklep pojawi się klientom w aplikacji. Wymagane są kroki oznaczone jako
            obowiązkowe; płatności mogą przyjść później.</p>
          <button class="btn primary" style="margin-top:12px;width:100%;justify-content:center" [disabled]="publishing || !canPublish()" (click)="publish()">
            {{ publishing ? 'Publikuję…' : 'Opublikuj sklep' }}</button>
          @if (!canPublish()) { <p class="muted" style="margin:8px 0 0;font-size:12.5px">Przycisk będzie aktywny po uzupełnieniu wymaganych kroków.</p> }
        }
      </div>
      <div class="card pad" style="margin-bottom:16px">
        <h2 style="font-size:16px;margin:0 0 6px">Kod wsparcia</h2>
        <div class="support">
          @if (supportCode) {
            <span class="code">{{ supportCode }}</span>
            <button class="btn ghost sm" (click)="copyCode()">{{ copied ? '✓ Skopiowano' : 'Kopiuj' }}</button>
          } @else { <span class="muted">Ładowanie…</span> }
        </div>
        <p class="muted" style="margin:10px 0 0;font-size:13px">Podaj go zespołowi Dowózka.pl, gdy potrzebujesz pomocy — dopiero on daje wgląd w Twój sklep, bez Twojego hasła.</p>
      </div>
    </div>
  </div>

  <div class="card pad" style="margin-bottom:16px;display:flex;align-items:center;gap:14px;flex-wrap:wrap">
    <div style="flex:1;min-width:240px"><h2 style="font-size:16px;margin:0 0 4px">Kody QR dla klientów</h2>
      <p class="muted" style="margin:0;font-size:13px">Wydrukuj i powieś w sklepie — klient skanuje kod telefonem i od razu zamawia, bez instalowania aplikacji.
        Każde miejsce (kasa, witryna, ulotka) ma osobny licznik wejść.</p></div>
    <button class="btn" (click)="router.navigate(['/qr'], { queryParamsHandling: 'preserve' })">Kody QR →</button>
  </div>

  <div class="card pad" style="margin-bottom:16px" id="profil">
    <div class="page-head" style="margin-bottom:6px">
      <h2 style="font-size:16px;margin:0">Profil sklepu</h2>
      <div class="controls">
        @if (savedP) { <span class="ok-msg">✓ Zapisano</span> }
        <button class="btn ghost sm" (click)="saveProfile()" [disabled]="savingP">Zapisz profil</button>
      </div>
    </div>
    @if (isLocation()) {
      <p class="muted" style="margin:0 0 10px;font-size:13px">
        To lokalizacja sieci „{{ parentName() }}". Klient widzi tylko witrynę sieci — logo, okładkę, opis dostawy i ofertę
        ustawiasz w witrynie. Tutaj: współrzędne, status i kolejność przydziału zamówień.
      </p>
    }
    <div class="formgrid">
      @if (!isLocation()) { <label>Logo (URL)<input [(ngModel)]="prof.logoUrl" placeholder="https://…/logo.png" /></label> }
      @if (isLocation()) {
        <label>Kolejność przydziału<input [(ngModel)]="priority" type="number" step="1"
          title="Gdy kilka lokalizacji obsługuje ten sam kod, a nie znamy położenia klienta — wygrywa mniejsza liczba" /></label>
      }
      <label>Szerokość (lat)<input [(ngModel)]="prof.latitude" type="number" step="0.0001" placeholder="50.0614" /></label>
      <label>Długość (lng)<input [(ngModel)]="prof.longitude" type="number" step="0.0001" placeholder="19.9366" /></label>
      <label>Status
        <select [(ngModel)]="prof.status">
          <option value="Open">Otwarty</option>
          <option value="Closed">Zamknięty</option>
          <option value="TemporarilyUnavailable">Niedostępny</option>
        </select>
      </label>
    </div>
    @if (!isLocation()) {
    <div class="formgrid" style="grid-template-columns:1fr 1fr;margin-top:10px">
      <label>Okładka (URL zdjęcia 16:9)<input [(ngModel)]="prof.coverUrl" placeholder="https://…/sklep.jpg" /></label>
      <label>Sposób dostawy (na karcie sklepu)
        <input [(ngModel)]="prof.deliveryNote" maxlength="80" placeholder="np. Dostawa autem sklepu" />
      </label>
    </div>
    <p class="muted" style="margin:8px 0 0;font-size:13px">
      Okładka i sposób dostawy pokazują się na karcie sklepu w aplikacji klienta. Termin dostawy aplikacja liczy sama
      z rund zakupowych — nie wpisuj go tutaj. Puste pole = karta z samym logo.
    </p>
    @if (prof.coverUrl.trim()) {
      <img [src]="prof.coverUrl.trim()" alt="Podgląd okładki"
        style="margin-top:8px;width:240px;aspect-ratio:16/9;object-fit:cover;border-radius:10px;border:1px solid #E5E7EB" />
    }
    }
    @if (!isLocation() && locations().length) {
      <h3 style="font-size:14px;margin:16px 0 6px">Lokalizacje sieci (informacja dla sklepu)</h3>
      <p class="muted" style="margin:0 0 8px;font-size:13px">Klient zamawia w tym sklepie; zamówienie trafia automatycznie do
        lokalizacji, której strefa obejmuje jego kod pocztowy (przy kilku — najbliższa, bez położenia — kolejność).</p>
      <table>
        <thead><tr><th>Lokalizacja</th><th>Miejscowość</th><th class="right">Kolejność</th><th>Status</th></tr></thead>
        <tbody>
          @for (l of locations(); track l.id) {
            <tr><td>{{ l.name }}</td><td class="muted">{{ l.city }}</td><td class="right">{{ l.fulfillmentPriority }}</td><td>{{ l.status }}</td></tr>
          }
        </tbody>
      </table>
    }
  </div>

  <div class="card pad" id="dostawa">
    <h2 style="font-size:16px;margin:0 0 4px">Dostawa</h2>
    <p class="muted" style="margin:0 0 12px;font-size:13px">Klient wybiera strefę i termin przy zamówieniu — bez nich checkout nie zadziała.</p>

    <h3 style="font-size:14px;margin:6px 0">Strefy dostawy</h3>
    <table>
      <thead><tr><th>Nazwa</th><th class="right">Opłata</th><th>Aktywna</th></tr></thead>
      <tbody>
        @for (z of zones; track z.id) {
          <tr><td>{{ z.name }}</td><td class="right">{{ z.deliveryFee | number:'1.2-2' }} zł</td><td>{{ z.isActive ? 'tak' : 'nie' }}</td></tr>
        }
        @if (zones.length === 0) { <tr><td colspan="3" class="muted pad">Brak stref — dodaj pierwszą.</td></tr> }
      </tbody>
    </table>
    <div class="formgrid" style="margin-top:10px">
      <label>Nazwa strefy<input [(ngModel)]="nz.name" placeholder="np. Centrum" /></label>
      <label>Opłata (zł)<input [(ngModel)]="nz.fee" type="number" step="0.01" /></label>
      <label>Kody pocztowe (opc.)<input [(ngModel)]="nz.postal" placeholder="62-500, 62-510" /></label>
      <button class="btn" (click)="addZone()">Dodaj strefę</button>
    </div>

    <h3 style="font-size:14px;margin:18px 0 6px">Terminy dostaw</h3>
    <table>
      <thead><tr><th>Data</th><th>Okno</th><th>Strefa</th><th class="right">Wolne</th></tr></thead>
      <tbody>
        @for (s of slots; track s.id) {
          <tr><td>{{ s.date }}</td><td>{{ s.startTime.substring(0,5) }}–{{ s.endTime.substring(0,5) }}</td>
              <td class="muted">{{ zoneName(s.deliveryZoneId) }}</td><td class="right">{{ s.remainingCapacity }}</td></tr>
        }
        @if (slots.length === 0) { <tr><td colspan="4" class="muted pad">Brak terminów — dodaj pierwszy.</td></tr> }
      </tbody>
    </table>
    <div class="formgrid" style="margin-top:10px">
      <label>Strefa
        <select [(ngModel)]="ns.zoneId">
          <option [ngValue]="''">—</option>
          @for (z of zones; track z.id) { <option [ngValue]="z.id">{{ z.name }}</option> }
        </select>
      </label>
      <label>Data<input [(ngModel)]="ns.date" type="date" /></label>
      <label>Od<input [(ngModel)]="ns.start" type="time" /></label>
      <label>Do<input [(ngModel)]="ns.end" type="time" /></label>
      <label>Limit zamówień<input [(ngModel)]="ns.maxOrders" type="number" /></label>
      <button class="btn" (click)="addSlot()">Dodaj termin</button>
    </div>
  </div>
  `,
})
export class OnboardingComponent {
  private api = inject(Api);
  protected router = inject(Router);
  storeId = input<string>('');

  ready: Readiness | null = null;
  zones: Zone[] = [];
  slots: Slot[] = [];
  supportCode = '';
  copied = false;
  publishing = false;
  savingP = false;
  savedP = false;

  prof = { logoUrl: '', coverUrl: '', deliveryNote: '', latitude: null as number | null, longitude: null as number | null, status: 'Open' };
  priority = 0;
  isLocation() { return this.api.isLocation(this.storeId()); }
  locations() { return this.api.childrenOf(this.storeId()); }
  parentName() { return this.api.node(this.api.node(this.storeId())?.parentStoreId)?.name ?? 'witryna sieci'; }
  nz = { name: '', fee: 0, postal: '' };
  ns = { zoneId: '', date: '', start: '', end: '', maxOrders: 20 };

  constructor() {
    effect(() => { const id = this.storeId(); if (id) this.load(); });
  }

  load() {
    const id = this.storeId();
    this.api.get<Readiness>(`/stores/${id}/readiness`).subscribe({ next: r => this.ready = r, error: () => this.ready = null });
    const node = this.api.node(id);
    if (node?.parentStoreId) {
      // Lokalizacja sieci: publiczny odczyt zwraca witrynę — dane lokalizacji bierzemy z drzewa sklepów (panel).
      this.prof = { logoUrl: '', coverUrl: '', deliveryNote: '', latitude: node.latitude ?? null, longitude: node.longitude ?? null,
        status: node.status || 'Open' };
      this.priority = node.fulfillmentPriority;
    } else {
      this.api.getPublic<StoreDto>(`/catalog/stores/${id}`).subscribe(s => {
        this.prof = { logoUrl: s.logoUrl || '', coverUrl: s.coverUrl || '', deliveryNote: s.deliveryNote || '',
          latitude: s.latitude ?? null, longitude: s.longitude ?? null, status: s.status || 'Open' };
      });
    }
    // Strefy i terminy lokalizacji są dostępne tylko dla zalogowanego zespołu (anonim dostaje 404).
    this.api.get<Zone[]>(`/ordering/stores/${id}/zones`).subscribe({ next: z => this.zones = z, error: () => this.zones = [] });
    this.api.get<Slot[]>(`/ordering/stores/${id}/slots`).subscribe({ next: s => this.slots = s, error: () => this.slots = [] });
    this.api.get<{ supportCode: string }>(`/stores/${id}/support-code`).subscribe({
      next: r => this.supportCode = r.supportCode, error: () => this.supportCode = '',
    });
  }

  // ---------- Kroki startu (S01) ----------
  /** Kroki z serwera bez „publikacji” (ta ma osobną kartę); dla lokalizacji sieci bez logo (wygląd ma witryna). */
  steps(): ReadyStep[] {
    return (this.ready?.steps ?? []).filter(s => s.key !== 'published' && !(this.isLocation() && s.key === 'logo'));
  }
  doneCount() { return this.steps().filter(s => s.done).length; }
  published() { return !!this.ready?.steps.find(s => s.key === 'published')?.done; }
  canPublish() { return this.steps().filter(s => s.required).every(s => s.done); }
  storeName() { return this.api.node(this.storeId())?.name ?? ''; }
  /** Witryna sieci: strefy i terminy są w lokalizacjach — tam prowadzi przycisk. */
  private chainFront() { return !this.isLocation() && this.locations().length > 0; }

  hint(s: ReadyStep): string {
    switch (s.key) {
      case 'logo': return 'Logo pokazuje się na karcie sklepu w aplikacji klienta.';
      case 'location': return 'Współrzędne sklepu — klienci widzą sklepy według odległości.';
      case 'products': return 'Co najmniej jeden dostępny produkt w ofercie (także import z pliku).';
      case 'legal': return 'Linki do regulaminu i polityki prywatności — klient akceptuje je przy zamówieniu.';
      case 'payment': return 'Bramka płatności sklepu. W pilotażu zamówienia są testowe — można podłączyć później.';
      case 'zone': return this.chainFront() ? 'Strefy dostawy ustawiasz w lokalizacjach sieci.' : 'Obszar dostawy z opłatą i kodami pocztowymi.';
      case 'slot': return this.chainFront() ? 'Terminy dostaw ustawiasz w lokalizacjach sieci.' : 'Przyszły termin dostawy, który klient wybierze przy zamówieniu.';
      default: return s.hint;
    }
  }
  doneText(s: ReadyStep): string {
    switch (s.key) {
      case 'zone': { const n = this.zones.filter(z => z.isActive).length;
        return `${n} ${this.pl(n, 'aktywna strefa', 'aktywne strefy', 'aktywnych stref')} · opłata ${this.feeRange()}`; }
      case 'slot': return `${this.slots.length} ${this.pl(this.slots.length, 'wolny termin', 'wolne terminy', 'wolnych terminów')}, najbliższy ${this.slots[0] ? this.slots[0].date.substring(5).split('-').reverse().join('.') + ' ' + this.slots[0].startTime.substring(0, 5) : ''}`;
      default: return this.hint(s);
    }
  }
  private pl(n: number, one: string, few: string, many: string) {
    return n === 1 ? one : (n % 10 >= 2 && n % 10 <= 4 && (n % 100 < 12 || n % 100 > 14)) ? few : many;
  }
  private feeRange() {
    const f = [...new Set(this.zones.filter(z => z.isActive).map(z => z.deliveryFee))].sort((a, b) => a - b);
    const t = (n: number) => n.toLocaleString('pl-PL', { minimumFractionDigits: 2 }) + ' zł';
    return !f.length ? '—' : f.length === 1 ? t(f[0]) : `${t(f[0])}–${t(f[f.length - 1])}`;
  }
  action(s: ReadyStep): string {
    switch (s.key) {
      case 'products': return 'Dodaj ofertę';
      case 'legal': return 'Dodaj dokumenty';
      case 'payment': return 'Później';
      case 'zone': return this.chainFront() ? 'Lokalizacje' : 'Dodaj strefę';
      case 'slot': return this.chainFront() ? 'Lokalizacje' : 'Dodaj termin';
      default: return 'Uzupełnij';
    }
  }
  go(s: ReadyStep) {
    const route = (path: string) => this.router.navigate([path], { queryParamsHandling: 'preserve' });
    switch (s.key) {
      case 'products': route('/catalog'); return;
      case 'legal': case 'payment': route('/integrations'); return;
      case 'zone': case 'slot': if (this.chainFront()) { route('/locations'); return; } this.scrollTo('dostawa'); return;
      default: this.scrollTo('profil');
    }
  }
  private scrollTo(id: string) { document.getElementById(id)?.scrollIntoView({ behavior: 'smooth', block: 'start' }); }

  copyCode() {
    navigator.clipboard?.writeText(this.supportCode).then(() => {
      this.copied = true; setTimeout(() => this.copied = false, 1500);
    }).catch(() => {});
  }

  saveProfile() {
    this.savingP = true; this.savedP = false;
    // Pusty łańcuch czyści pole na serwerze (logo, okładka, opis dostawy). Lokalizacja sieci nie ma własnego wyglądu
    // (logo, okładka, opis są w witrynie) — wysyłamy tylko status, współrzędne i kolejność przydziału.
    const body: any = this.isLocation()
      ? { status: this.prof.status, fulfillmentPriority: Number(this.priority) || 0 }
      : { logoUrl: this.prof.logoUrl.trim() || '', coverUrl: this.prof.coverUrl.trim(),
          deliveryNote: this.prof.deliveryNote.trim(), status: this.prof.status };
    if (this.prof.latitude != null && this.prof.longitude != null) { body.latitude = this.prof.latitude; body.longitude = this.prof.longitude; }
    this.api.patch(`/catalog/stores/${this.storeId()}`, body).subscribe({
      next: () => {
        this.savingP = false; this.savedP = true; setTimeout(() => this.savedP = false, 2000);
        // Lokalizacja czyta profil z drzewa sklepów — najpierw odśwież drzewo, inaczej formularz wróciłby do starych wartości.
        if (this.isLocation()) this.api.reloadStoreTree().subscribe({ next: () => this.load(), error: () => this.load() });
        else this.load();
      },
      error: e => { this.savingP = false; alert(err(e)); },
    });
  }

  addZone() {
    if (!this.nz.name.trim()) { alert('Podaj nazwę strefy.'); return; }
    const postalCodes = this.nz.postal.split(',').map(x => x.trim()).filter(x => x.length > 0);
    this.api.post(`/ordering/stores/${this.storeId()}/zones`, {
      name: this.nz.name.trim(), deliveryFee: Number(this.nz.fee) || 0, postalCodes: postalCodes.length ? postalCodes : null,
    }).subscribe({ next: () => { this.nz = { name: '', fee: 0, postal: '' }; this.load(); }, error: e => alert(err(e)) });
  }

  addSlot() {
    if (!this.ns.zoneId) { alert('Wybierz strefę.'); return; }
    if (!this.ns.date || !this.ns.start || !this.ns.end) { alert('Podaj datę i godziny.'); return; }
    const t = (v: string) => (v.length === 5 ? v + ':00' : v);
    this.api.post(`/ordering/stores/${this.storeId()}/slots`, {
      deliveryZoneId: this.ns.zoneId, date: this.ns.date,
      startTime: t(this.ns.start), endTime: t(this.ns.end), maxOrders: Number(this.ns.maxOrders) || 1,
    }).subscribe({ next: () => { this.ns = { zoneId: '', date: '', start: '', end: '', maxOrders: 20 }; this.load(); }, error: e => alert(err(e)) });
  }

  publish() {
    this.publishing = true;
    this.api.patch(`/catalog/stores/${this.storeId()}`, { status: 'Open', isActive: true }).subscribe({
      next: () => { this.publishing = false; this.load(); },
      error: e => { this.publishing = false; alert(err(e)); },
    });
  }

  zoneName(id: string) { return this.zones.find(z => z.id === id)?.name ?? '—'; }
}

function err(e: any): string { return 'Błąd: ' + (e?.error?.detail ?? e?.message ?? 'nieznany'); }
