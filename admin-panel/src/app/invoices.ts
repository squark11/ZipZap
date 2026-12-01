import { Component, inject, OnInit } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { RouterLink } from '@angular/router';
import { Api, StoreDto } from './api';
import { ConfigModalComponent } from './config-modal';

interface InvoiceRow {
  storeId: string; storeName: string; city: string; isActive: boolean;
  plan: string; basis: string; orderCount: number; total: number;
  /** Zamówienia testowe pilotażu (bez opłat), lokalizacje sieci, prowizja sklepu (plan B). */
  testOrders?: number; locations?: number; commissionRate?: number;
}
interface InvoicesResp {
  period: string; currency: string; unitFee: number; grandTotal: number; stores: InvoiceRow[];
}

@Component({
  selector: 'app-invoices',
  imports: [CommonModule, FormsModule, ConfigModalComponent, RouterLink],
  template: `
  <div class="page-head">
    <div><h1>Rozliczenia</h1><div class="muted" style="font-size:13px">Faktury Dowózka.pl dla sklepów — klienci płacą bezpośrednio sklepom.</div></div>
    <div class="controls">
      <label class="muted" for="im" style="font-size:12px">Miesiąc</label>
      <input id="im" type="month" [(ngModel)]="month" (ngModelChange)="load()" />
      <button class="btn ghost sm" [disabled]="!data" (click)="exportCsv()">Eksportuj CSV</button>
      <button class="btn ghost sm" (click)="load()">Odśwież</button>
    </div>
  </div>

  @if (data) {
    <div class="sum">
      <div><span class="muted">Rozliczane zamówienia</span><b>{{ sum('orderCount') }}</b><small class="muted">{{ monthLabel() }}</small></div>
      <div><span class="muted">Zamówienia testowe</span><b>{{ sum('testOrders') }}</b><small class="muted">pilotaż W1 — bez opłat</small></div>
      <div><span class="muted">Do zafakturowania</span><b>{{ data.grandTotal | number:'1.2-2' }} {{ data.currency }}</b><small class="muted">{{ monthLabel() }}</small></div>
    </div>

    <div class="card">
      <table>
        <thead><tr><th>Sklep</th><th>Plan</th><th class="right">Rozliczane</th><th class="right">Testowe</th><th>Stawka</th><th class="right">Kwota</th><th>Stan</th></tr></thead>
        <tbody>
          @for (r of data.stores; track r.storeId) {
            <tr class="clickable" (click)="open(r)">
              <td>
                <strong>{{ r.storeName }}</strong>
                <div class="muted" style="font-size:12px">{{ r.locations ? ('sieć · ' + r.locations + ' ' + loc(r.locations)) : r.city }}</div>
                @if (!r.isActive) { <span class="pill" data-status="Cancelled">ukryty</span> }
              </td>
              <td>{{ r.plan === 'A' ? 'A — dostawa Dowózka.pl' : 'B — prowizja' }}</td>
              <td class="right">{{ r.orderCount }}</td>
              <td class="right">{{ r.testOrders ?? 0 }}</td>
              <td>{{ rate(r) }}</td>
              <td class="right"><b>{{ r.total | number:'1.2-2' }} {{ data.currency }}</b></td>
              <td><span class="pill" [attr.data-status]="state(r).tone">{{ state(r).label }}</span></td>
            </tr>
          }
          @if (data.stores.length === 0) { <tr><td colspan="7" class="muted pad">Brak sklepów.</td></tr> }
        </tbody>
      </table>
    </div>
    <p class="note">Plan <b>A</b>: Dowózka.pl dowozi, sklep płaci stałą kwotę za dostarczone zamówienie. Plan <b>B</b>: sklep dowozi sam, Dowózka.pl pobiera prowizję.
      Zamówienia testowe pilotażu nie są rozliczane. Klient płaci bramką sklepu — Dowózka.pl fakturuje sklep za usługę (nie jest płatnikiem).</p>
  } @else {
    <p class="muted">Ładowanie faktur…</p>
  }

  <app-config-modal [open]="!!selected" [title]="selected ? 'Faktura — ' + selected.storeName : ''"
      [showFooter]="false" (close)="selected = null">
    @if (selected && data) {
      <div class="kv">
        <div><span>Sklep</span><b>{{ selected.storeName }}</b></div>
        <div><span>Miasto</span><b>{{ selected.city }}</b></div>
        <div><span>Status konta</span><b [style.color]="selected.isActive ? '#128040' : '#B4232A'">{{ selected.isActive ? 'aktywny' : 'nieaktywny' }}</b></div>
        <div><span>NIP</span><b>{{ store?.nip || '—' }}</b></div>
        <div><span>Adres</span><b>{{ store?.address || '—' }}</b></div>
        <div><span>Telefon</span><b>{{ store?.phone || '—' }}</b></div>
        <div><span>Plan</span><b>Plan {{ selected.plan }} ({{ selected.basis === 'delivery' ? 'za dostawę' : 'prowizja' }})</b></div>
        <div><span>Okres</span><b>{{ data.period }}</b></div>
      </div>

      <div class="calc">
        <div class="crow"><span>{{ selected.basis === 'delivery' ? 'Liczba dostaw' : 'Zamówień z prowizją' }}</span><b>{{ selected.orderCount }}</b></div>
        @if (selected.plan === 'A') {
          <div class="crow"><span>Opłata za dostawę</span><b>{{ data.unitFee | number:'1.2-2' }} {{ data.currency }}</b></div>
          <div class="crow"><span>{{ selected.orderCount }} × {{ data.unitFee | number:'1.2-2' }}</span><b>{{ selected.total | number:'1.2-2' }} {{ data.currency }}</b></div>
        } @else {
          <div class="crow"><span>Suma prowizji</span><b>{{ selected.total | number:'1.2-2' }} {{ data.currency }}</b></div>
        }
        <div class="crow total"><span>Do zapłaty (Dowózka.pl → sklep)</span><b>{{ selected.total | number:'1.2-2' }} {{ data.currency }}</b></div>
      </div>

      <div style="margin-top:16px;display:flex;gap:10px;flex-wrap:wrap">
        <a class="btn ghost sm" routerLink="/stores" (click)="selected = null" style="text-decoration:none">Przejdź do sklepu →</a>
        @if (store?.phone) { <a class="btn ghost sm" [href]="'tel:' + store!.phone" style="text-decoration:none">Zadzwoń</a> }
      </div>
      <p class="note" style="margin-top:14px">Faktura naliczana automatycznie na koniec okresu. Klient płaci bramką sklepu — kwota powyżej to opłata sklepu za usługę Dowózka.pl.</p>
    }
  </app-config-modal>
  `,
  styles: [`
    input[type=month]{ border:1px solid #E5E7EB; border-radius:8px; padding:7px 10px; font-size:14px; }
    input[type=month]:focus{ outline:none; border-color:#14B9BA; }
    .sum{ display:flex; flex-wrap:wrap; gap:14px; margin-bottom:16px; }
    .sum>div{ background:#fff; border:1px solid #E5E7EB; border-radius:12px; padding:14px 18px; display:flex; flex-direction:column; min-width:190px; }
    .sum span{ font-size:12px; } .sum b{ font-size:20px; color:#0F2A2A; } .sum small{ font-size:12px; }
    .right{ text-align:right; }
    .note{ margin-top:14px; background:#F1F3F5; color:#6B7280; padding:10px 12px; border-radius:8px; font-size:13px; }
    tr.clickable{ cursor:pointer; }
    tr.clickable:hover td{ background:#F7FBFB; }
    .kv{ display:grid; grid-template-columns:1fr 1fr; gap:12px 20px; margin-bottom:16px; }
    @media (max-width:520px){ .kv{ grid-template-columns:1fr; } }
    .kv > div{ display:flex; flex-direction:column; }
    .kv span{ font-size:12px; color:#6B7280; } .kv b{ color:#0F2A2A; word-break:break-word; }
    .calc{ border:1px solid #EAEEF0; border-radius:10px; overflow:hidden; }
    .crow{ display:flex; justify-content:space-between; align-items:center; padding:10px 14px; border-bottom:1px solid #EEF0F3; font-size:14px; }
    .crow:last-child{ border-bottom:0; }
    .crow span{ color:#6B7280; } .crow b{ color:#0F2A2A; }
    .crow.total{ background:#EAF9F9; } .crow.total b{ color:#0C7D7E; font-size:16px; }
  `],
})
export class InvoicesComponent implements OnInit {
  private api = inject(Api);
  data: InvoicesResp | null = null;
  month = new Date().toISOString().slice(0, 7);
  selected: InvoiceRow | null = null;
  store: StoreDto | null = null;

