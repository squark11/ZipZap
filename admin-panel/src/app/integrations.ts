import { Component, effect, inject, input } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { Api } from './api';

export interface StoreIntegrationStatus {
  provider: string;
  merchantId?: string;
  posId?: string;
  sandbox: boolean;
  hasApiKey: boolean;
  hasCrcKey: boolean;
}

export interface StoreLegal {
  termsUrl?: string;
  privacyUrl?: string;
  gdprUrl?: string;
  requiresAcceptance: boolean;
}

/**
 * Administrator sklepu: płatności i dokumenty (makieta S07). Klient płaci bezpośrednio sklepowi — bramka sklepu
 * (sekrety szyfrowane, nigdy nie pokazywane z powrotem), rozliczenie sklepu z Dowózka.pl (plan, faktura miesięczna)
 * oraz dokumenty, które klient akceptuje przy zamówieniu.
 */
@Component({
  selector: 'app-integrations',
  imports: [CommonModule, FormsModule],
  template: `
  <div class="page-head">
    <div><h1>Płatności i dokumenty</h1>
      <div class="muted" style="font-size:13px">Klient płaci bezpośrednio sklepowi. Dowózka.pl nie przechowuje pieniędzy klientów.</div></div>
    <div class="controls"><button class="btn ghost sm" (click)="reload()">Odśwież</button></div>
  </div>

  <div class="grid">
    <div>
      <section class="card pad sec">
        <h2>Bramka płatności sklepu
          <span class="state" [class.on]="!!status?.provider">{{ status?.provider ? 'Podłączona · ' + providerName(status!.provider) : 'Niepodłączona' }}</span></h2>
        <p class="muted">@if (testMode) { W pilotażu zamówienia są testowe i nikt nie płaci w aplikacji — bramkę możesz podłączyć później. }
          Dane dostępowe zapisujemy zaszyfrowane i nie wyświetlamy ich ponownie — puste pole = bez zmian.</p>
        <label class="lbl" for="prov">Dostawca</label>
        <select id="prov" name="prov" [(ngModel)]="form.provider">
          <option value="">— brak —</option>
          <option value="przelewy24">Przelewy24</option>
          <option value="stripe">Stripe</option>
        </select>
        <div class="grid2">
          <div><label class="lbl" for="mid">Identyfikator sprzedawcy (Merchant ID)</label><input id="mid" name="mid" [(ngModel)]="form.merchantId" placeholder="z panelu bramki" /></div>
          <div><label class="lbl" for="pos">POS ID</label><input id="pos" name="pos" [(ngModel)]="form.posId" /></div>
        </div>
        <div class="grid2">
          <div>
            <label class="lbl" for="ak">Klucz API @if (status?.hasApiKey) { <span class="set">• ustawiony</span> }</label>
            <input id="ak" type="password" name="ak" [(ngModel)]="form.apiKey" [placeholder]="status?.hasApiKey ? '•••••••• (bez zmian)' : 'wklej klucz'" autocomplete="off" />
          </div>
          <div>
            <label class="lbl" for="crc">Klucz CRC @if (status?.hasCrcKey) { <span class="set">• ustawiony</span> }</label>
            <input id="crc" type="password" name="crc" [(ngModel)]="form.crcKey" [placeholder]="status?.hasCrcKey ? '•••••••• (bez zmian)' : 'wklej CRC'" autocomplete="off" />
          </div>
        </div>
        <label class="chk"><input type="checkbox" name="sb" [(ngModel)]="form.sandbox" /> Tryb testowy bramki (sandbox)</label>
        <div class="row">
          <button class="btn primary" [disabled]="saving" (click)="save()">{{ saving ? 'Zapisuję…' : 'Zapisz połączenie' }}</button>
          @if (saved) { <span class="ok">✓ Zapisano</span> }
          @if (payError) { <span class="bad">{{ payError }}</span> }
        </div>
      </section>

      <section class="card pad sec">
        <h2>Rozliczenie z Dowózka.pl</h2>
        <div class="kv"><span>Plan</span><span>{{ planLabel }}</span></div>
        <div class="kv"><span>Faktura</span><span>raz w miesiącu</span></div>
        @if (testMode) { <div class="kv"><span>Okres pilotażu</span><span>bez opłat — zamówienia testowe</span></div> }
        <p class="muted" style="margin:10px 0 0">Szczegóły i kwoty — w zakładce „Rozliczenia”.</p>
      </section>
    </div>

    <section class="card pad sec">
      <h2>Dokumenty sklepu <span class="state" [class.on]="docsReady">{{ docsReady ? 'Ustawione' : 'Brak' }}</span></h2>
      <p class="muted">Klient akceptuje je przy składaniu zamówienia (jeśli włączysz zgodę). Podaj adresy dokumentów opublikowanych na stronie sklepu.</p>
      <label class="lbl" for="terms">Regulamin sklepu</label>
      <input id="terms" name="terms" [(ngModel)]="legal.termsUrl" placeholder="https://… (adres dokumentu)" />
      <label class="lbl" for="priv">Polityka prywatności</label>
      <input id="priv" name="priv" [(ngModel)]="legal.privacyUrl" placeholder="https://…" />
      <label class="lbl" for="gdpr">RODO / obowiązek informacyjny (opcjonalnie)</label>
      <input id="gdpr" name="gdpr" [(ngModel)]="legal.gdprUrl" placeholder="https://…" />
      <label class="chk"><input type="checkbox" name="reqacc" [(ngModel)]="legal.requiresAcceptance" /> Wymagaj akceptacji przy zamówieniu</label>
      @if (legal.requiresAcceptance) { <p class="muted" style="margin:8px 0 0">Przy włączonej zgodzie regulamin i polityka prywatności są obowiązkowe.</p> }
      <div class="row">
        <button class="btn primary" [disabled]="legalSaving" (click)="saveLegal()">{{ legalSaving ? 'Zapisuję…' : 'Zapisz' }}</button>
        @if (legalSaved) { <span class="ok">✓ Zapisano</span> }
        @if (legalError) { <span class="bad">{{ legalError }}</span> }
      </div>
    </section>
  </div>
  `,
  styles: [`
    .grid { display:grid; grid-template-columns:minmax(0,1fr) minmax(0,1fr); gap:16px; align-items:start; }
    @media (max-width: 1000px) { .grid { grid-template-columns:1fr; } }
    .sec { margin-bottom:16px; }
    .sec h2 { font-size:16px; margin:0 0 6px; display:flex; align-items:center; gap:10px; flex-wrap:wrap; }
    .sec p.muted { margin:0 0 4px; font-size:13px; }
    .state { font-size:12px; font-weight:700; padding:3px 10px; border-radius:999px; background:#EEF2F8; color:#4B5563; }
    .state.on { background:#E7F8EE; color:#15803D; }
    .set { font-size:12px; color:#128040; font-weight:600; }
    .lbl { display:block; font-size:13px; font-weight:600; color:#3A3F4B; margin:14px 0 6px; }
    input, select { border:1px solid #E5E7EB; border-radius:8px; padding:9px 11px; font-size:14px; width:100%; box-sizing:border-box; background:#fff; }
    input:focus, select:focus { outline:none; border-color:#14B9BA; }
    .grid2 { display:grid; grid-template-columns:1fr 1fr; gap:16px; }
    @media (max-width:560px){ .grid2 { grid-template-columns:1fr; } }
    .chk { display:flex; align-items:center; gap:8px; margin:16px 0 0; font-size:14px; }
    .chk input { width:auto; }
    .row { display:flex; align-items:center; gap:12px; flex-wrap:wrap; margin-top:16px; }
    .ok { color:#128040; font-size:13px; font-weight:600; }
    .bad { color:#B4232A; font-size:13px; }
    .kv { display:flex; justify-content:space-between; gap:12px; padding:8px 0; border-top:1px solid #EEF0F3; font-size:14px; }
    .kv span:first-child { color:#6B7280; } .kv span:last-child { font-weight:600; text-align:right; }
  `],
})
export class IntegrationsComponent {
  private api = inject(Api);
  storeId = input<string>('');

