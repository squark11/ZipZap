import { Component, effect, inject, input } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { DomSanitizer, SafeHtml } from '@angular/platform-browser';
import { firstValueFrom } from 'rxjs';
import * as QRCodeNS from 'qrcode';
import { Api, StoreDto } from './api';
import { MAX_QR_LABELS, isRootAppUrl, qrSource, storeQrUrl } from './store-qr';

const QRCode: {
  toString(text: string, opts?: unknown): Promise<string>;
  toDataURL(text: string, opts?: unknown): Promise<string>;
} = (QRCodeNS as any).default ?? (QRCodeNS as any);

interface EntrySource { source: string; count: number; }
interface EntryStats { total: number; days: number; bySource: EntrySource[]; registeredQrSources?: string[]; }

/**
 * Administrator sklepu: kody QR (makieta S08). Każde miejsce (kasa, witryna, ulotka…) ma własny kod prowadzący
 * do oferty w aplikacji i osobny licznik wejść — sama liczba wejść, bez danych osób. Etykieta miejsca jest
 * rejestrowana na serwerze (limit {@link MAX_QR_LABELS}), zanim kod opuści panel.
 */
@Component({
  selector: 'app-qr-codes',
  imports: [CommonModule, FormsModule],
  styles: [`
    .grid { display:grid; grid-template-columns:minmax(0,1.4fr) minmax(0,1fr); gap:16px; align-items:start; }
    @media (max-width: 1000px) { .grid { grid-template-columns:1fr; } }
    .tbl { background:#fff; border:1px solid var(--border); border-radius:16px; overflow-x:auto; }
    table { width:100%; border-collapse:collapse; }
    th { text-align:left; font-size:11.5px; letter-spacing:.05em; text-transform:uppercase; color:var(--muted); padding:12px 14px; border-bottom:1px solid var(--border); }
    td { padding:12px 14px; border-bottom:1px solid var(--border); font-size:14px; }
    tr.row { cursor:pointer; } tr.row:hover td { background:#F6F8FB; } tr.sel td { background:rgba(20,185,186,.08); }
    .mono { font-family:'JetBrains Mono',ui-monospace,monospace; font-size:12px; color:#3A3F4B; word-break:break-all; }
    .num { text-align:right; font-variant-numeric:tabular-nums; font-weight:600; }
    .note { background:rgba(20,185,186,.08); color:var(--zz-orange-600); border-radius:12px; padding:10px 14px; font-size:13px; margin-top:12px; }
    .card2 { background:#fff; border:1px solid var(--border); border-radius:16px; padding:18px 20px; }
    .qr { width:220px; height:220px; margin:0 auto; } .qr :is(svg) { width:100%; height:100%; display:block; }
    .cap { text-align:center; font-weight:600; margin-top:8px; }
    .row2 { display:flex; gap:8px; flex-wrap:wrap; margin-top:14px; }
    .lbl { display:block; font-size:13px; font-weight:600; color:#3A3F4B; margin:16px 0 6px; }
    input { border:1px solid var(--border); border-radius:10px; padding:9px 11px; font:inherit; font-size:14px; width:100%; box-sizing:border-box; }
    .muted2 { color:var(--muted); font-size:12.5px; }
    .missing { background:#FFF8EB; border:1px solid #F7D9B9; color:#6B3E09; border-radius:10px; padding:10px 14px; font-size:13px; }
    .err { background:#FEECEC; color:#B4232A; border-radius:8px; padding:8px 10px; font-size:13px; margin-top:10px; }
  `],
  template: `
  <div class="page-head">
    <div><h1>Kody QR</h1>
      <div class="muted" style="font-size:13px">Kod prowadzi klienta prosto do oferty {{ store?.name || 'sklepu' }} w aplikacji — bez instalowania.
        Każde miejsce ma osobny licznik wejść.</div></div>
    <div class="controls"><button class="btn ghost sm" (click)="load()">Odśwież</button></div>
  </div>

  @if (!loaded) { <div class="muted">Ładowanie…</div> }
  @else if (!appUrl) {
    <div class="missing">Adres aplikacji klienta nie jest jeszcze ustawiony, więc nie da się wygenerować kodów QR.
      Administrator serwisu ustawia go w <b>Konfiguracja → Aplikacja klienta i kody QR</b>.</div>
  } @else if (!rootOk) {
    <div class="missing">Adres aplikacji <code>{{ appUrl }}</code> zawiera ścieżkę — aplikacja działa tylko w katalogu głównym (sub)domeny. Popraw adres w Konfiguracji.</div>
  } @else if (!store) { <div class="muted">Nie udało się pobrać danych sklepu.</div> }
  @else {
    <div class="grid">
      <div>
        <div class="tbl">
          <table>
            <thead><tr><th>Miejsce</th><th>Adres w kodzie</th><th class="num">Wejścia ({{ stats?.days ?? 30 }} dni)</th></tr></thead>
            <tbody>
              @for (p of places(); track p) {
                <tr class="row" [class.sel]="p === selected" (click)="select(p)">
                  <td><b>{{ placeName(p) }}</b></td>
                  <td class="mono">/s/{{ store.slug }}?src={{ p }}</td>
                  <td class="num">{{ count(p) }}</td>
                </tr>
              }
            </tbody>
          </table>
        </div>
        <div class="note">Licznik zapisuje tylko liczbę wejść z danego kodu — bez danych osób.</div>
      </div>

      <div class="card2">
        <div class="qr" [innerHTML]="svg" [attr.aria-label]="'Kod QR: ' + placeName(selected)"></div>
        <div class="cap">{{ placeName(selected) }} — {{ store.name }}</div>
        <div class="muted2" style="text-align:center">Wydruk: SVG do plakatu albo PNG.</div>
        <div class="row2">
          <button class="btn sm" [disabled]="busy" (click)="downloadPng()">PNG</button>
          <button class="btn primary sm" [disabled]="busy" (click)="downloadSvg()">SVG do druku</button>
          <button class="btn ghost sm" [disabled]="busy" (click)="copy()">{{ copied ? '✓ Skopiowano' : 'Kopiuj link' }}</button>
          <button class="btn ghost sm" [disabled]="busy" (click)="open()">Otwórz</button>
        </div>
        <label class="lbl" for="np">Nowe miejsce</label>
        <input id="np" [(ngModel)]="newPlace" maxlength="37" placeholder="np. lada z pieczywem" />
        <div class="row2" style="margin-top:10px;align-items:center">
          <button class="btn ghost sm" [disabled]="busy || !newPlace.trim() || registered.length >= maxLabels" (click)="addPlace()">Utwórz kod</button>
          <span class="muted2">{{ registered.length }}/{{ maxLabels }} miejsc</span>
        </div>
        @if (error) { <div class="err">{{ error }}</div> }
      </div>
    </div>
  }
  `,
})
export class QrCodesComponent {
  private api = inject(Api);
  private san = inject(DomSanitizer);
  storeId = input<string>('');