  ngOnInit() { this.load(); }

  load() {
    this.api.get<InvoicesResp>(`/admin/invoices?month=${this.month}`).subscribe({
      next: d => this.data = d,
      error: () => this.data = null,
    });
  }

  sum(k: 'orderCount' | 'testOrders') { return (this.data?.stores ?? []).reduce((s, r) => s + (r[k] ?? 0), 0); }
  monthLabel() {
    const [y, m] = (this.data?.period ?? this.month).split('-').map(Number);
    return new Date(y, m - 1, 1).toLocaleDateString('pl-PL', { month: 'long', year: 'numeric' });
  }
  loc(n: number) { return n === 1 ? 'lokalizacja' : (n % 10 >= 2 && n % 10 <= 4 && (n % 100 < 12 || n % 100 > 14)) ? 'lokalizacje' : 'lokalizacji'; }
  rate(r: InvoiceRow) {
    if (!this.data) return '—';
    return r.plan === 'A'
      ? `${this.data.unitFee.toLocaleString('pl-PL', { minimumFractionDigits: 2 })} ${this.data.currency} / dostawa`
      : `${((r.commissionRate ?? 0) * 100).toLocaleString('pl-PL', { maximumFractionDigits: 1 })}% prowizji`;
  }
  /** Stan rozliczenia za miesiąc: kwota do faktury, sam pilotaż (testowe, bez opłat) albo brak zamówień. */
  state(r: InvoiceRow): { label: string; tone: string } {
    if (r.total > 0) return { label: 'Do zafakturowania', tone: 'Placed' };
    if ((r.testOrders ?? 0) > 0) return { label: 'Pilotaż — nie rozliczamy', tone: 'Picking' };
    return { label: 'Brak zamówień', tone: '' };
  }

