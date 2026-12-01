import { Component, effect, inject, input } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { Api, CategoryDto, PlatformCategoryDto, ProductDto } from './api';

interface ImportRow { row: number; name: string; action: string; error?: string; }
interface ImportReport { committed: boolean; total: number; created: number; updated: number; failed: number; rows: ImportRow[]; }

/** Plik CSV: UTF-8 (także z BOM), a gdy to nie UTF-8 — Windows-1250 (polski Excel „CSV rozdzielany średnikami",
 *  eksporty programów kasowych). Bez tego polskie litery z takich plików zamieniłyby się w znaki „�". */
export function decodeCsv(buf: ArrayBuffer): string {
  try {
    return new TextDecoder('utf-8', { fatal: true }).decode(buf);
  } catch {
    return new TextDecoder('windows-1250').decode(buf);
  }
}

@Component({
  selector: 'app-catalog',
  imports: [CommonModule, FormsModule],
  styles: [`
    .note-line { background:rgba(20,185,186,.08); color:var(--zz-orange-600); border-radius:12px; padding:10px 14px; font-size:13px; margin-bottom:14px; }
    .filters { display:flex; flex-wrap:wrap; gap:12px; align-items:flex-end; margin-bottom:14px; }
    .filters label { display:flex; flex-direction:column; gap:5px; font-size:12px; font-weight:600; color:var(--muted); }
    .filters input, .filters select { padding:9px 11px; border:1px solid var(--border); border-radius:10px; font:inherit; font-size:14px; background:#fff; color:var(--text); }
    .filters input { width:260px; }
    .prod { display:flex; align-items:center; gap:12px; }
    .prod img, .prod .ph { width:40px; height:40px; border-radius:10px; object-fit:cover; flex:none; }
    .prod .ph { background:#F1F4F9; color:#B9C0CC; display:grid; place-items:center; font-size:18px; }
    .avail { display:inline-flex; align-items:center; gap:8px; font-size:13.5px; cursor:pointer; }
    .avail input { width:18px; height:18px; accent-color:var(--zz-orange); }
    .on-tab { border-color:var(--zz-orange); color:var(--zz-orange-600); }
  `],
  template: `
  @if (isLocation()) {
    <div class="card pad" style="margin-bottom:16px">
      <strong>Oferta jest wspólna dla sieci</strong>
      <div class="muted" style="font-size:13px;margin-top:4px">Produkty, ceny, kategorie i import edytujesz w witrynie sieci
        (przełącznik sklepu u góry). Lokalizacja realizuje zamówienia z tej wspólnej oferty.</div>
    </div>
  } @else {
  <div class="page-head">
    <div><h1>Oferta</h1>
      <div class="muted" style="font-size:13px">{{ products.length }} {{ plural(products.length, 'produkt', 'produkty', 'produktów') }}@if (hasLocations()) { · wspólna oferta sieci {{ storeName() }} }</div></div>
    <div class="controls">
      <button class="btn ghost sm" (click)="downloadTemplate()">Pobierz szablon</button>
      <label class="btn sm" style="cursor:pointer;margin:0">Import z pliku
        <input type="file" accept=".csv,text/csv" (change)="onFile($event)" hidden /></label>
      <button class="btn ghost sm" (click)="exportCsv()" [disabled]="exporting || products.length === 0">Eksportuj CSV</button>
      <button class="btn sm" [class.on-tab]="panel === 'categories'" (click)="toggle('categories')">Kategorie</button>
      <button class="btn primary sm" (click)="toggle('add')">{{ panel === 'add' ? 'Zamknij' : 'Dodaj produkt' }}</button>
    </div>
  </div>

  <div class="note-line">Import z pliku CSV (np. z programu kasowego, także Windows-1250) aktualizuje ceny i dostępność po nazwie produktu —
    najpierw zobaczysz podgląd, nic nie zmieni się bez zatwierdzenia.</div>

  @if (panel === 'categories') {
  <div class="card pad" style="margin-bottom:16px">
    <div class="inline-form" style="margin-bottom:14px">
      <label>Nowa kategoria<input [(ngModel)]="newCategory" placeholder="np. Pieczywo" /></label>
      <label>W aplikacji pod
        <select [(ngModel)]="newCategoryPlatform">
          <option value="">— brak —</option>
          @for (pc of platformCategories; track pc.key) { <option [value]="pc.key">{{ pc.name }}</option> }
        </select>
      </label>
      <button class="btn" (click)="addCategory()">Dodaj kategorię</button>
    </div>
    @if (categories.length) {
      <div style="margin-bottom:14px">
        <div class="muted" style="font-size:13px;margin-bottom:6px">
          Kategorie sklepu i wspólne kategorie aplikacji — klient, który na Starcie wybierze np. „Owoce", zobaczy
          sklep, jeśli ma dostępny produkt w kategorii przypiętej do „Owoce".
        </div>
        <table>
          <thead><tr><th>Kategoria sklepu</th><th>W aplikacji pod</th></tr></thead>
          <tbody>
            @for (c of categories; track c.id) {
              <tr>
                <td>{{ c.name }}</td>
                <td>
                  <select [ngModel]="c.platformCategoryKey ?? ''" (ngModelChange)="setPlatform(c, $event)"
                    [attr.aria-label]="'Kategoria aplikacji dla ' + c.name">
                    <option value="">— brak —</option>
                    @for (pc of platformCategories; track pc.key) { <option [value]="pc.key">{{ pc.name }}</option> }
                  </select>
                  @if (savedCategory === c.id) { <span class="ok-msg">✓</span> }
                </td>
              </tr>
            }
          </tbody>
        </table>
      </div>
    }
  </div>
  }

  @if (panel === 'add') {
  <div class="card pad" style="margin-bottom:16px">
    <h2 style="font-size:16px;margin:0 0 10px">Nowy produkt</h2>
    <div class="formgrid">
      <label>Nazwa produktu<input [(ngModel)]="np.name" placeholder="np. Chleb żytni" /></label>
      <label>Cena<input [(ngModel)]="np.price" type="number" step="0.01" /></label>
      <label>Jednostka<input [(ngModel)]="np.unit" placeholder="szt" /></label>
      <label>Kategoria
        <select [(ngModel)]="np.categoryId">
          <option [ngValue]="undefined">—</option>
          @for (c of categories; track c.id) { <option [ngValue]="c.id">{{ c.name }}</option> }
        </select>
      </label>
      <button class="btn primary" (click)="addProduct()">Dodaj produkt</button>
    </div>
    <div style="margin-top:10px">
      <div class="muted" style="font-size:13px;margin-bottom:6px">Więcej jednostek — klient wybiera przy dodawaniu (domyślna = „Jednostka/Cena" powyżej).</div>
      @for (u of extraUnits; track $index) {
        <div class="inline-form" style="margin-bottom:6px">
          <label>Jednostka<input [(ngModel)]="u.unit" placeholder="np. szt" /></label>
          <label>Cena<input [(ngModel)]="u.price" type="number" step="0.01" /></label>
          <button class="btn ghost sm" (click)="removeUnit($index)">Usuń</button>
        </div>
      }
      <button class="btn ghost sm" (click)="addUnitRow()">+ dodaj jednostkę</button>
    </div>
  </div>
  }

  @if (importFileName || importReport) {
  <div class="card pad" style="margin-bottom:16px">
    <div>
      <strong>Import asortymentu z pliku</strong>
      <div class="muted" style="font-size:13px">Plik CSV (separator „;"), nagłówek: <code>nazwa;kategoria;cena;jednostka;dostepny</code>. Aktualizacja po nazwie.</div>
    </div>

    @if (importFileName) {
      <div style="margin-top:12px;display:flex;align-items:center;gap:10px;flex-wrap:wrap">
        <span class="pill" data-status="Processing">{{ importFileName }}</span>
        <button class="btn ghost sm" (click)="preview()" [disabled]="importing || !importText">Podgląd</button>
        <button class="btn ghost sm" (click)="clearImport()" [disabled]="importing">Anuluj</button>
      </div>
    }

    @if (importReport) {
      <div style="margin-top:14px">
        <div class="muted" style="margin-bottom:8px">
          Wierszy: <strong>{{ importReport.total }}</strong> ·
          nowych: <strong>{{ importReport.created }}</strong> ·
          aktualizacji: <strong>{{ importReport.updated }}</strong> ·
          błędów: <strong [style.color]="importReport.failed ? 'var(--danger, #c0392b)' : 'inherit'">{{ importReport.failed }}</strong>
          @if (importReport.committed) { · <span style="color:var(--ok, #1e8e3e)">zaimportowano ✓</span> }
        </div>
        <table>
          <thead><tr><th>#</th><th>Nazwa</th><th>Wynik</th><th>Uwagi</th></tr></thead>
          <tbody>
            @for (r of importReport.rows; track r.row) {
              <tr>
                <td class="muted">{{ r.row }}</td>
                <td>{{ r.name || '—' }}</td>
                <td><span class="pill" [attr.data-status]="rowStatus(r.action)">{{ r.action }}</span></td>
                <td class="muted">{{ r.error || '' }}</td>
              </tr>
            }
          </tbody>
        </table>
        @if (!importReport.committed) {
          <div style="margin-top:12px">
            <button class="btn primary" (click)="confirmImport()"
              [disabled]="importing || (importReport.created + importReport.updated) === 0">
              Zatwierdź import ({{ importReport.created }} nowych, {{ importReport.updated }} aktualizacji)
            </button>
            @if (importReport.failed) { <span class="muted" style="margin-left:10px">Błędne wiersze zostaną pominięte.</span> }
          </div>
        }
      </div>
    }
  </div>

  }

  <div class="filters">
    <label for="cq">Szukaj<input id="cq" [(ngModel)]="q" placeholder="nazwa produktu" /></label>
    <label for="cc">Kategoria<select id="cc" [(ngModel)]="cat"><option value="">Wszystkie</option>
      @for (c of categories; track c.id) { <option [value]="c.id">{{ c.name }}</option> }
      <option value="-">bez kategorii</option></select></label>
    <label for="ca">Dostępność<select id="ca" [(ngModel)]="avail"><option value="">Wszystkie</option>
      <option value="on">Dostępne</option><option value="off">Niedostępne</option></select></label>
    @if (q || cat || avail) { <button class="btn ghost sm" (click)="q = ''; cat = ''; avail = ''">Wyczyść</button> }
  </div>

  <div class="card">
    <table>
      <thead><tr><th>Produkt</th><th>Kategoria</th><th class="right">Cena</th><th>Jednostka</th><th>Dostępność</th><th></th></tr></thead>
      <tbody>
        @for (p of shown(); track p.id) {
          <tr>
            <td><div class="prod">
              @if (img(p); as src) { <img [src]="src" alt="" /> } @else { <span class="ph" aria-hidden="true"><svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="3" y="4" width="18" height="16" rx="2"/><circle cx="9" cy="10" r="2"/><path d="M21 17l-5-5-9 8"/></svg></span> }
              <strong>{{ p.name }}</strong></div></td>
            <td class="muted">{{ categoryName(p.categoryId) }}</td>
            <td class="right">
              @if (p.unitOptions && p.unitOptions.length > 1) {
                @for (o of p.unitOptions; track o.unit) { <div><b>{{ o.price | number:'1.2-2' }} zł</b></div> }
              } @else { <b>{{ p.price | number:'1.2-2' }} zł</b> }
            </td>
            <td class="muted">
              @if (p.unitOptions && p.unitOptions.length > 1) { @for (o of p.unitOptions; track o.unit) { <div>{{ o.unit }}</div> } }
              @else { {{ p.unit }} }
            </td>
            <td><label class="avail"><input type="checkbox" [checked]="p.isAvailable" (change)="toggleAvailability(p)"
              [attr.aria-label]="'Dostępność: ' + p.name" />{{ p.isAvailable ? 'Dostępny' : 'Niedostępny' }}</label></td>
            <td class="right"><button class="btn ghost sm" (click)="changePrice(p)">Zmień cenę</button></td>
          </tr>
        }
        @if (shown().length === 0) { <tr><td colspan="6" class="muted pad">{{ products.length ? 'Brak produktów dla wybranych filtrów.' : 'Brak produktów — dodaj pierwszy albo zaimportuj plik.' }}</td></tr> }
      </tbody>
    </table>
    @if (filtered().length > limit) { <div class="muted pad">Pokazano {{ limit }} z {{ filtered().length }} — zawęź wyszukiwanie.</div> }
  </div>
  }
  `,
})
export class CatalogComponent {
  private api = inject(Api);
  storeId = input<string>('');