  loaded = false;
  appUrl: string | null = null;
  store: StoreDto | null = null;
  stats: EntryStats | null = null;
  registered: string[] = [];
  selected = 'qr';
  svg: SafeHtml | null = null;
  newPlace = '';
  busy = false;
  copied = false;
  error = '';
  readonly maxLabels = MAX_QR_LABELS;

  constructor() {
    effect(() => { if (this.storeId()) this.load(); });
  }

  get rootOk() { return !!this.appUrl && isRootAppUrl(this.appUrl); }
  places() { return ['qr', ...this.registered.filter(r => r !== 'qr')]; }
  count(p: string) { return this.stats?.bySource.find(s => s.source === p)?.count ?? 0; }
  placeName(p: string) {
    if (p === 'qr') return 'Ogólny';
    const t = p.slice(3).replace(/-/g, ' ');
    return t.charAt(0).toUpperCase() + t.slice(1);
  }
  private url(p = this.selected) { return storeQrUrl(this.appUrl!, this.store!.slug, p); }

  load() {
    const id = this.storeId();
    this.loaded = false; this.error = '';
    this.api.getPublic<{ customerAppUrl?: string | null }>('/config/public').subscribe({
      next: c => {
        this.appUrl = c.customerAppUrl || null;
        this.api.getPublic<StoreDto>(`/catalog/stores/${id}`).subscribe({
          next: s => { this.store = s; this.loaded = true; this.render(); },
          error: () => { this.store = null; this.loaded = true; },
        });
      },
      error: () => { this.appUrl = null; this.loaded = true; },
    });
    this.api.get<EntryStats>(`/catalog/stores/${id}/entries?days=30`).subscribe({
      next: s => { this.stats = s; this.registered = s.registeredQrSources ?? []; },
      error: () => this.stats = null,
    });
  }

