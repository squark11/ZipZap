import { Component, computed, effect, inject, input } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { forkJoin, from, of } from 'rxjs';
import { catchError, concatMap, map, toArray } from 'rxjs/operators';
import { Api, TeamMemberDto } from './api';

/** Członek zespołu z nazwą sklepu/lokalizacji (lista łączy witrynę sieci i jej lokalizacje). */
interface TeamRow extends TeamMemberDto { storeName: string; }

/** Jedna osoba w jednej roli — z listą miejsc, w których ją ma. */
interface TeamGroup { id: string; fullName: string; email: string; role: string; isActive: boolean; places: TeamRow[]; }

/**
 * Zespół sklepu (panel czterech ról, etap 2): administrator sklepu sam dodaje pracowników i administratorów,
 * w sieci — do wybranych lokalizacji. Kierowców weryfikuje i przypisuje Dowózka.pl (tu tylko podgląd).
 */
@Component({
  selector: 'app-team',
  imports: [CommonModule, FormsModule],
  styles: [`
    .rolebadge { display:inline-block; padding:3px 10px; border-radius:999px; font-size:12px; font-weight:600; }
    .role-admin { background:#E6F7F7; color:#097778; }
    .role-emp { background:#EFF6FF; color:#1D4ED8; }
    .role-drv { background:#FFF1CC; color:#7A4E00; }
    .grid { display:grid; grid-template-columns: minmax(0,1.6fr) minmax(300px,1fr); gap:18px; align-items:start; }
    @media (max-width: 1000px) { .grid { grid-template-columns: 1fr; } }
    .roles { display:flex; flex-direction:column; gap:8px; }
    .rolecard { display:flex; gap:12px; align-items:flex-start; padding:12px 14px; border:1px solid #E3EBEB; border-radius:14px; cursor:pointer; }
    .rolecard.on { border-color:#097778; background:#E6F7F7; }
    .rolecard input { margin-top:3px; accent-color:#097778; }
    .rolecard b { display:block; font-size:14px; }
    .rolecard span { font-size:13px; color:#5B6675; line-height:1.4; }
    .locs { display:flex; flex-wrap:wrap; gap:8px; }
    .loc { display:inline-flex; align-items:center; gap:8px; min-height:40px; padding:0 12px; border:1px solid #E3EBEB; border-radius:999px; font-size:14px; }
    .loc input { accent-color:#097778; }
    .chips { display:flex; flex-wrap:wrap; gap:6px; }
    .chip { display:inline-flex; align-items:center; gap:4px; background:#F3F8F8; border:1px solid #E3EBEB; border-radius:999px; padding:2px 4px 2px 10px; font-size:12.5px; }
    .chip button { border:0; background:none; cursor:pointer; color:#5B6675; width:26px; height:26px; border-radius:50%; font-size:15px; line-height:1; }
    .chip button:hover { background:#FDECEC; color:#B91C1C; }
    .field { display:flex; flex-direction:column; gap:6px; margin-bottom:12px; }
    .field label { font-size:13px; font-weight:600; }
    .msg-ok { background:#E9F7EE; color:#15803D; border-radius:12px; padding:10px 12px; font-size:13.5px; margin-top:10px; }
    .msg-err { background:#FDECEC; color:#B91C1C; border-radius:12px; padding:10px 12px; font-size:13.5px; margin-top:10px; }
    h2 { font-size:17px; margin:0 0 12px; }
  `],
  template: `
  <div class="page-head">
    <h1>Zespół</h1>
    <div class="controls"><button class="btn ghost sm" (click)="load()">Odśwież</button></div>
  </div>

  <div class="grid">
    <div class="card">
      @if (loading) { <div class="pad muted">Ładowanie…</div> }
      @else {
        <div style="overflow-x:auto">
        <table>
          <thead><tr><th>Osoba</th><th>Rola</th><th>{{ scope().length > 1 ? 'Lokalizacje' : 'Sklep' }}</th><th>Konto</th><th></th></tr></thead>
          <tbody>
            @for (g of groups; track g.id + g.role) {
              <tr>
                <td><strong>{{ g.fullName }}</strong><br><span class="muted mono">{{ g.email }}</span></td>
                <td><span class="rolebadge" [class]="roleClass(g.role)">{{ roleLabel(g.role) }}</span></td>
                <td>
                  <div class="chips">
                    @for (m of g.places; track m.storeId) {
                      <span class="chip">{{ m.storeName }}
                        @if (g.role !== 'Driver') {
                          <button type="button" [attr.aria-label]="'Usuń ' + g.fullName + ' z: ' + m.storeName" (click)="remove(m)" [disabled]="busy">×</button>
                        }
                      </span>
                    }
                  </div>
                  @if (g.role === 'Driver') { <span class="muted" style="font-size:12px">dostawców przypisuje Dowózka.pl</span> }
                </td>
                <td><span class="pill" [attr.data-status]="g.isActive ? 'Completed' : 'Cancelled'">{{ g.isActive ? 'Aktywne' : 'Zablokowane' }}</span></td>
                <td>
                  @if (api.isAdmin()) {
                    <button class="btn ghost sm" (click)="toggleActive(g.places[0])" [disabled]="busy">{{ g.isActive ? 'Zablokuj konto' : 'Odblokuj konto' }}</button>
                  }
                </td>
              </tr>
            }
            @if (team.length === 0) { <tr><td colspan="5" class="muted pad">Nikt poza Tobą nie ma jeszcze dostępu do tego sklepu.</td></tr> }
          </tbody>
        </table>
        </div>
      }
      @if (listMsg) { <div class="pad" style="padding-top:0"><div class="msg-err">{{ listMsg }}</div></div> }
    </div>

    <div class="card pad">
      <h2>Dodaj osobę</h2>
      <div class="field"><label for="tn">Imię i nazwisko</label><input id="tn" [(ngModel)]="nu.fullName" placeholder="np. Anna Kowalska" /></div>
      <div class="field"><label for="te">E-mail</label><input id="te" type="email" [(ngModel)]="nu.email" placeholder="adres e-mail osoby" /></div>
      <div class="field"><label for="tp">Telefon (opcjonalnie)</label><input id="tp" [(ngModel)]="nu.phone" placeholder="600 100 200" /></div>
      <div class="field"><label for="tpw">Hasło początkowe</label>
        <input id="tpw" type="password" [(ngModel)]="nu.password" placeholder="min. 6 znaków" autocomplete="new-password" />
        <span class="muted" style="font-size:12px">Tylko dla nowego konta — przekaż je osobie; po zalogowaniu może je zmienić. Istniejące konto dostanie dostęp bez zmiany hasła.</span></div>

      <fieldset style="border:0;margin:0 0 12px;padding:0">
        <legend style="font-size:13px;font-weight:600;margin-bottom:8px">Rola</legend>
        <div class="roles">
          <label class="rolecard" [class.on]="nu.role === 'StoreEmployee'">
            <input type="radio" name="trole" value="StoreEmployee" [(ngModel)]="nu.role" />
            <div><b>Pracownik sklepu</b><span>Potwierdza i kompletuje zamówienia, pakuje je i wydaje kurierowi.</span></div>
          </label>
          <label class="rolecard" [class.on]="nu.role === 'StoreAdmin'">
            <input type="radio" name="trole" value="StoreAdmin" [(ngModel)]="nu.role" />
            <div><b>Administrator sklepu</b><span>Wszystko, co pracownik, oraz oferta, lokalizacje, strefy i terminy, zespół, płatności i dokumenty.</span></div>
          </label>
        </div>
      </fieldset>

      @if (scope().length > 1) {
        <div style="font-size:13px;font-weight:600;margin-bottom:8px">Lokalizacje</div>
        <div class="locs" style="margin-bottom:14px">
          @for (s of scope(); track s.id) {
            <label class="loc"><input type="checkbox" [checked]="picked.has(s.id)" (change)="togglePick(s.id)" />{{ s.name }}</label>
          }
        </div>
      }

      <button class="btn primary" style="width:100%" (click)="add()" [disabled]="busy">Dodaj do zespołu</button>
      @if (okMsg) { <div class="msg-ok" role="status">{{ okMsg }}</div> }
      @if (errMsg) { <div class="msg-err" role="alert">{{ errMsg }}</div> }
    </div>
  </div>
  `,
})
export class TeamComponent {
  readonly api = inject(Api);
  storeId = input<string>('');