  categories: CategoryDto[] = [];
  platformCategories: PlatformCategoryDto[] = [];
  products: ProductDto[] = [];
  newCategory = '';
  newCategoryPlatform = '';
  savedCategory: string | null = null;
  np: { name: string; price: number; unit: string; categoryId?: string } = { name: '', price: 0, unit: 'szt', categoryId: undefined };
  /// Dodatkowe jednostki (poza bazową) — gdy niepuste, klient wybiera jednostkę.
  extraUnits: { unit: string; price: number }[] = [];

  importText: string | null = null;
  importFileName = '';
  importReport: ImportReport | null = null;
  importing = false;
  exporting = false;

  constructor() {
    effect(() => { const id = this.storeId(); if (id) { this.load(); this.clearImport(); } });
  }

  isLocation() { return this.api.isLocation(this.storeId()); }

  // ---------- Widok S04 ----------
  panel: '' | 'add' | 'categories' = '';
  q = ''; cat = ''; avail = '';
  readonly limit = 300;
  toggle(p: 'add' | 'categories') { this.panel = this.panel === p ? '' : p; }
  hasLocations() { return this.api.childrenOf(this.storeId()).length > 0; }
  storeName() { return this.api.node(this.storeId())?.name ?? ''; }
  filtered(): ProductDto[] {
    const q = this.q.trim().toLowerCase();
    return this.products.filter(p =>
      (!q || p.name.toLowerCase().includes(q)) &&
      (!this.cat || (this.cat === '-' ? !p.categoryId : p.categoryId === this.cat)) &&
      (!this.avail || (this.avail === 'on') === p.isAvailable));
  }
  shown() { return this.filtered().slice(0, this.limit); }
  img(p: ProductDto) { return (p as ProductDto & { imageUrl?: string }).imageUrl || ''; }
  plural(n: number, one: string, few: string, many: string) {
    return n === 1 ? one : (n % 10 >= 2 && n % 10 <= 4 && (n % 100 < 12 || n % 100 > 14)) ? few : many;
  }