  status: StoreIntegrationStatus | null = null;
  form = { provider: '', merchantId: '', posId: '', sandbox: true, apiKey: '', crcKey: '' };
  saving = false;
  saved = false;
  payError = '';

  legal = { termsUrl: '', privacyUrl: '', gdprUrl: '', requiresAcceptance: false };
  legalSaving = false;
  legalSaved = false;
  legalError = '';

  planLabel = '—';
  testMode = false;

  constructor() {
    effect(() => { const id = this.storeId(); if (id) this.load(id); });
  }

  get docsReady(): boolean { return !!(this.legal.termsUrl.trim() && this.legal.privacyUrl.trim()); }
  reload() { const id = this.storeId(); if (id) this.load(id); }
  providerName(p: string) { return p === 'przelewy24' ? 'Przelewy24' : p === 'stripe' ? 'Stripe' : p; }

  load(id: string) {
    this.api.get<StoreIntegrationStatus>(`/payments/stores/${id}/integration`).subscribe({
      next: s => {
        this.status = s;
        this.form = { provider: s.provider || '', merchantId: s.merchantId || '', posId: s.posId || '', sandbox: s.sandbox, apiKey: '', crcKey: '' };
      },
      error: () => { this.status = null; },
    });
    this.api.get<StoreLegal>(`/stores/${id}/legal`).subscribe({
      next: l => this.legal = {
        termsUrl: l.termsUrl || '', privacyUrl: l.privacyUrl || '',
        gdprUrl: l.gdprUrl || '', requiresAcceptance: !!l.requiresAcceptance,
      },
      error: () => { /* brak konfiguracji = domyślne puste */ },
    });
    // Rozliczenia liczy witryna (w sieci — witryna sieci).
    const billingId = this.api.node(id)?.parentStoreId ?? id;
    this.api.get<{ plan: string }>(`/payments/stores/${billingId}/billing`).subscribe({
      next: b => this.planLabel = b.plan === 'B' ? 'B — sklep dowozi sam, prowizja od zamówień' : 'A — dostawę realizuje Dowózka.pl',
      error: () => this.planLabel = '—',
    });
    this.api.getPublic<{ paymentMode?: string }>('/config/public').subscribe({
      next: c => this.testMode = c.paymentMode === 'test', error: () => this.testMode = false,
    });
  }