  team: TeamRow[] = [];
  groups: TeamGroup[] = [];
  loading = false;
  busy = false;
  okMsg = '';
  errMsg = '';
  listMsg = '';
  picked = new Set<string>();
  nu = { role: 'StoreEmployee', fullName: '', email: '', phone: '', password: '' };

  /** Sklep z nagłówka; w witrynie sieci — także jej lokalizacje (zespół pracuje w lokalizacjach). */
  readonly scope = computed(() => {
    const id = this.storeId();
    const self = this.api.node(id);
    const base = { id, name: self?.name ?? 'Ten sklep' };
    return [base, ...this.api.childrenOf(id).map(c => ({ id: c.id, name: c.name }))];
  });

  constructor() {
    effect(() => {
      const id = this.storeId();
      if (!id) return;
      this.picked = new Set([id]);
      this.load();
    });
  }

  load() {
    this.loading = true;
    this.listMsg = '';
    const stores = this.scope();
    forkJoin(stores.map(s => this.api.get<TeamMemberDto[]>(`/stores/${s.id}/team`).pipe(
      map(list => list.map(m => ({ ...m, storeName: s.name }) as TeamRow)),
      catchError(() => of(null)),
    ))).subscribe(parts => {
      this.loading = false;
      if (parts.every(p => p === null)) { this.team = []; this.groups = []; this.listMsg = 'Nie udało się wczytać zespołu. Spróbuj odświeżyć.'; return; }
      this.team = parts.flatMap(p => p ?? []).sort((a, b) => a.fullName.localeCompare(b.fullName));
      const byKey = new Map<string, TeamGroup>();
      for (const m of this.team) {
        const key = m.id + '|' + m.role;
        const g = byKey.get(key) ?? { id: m.id, fullName: m.fullName, email: m.email, role: m.role, isActive: m.isActive, places: [] };
        g.places.push(m); byKey.set(key, g);
      }
      const order = (r: string) => (r === 'StoreAdmin' ? 0 : r === 'StoreEmployee' ? 1 : 2);
      this.groups = [...byKey.values()].sort((a, b) => order(a.role) - order(b.role) || a.fullName.localeCompare(b.fullName));
    });
  }