  load() {
    const id = this.storeId();
    if (this.isLocation()) { this.categories = []; this.products = []; return; }
    this.api.getPublic<CategoryDto[]>(`/catalog/stores/${id}/categories`).subscribe(c => this.categories = c);
    this.api.getPublic<PlatformCategoryDto[]>(`/catalog/platform-categories`).subscribe(p => this.platformCategories = p);
    this.api.getPublic<ProductDto[]>(`/catalog/stores/${id}/products`).subscribe(p => this.products = p);
  }

  addCategory() {
    if (!this.newCategory.trim()) return;
    this.api.post(`/catalog/stores/${this.storeId()}/categories`, {
      name: this.newCategory, sortOrder: this.categories.length, platformCategoryKey: this.newCategoryPlatform || null,
    }).subscribe({ next: () => { this.newCategory = ''; this.newCategoryPlatform = ''; this.load(); }, error: e => alert(err(e)) });
  }

  /** Przypina kategorię sklepu do wspólnej kategorii aplikacji (pusty = odepnij). */
  setPlatform(c: CategoryDto, key: string) {
    this.api.put<CategoryDto>(`/catalog/categories/${c.id}/platform-category`, { key: key || null }).subscribe({
      next: r => {
        c.platformCategoryKey = r.platformCategoryKey ?? null;
        this.savedCategory = c.id;
        setTimeout(() => { if (this.savedCategory === c.id) this.savedCategory = null; }, 1500);
      },
      error: e => { alert(err(e)); this.load(); },
    });
  }

