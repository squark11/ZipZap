import { Component, effect, inject, input } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { Api, StoreDto } from './api';
import { StoreQrComponent } from './store-qr';

interface ReadyStep { key: string; label: string; done: boolean; required: boolean; hint: string; }
interface Readiness { storeId: string; readyToSell: boolean; steps: ReadyStep[]; }
interface Zone { id: string; name: string; deliveryFee: number; isActive: boolean; }
interface Slot {
  id: string; deliveryZoneId: string; date: string; startTime: string; endTime: string;
  maxOrders: number; remainingCapacity: number;
}

@Component({
  selector: 'app-onboarding',
  imports: [CommonModule, FormsModule, StoreQrComponent],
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
    .support .code { font-family:'JetBrains Mono',monospace; font-size:22px; font-weight:700; letter-spacing:.14em;
                     color:#0F2A2A; background:#EAF9F9; border:1px solid #BFECEC; border-radius:10px; padding:8px 16px; }
  `],
  template: `
  <div class="page-head">
    <h1>Start sklepu</h1>
    <div class="controls">
      @if (ready?.readyToSell) { <span class="ok-msg">✓ Gotowy do sprzedaży</span> }
      <button class="btn ghost sm" (click)="load()">Odśwież</button>
    </div>
  </div>

  <div class="card pad" style="margin-bottom:16px">
    <h2 style="font-size:16px;margin:0 0 4px">Kod wsparcia</h2>
    <p class="muted" style="margin:0 0 12px;font-size:13px">Podaj ten kod, gdy prosisz administratora o pomoc — dopiero on daje mu wgląd w Twój sklep.</p>
    <div class="support">
      @if (supportCode) {
        <span class="code">{{ supportCode }}</span>
        <button class="btn ghost sm" (click)="copyCode()">{{ copied ? '✓ Skopiowano' : 'Kopiuj' }}</button>
      } @else {
        <span class="muted">Ładowanie…</span>
      }
    </div>
  </div>

  <div class="card pad" style="margin-bottom:16px">
    <h2 style="font-size:16px;margin:0 0 4px">Kod QR dla klientów</h2>
    <p class="muted" style="margin:0 0 12px;font-size:13px">Wydrukuj i powieś w sklepie — klient skanuje go telefonem i od razu zamawia z Twojej oferty,
      bez instalowania aplikacji. Dla każdej lokalizacji jest osobny kod.</p>
    <app-store-qr [storeId]="storeId()"></app-store-qr>
  </div>

  <div class="card pad" style="margin-bottom:16px">
    <h2 style="font-size:16px;margin:0 0 10px">Gotowość sklepu</h2>
    @if (ready) {
      <div class="steps">
        @for (s of ready.steps; track s.key) {
          <div class="step">
            <span class="mark" [class.on]="s.done">{{ s.done ? '✓' : (s.required ? '!' : '·') }}</span>
            <div>
              <b>{{ s.label }}</b> @if (!s.required) { <span class="muted" style="font-size:12px">(opcjonalne)</span> }
              @if (!s.done) { <div class="muted" style="font-size:12px">{{ s.hint }}</div> }
            </div>
          </div>
        }
      </div>
      <div style="margin-top:14px">
        <button class="btn primary" [disabled]="publishing" (click)="publish()">Opublikuj sklep (Otwarty)</button>
        @if (!ready.readyToSell) { <span class="muted" style="margin-left:10px">Uzupełnij wymagane kroki (✗), aby przyjmować zamówienia.</span> }
      </div>
    } @else { <div class="muted">Ładowanie…</div> }
  </div>

  <div class="card pad" style="margin-bottom:16px">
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

  <div class="card pad">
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