  save() {
    const id = this.storeId();
    if (!id) return;
    this.saving = true; this.saved = false; this.payError = '';
    this.api.put<StoreIntegrationStatus>(`/payments/stores/${id}/integration`, this.form).subscribe({
      next: s => { this.status = s; this.form.apiKey = ''; this.form.crcKey = ''; this.saving = false; this.saved = true; setTimeout(() => this.saved = false, 2500); },
      error: e => { this.saving = false; this.payError = e?.error?.detail ?? 'Nie udało się zapisać połączenia.'; },
    });
  }

  saveLegal() {
    const id = this.storeId();
    if (!id) return;
    this.legalSaving = true; this.legalSaved = false; this.legalError = '';
    const body: StoreLegal = {
      termsUrl: this.legal.termsUrl.trim() || undefined,
      privacyUrl: this.legal.privacyUrl.trim() || undefined,
      gdprUrl: this.legal.gdprUrl.trim() || undefined,
      requiresAcceptance: this.legal.requiresAcceptance,
    };
    this.api.put<StoreLegal>(`/stores/${id}/legal`, body).subscribe({
      next: () => { this.legalSaving = false; this.legalSaved = true; setTimeout(() => this.legalSaved = false, 2500); },
      error: e => { this.legalSaving = false; this.legalError = e?.error?.detail ?? 'Nie udało się zapisać dokumentów.'; },
    });
  }
}