  addUnitRow() { this.extraUnits.push({ unit: '', price: 0 }); }
  removeUnit(i: number) { this.extraUnits.splice(i, 1); }

  addProduct() {
    if (!this.np.name.trim()) return;
    const body: any = { ...this.np };
    const extras = this.extraUnits
      .filter(u => u.unit.trim() && Number(u.price) >= 0)
      .map(u => ({ unit: u.unit.trim(), price: Number(u.price) }));
    if (extras.length) {
      // Pierwsza opcja = jednostka bazowa; reszta to dodatkowe (klient wybiera).
      body.unitOptions = [{ unit: (this.np.unit || 'szt').trim(), price: Number(this.np.price) }, ...extras];
    }
    this.api.post(`/catalog/stores/${this.storeId()}/products`, body)
      .subscribe({ next: () => { this.np = { name: '', price: 0, unit: 'szt', categoryId: undefined }; this.extraUnits = []; this.load(); }, error: e => alert(err(e)) });
  }

  toggleAvailability(p: ProductDto) {
    this.api.patch(`/catalog/products/${p.id}`, { isAvailable: !p.isAvailable })
      .subscribe({ next: () => this.load(), error: e => alert(err(e)) });
  }

  changePrice(p: ProductDto) {
    const val = prompt(`Nowa cena dla "${p.name}"`, String(p.price));
    if (val === null) return;
    const price = Number(val.replace(',', '.'));
    if (Number.isNaN(price)) { alert('Nieprawidłowa cena'); return; }
    this.api.patch(`/catalog/products/${p.id}`, { price }).subscribe({ next: () => this.load(), error: e => alert(err(e)) });
  }