  /** CSV dla księgowości (separator „;”, przecinek dziesiętny — Excel w polskich ustawieniach). */
  exportCsv() {
    if (!this.data) return;
    const q = (v: string) => `"${v.replace(/"/g, '""')}"`;
    const n = (v: number) => v.toFixed(2).replace('.', ',');
    const head = ['Miesiąc', 'Sklep', 'Miasto', 'Lokalizacje', 'Plan', 'Rozliczane', 'Testowe', 'Stawka', 'Kwota', 'Waluta', 'Stan'];
    const lines = [head.join(';')];
    for (const r of this.data.stores) {
      lines.push([this.data.period, q(r.storeName), q(r.city), r.locations ?? 0, r.plan, r.orderCount, r.testOrders ?? 0,
        q(this.rate(r)), n(r.total), this.data.currency, q(this.state(r).label)].join(';'));
    }
    const blob = new Blob([String.fromCharCode(0xFEFF) + lines.join(String.fromCharCode(13, 10))], { type: 'text/csv;charset=utf-8' });
    const a = document.createElement('a');
    a.href = URL.createObjectURL(blob); a.download = `rozliczenia-${this.data.period}.csv`; a.click();
    setTimeout(() => URL.revokeObjectURL(a.href), 1000);
  }

  open(r: InvoiceRow) {
    this.selected = r;
    this.store = null;
    // Dociągamy dane sklepu (NIP/adres/telefon) do widoku faktury.
    this.api.getPublic<StoreDto>(`/catalog/stores/${r.storeId}`).subscribe({
      next: s => { if (this.selected?.storeId === r.storeId) this.store = s; },
      error: () => this.store = null,
    });
  }
}