  select(p: string) { this.selected = p; this.error = ''; this.render(); }

  render() {
    if (!this.rootOk || !this.store) return;
    let href = '';
    try { href = this.url(); } catch { this.svg = null; return; }
    QRCode.toString(href, { type: 'svg', margin: 2, errorCorrectionLevel: 'M' })
      .then(svg => this.svg = this.san.bypassSecurityTrustHtml(svg)).catch(() => this.svg = null);
  }

  /** Nowe miejsce: etykieta rejestrowana na serwerze, potem od razu wybrana do podglądu i wydruku. */
  async addPlace() {
    const src = qrSource(this.newPlace);
    if (src === 'qr') { this.error = 'Podaj nazwę miejsca (litery lub cyfry).'; return; }
    if (await this.register(src)) { this.newPlace = ''; this.select(src); }
  }

  private async register(src: string): Promise<boolean> {
    this.error = '';
    if (src === 'qr' || this.registered.includes(src)) return true;
    this.busy = true;
    try {
      const r = await firstValueFrom(this.api.post<{ registeredQrSources: string[] }>(`/catalog/stores/${this.store!.id}/qr-sources`, { source: src }));
      this.registered = r.registeredQrSources ?? [];
      return true;
    } catch (e: any) {
      this.error = e?.error?.detail ?? 'Nie udało się zarejestrować miejsca — spróbuj ponownie.';
      return false;
    } finally { this.busy = false; }
  }

  private fileName(ext: string) {
    return `dowozka-qr-${this.store?.slug ?? 'sklep'}${this.selected === 'qr' ? '' : '-' + this.selected.slice(3)}.${ext}`;
  }

  async downloadSvg() {
    if (!await this.register(this.selected)) return;
    const svg = await QRCode.toString(this.url(), { type: 'svg', margin: 4, errorCorrectionLevel: 'M' });
    this.save(URL.createObjectURL(new Blob([svg], { type: 'image/svg+xml' })), this.fileName('svg'), true);
  }

  async downloadPng() {
    if (!await this.register(this.selected)) return;
    this.save(await QRCode.toDataURL(this.url(), { width: 1200, margin: 4, errorCorrectionLevel: 'M' }), this.fileName('png'), false);
  }

  async open() { if (await this.register(this.selected)) window.open(this.url(), '_blank', 'noopener'); }

  async copy() {
    if (!await this.register(this.selected)) return;
    navigator.clipboard?.writeText(this.url()).then(() => { this.copied = true; setTimeout(() => this.copied = false, 1500); }).catch(() => {});
  }

  private save(href: string, name: string, revoke: boolean) {
    const a = document.createElement('a');
    a.href = href; a.download = name;
    document.body.appendChild(a); a.click(); a.remove();
    if (revoke) setTimeout(() => URL.revokeObjectURL(href), 1000);
  }
}