  categoryName(id?: string) { return this.categories.find(c => c.id === id)?.name ?? '—'; }

  // ---------- Import z pliku ----------

  onFile(ev: Event) {
    const input = ev.target as HTMLInputElement;
    const file = input.files?.[0];
    this.importReport = null;
    if (!file) { this.importText = null; this.importFileName = ''; return; }
    this.importFileName = file.name;
    const reader = new FileReader();
    reader.onload = () => { this.importText = decodeCsv(reader.result as ArrayBuffer); };
    reader.onerror = () => { alert('Nie udało się odczytać pliku.'); this.clearImport(); };
    reader.readAsArrayBuffer(file);
    input.value = ''; // pozwól wybrać ten sam plik ponownie
  }

  preview() { this.send(false); }
  confirmImport() { this.send(true); }

  private send(commit: boolean) {
    if (!this.importText) return;
    this.importing = true;
    this.api.post<ImportReport>(`/catalog/stores/${this.storeId()}/products/import?commit=${commit}`, { content: this.importText })
      .subscribe({
        next: r => {
          this.importReport = r;
          this.importing = false;
          if (commit) { this.load(); }
        },
        error: e => { this.importing = false; alert(err(e)); },
      });
  }

  clearImport() { this.importText = null; this.importFileName = ''; this.importReport = null; }

  exportCsv() {
    this.exporting = true;
    this.api.getBlob(`/catalog/stores/${this.storeId()}/products/export`).subscribe({
      next: blob => {
        this.exporting = false;
        const url = URL.createObjectURL(blob);
        const a = document.createElement('a');
        a.href = url; a.download = `asortyment-${new Date().toISOString().slice(0, 10)}.csv`;
        a.click();
        URL.revokeObjectURL(url);
      },
      error: e => { this.exporting = false; alert(err(e)); },
    });
  }

  rowStatus(action: string) {
    return action === 'nowy' ? 'Completed' : action === 'aktualizacja' ? 'Processing' : 'Cancelled';
  }

  downloadTemplate() {
    const csv = [
      'nazwa;kategoria;cena;jednostka;dostepny',
      'Chleb żytni;Pieczywo;6,00;szt;tak',
      'Mleko 2%;Nabiał;3,49;szt;tak',
      'Jabłka;Owoce i warzywa;4,99;kg;tak',
      'Sok pomarańczowy 1L;Napoje;6,49;szt;nie',
    ].join('\r\n');
    const blob = new Blob(['﻿' + csv], { type: 'text/csv;charset=utf-8' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url; a.download = 'asortyment-import-szablon.csv';
    a.click();
    URL.revokeObjectURL(url);
  }
}

function err(e: any): string { return 'Błąd: ' + (e?.error?.detail ?? e?.message ?? 'nieznany'); }