  togglePick(id: string) {
    const next = new Set(this.picked);
    next.has(id) ? next.delete(id) : next.add(id);
    this.picked = next;
  }

  add() {
    this.okMsg = ''; this.errMsg = '';
    if (!this.nu.fullName.trim() || !this.nu.email.trim()) { this.errMsg = 'Podaj imię i nazwisko oraz e-mail.'; return; }
    const targets = this.scope().filter(s => this.picked.has(s.id));
    if (targets.length === 0) { this.errMsg = 'Wybierz co najmniej jedną lokalizację.'; return; }
    const body = {
      email: this.nu.email.trim(), fullName: this.nu.fullName.trim(), phone: this.nu.phone.trim() || null,
      password: this.nu.password || null, role: this.nu.role,
    };
    this.busy = true;
    // Kolejno: pierwsze wywołanie zakłada konto (z hasłem), kolejne tylko dodają rolę w następnych lokalizacjach.
    from(targets).pipe(
      concatMap(t => this.api.post<TeamMemberDto>(`/stores/${t.id}/team`, body).pipe(map(() => t.name))),
      toArray(),
    ).subscribe({
      next: names => {
        this.busy = false;
        this.okMsg = `Dodano: ${body.fullName} — ${this.roleLabel(body.role).toLowerCase()} (${names.join(', ')}).`;
        this.nu = { role: this.nu.role, fullName: '', email: '', phone: '', password: '' };
        this.load();
      },
      error: e => { this.busy = false; this.errMsg = detail(e, 'Nie udało się dodać osoby.'); this.load(); },
    });
  }

  remove(m: TeamRow) {
    if (!confirm(`Usunąć ${m.fullName} (${this.roleLabel(m.role).toLowerCase()}) z: ${m.storeName}?`)) return;
    this.busy = true; this.okMsg = ''; this.errMsg = '';
    this.api.delete(`/stores/${m.storeId}/team/${m.id}?role=${m.role}`).subscribe({
      next: () => { this.busy = false; this.okMsg = `Usunięto: ${m.fullName} (${m.storeName}).`; this.load(); },
      error: e => { this.busy = false; this.errMsg = detail(e, 'Nie udało się usunąć osoby.'); },
    });
  }

  toggleActive(m: TeamRow) {
    this.busy = true;
    this.api.post(`/identity/admin/users/${m.id}/active`, { isActive: !m.isActive }).subscribe({
      next: () => { this.busy = false; this.load(); },
      error: e => { this.busy = false; this.errMsg = detail(e, 'Nie udało się zmienić konta.'); },
    });
  }

  roleLabel(role: string): string {
    return role === 'Driver' ? 'Dostawca' : role === 'StoreAdmin' ? 'Administrator sklepu' : role === 'StoreEmployee' ? 'Pracownik sklepu' : role;
  }

  roleClass(role: string): string {
    return role === 'Driver' ? 'rolebadge role-drv' : role === 'StoreAdmin' ? 'rolebadge role-admin' : 'rolebadge role-emp';
  }
}

function detail(e: any, fallback: string): string { return e?.error?.detail ?? fallback; }
