import { Component, inject, OnInit } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { Api, StoreTreeNode, TeamMemberDto } from './api';
import { ConfigModalComponent } from './config-modal';

interface AdminUser {
  id: string;
  email: string;
  fullName: string;
  phone?: string;
  isActive: boolean;
  isEmailVerified: boolean;
  roles: string;
  createdAtUtc: string;
  /** Role z zakresem: sklep albo null (platforma — np. kurier Dowózka.pl). */
  scopes?: { role: string; storeId?: string | null }[];
}

@Component({
  selector: 'app-users',
  imports: [CommonModule, FormsModule, ConfigModalComponent],
  template: `
  <div class="page-head">
    <div><h1>Użytkownicy i role</h1>
      <div class="muted" style="font-size:13px">Jedna osoba może mieć kilka ról — np. administrator platformy jest też kurierem Dowózka.pl.</div></div>
    <div class="controls">
      <input class="search-in" placeholder="Szukaj (e-mail, imię)…" [(ngModel)]="q" aria-label="Szukaj użytkownika" />
      <button class="btn ghost sm" (click)="load()">Odśwież</button>
    </div>
  </div>

  <div class="tabs">
    @for (t of tabs; track t.key) {
      <button class="tab" [class.on]="tab === t.key" (click)="tab = t.key">{{ t.label }} <b>{{ countTab(t.key) }}</b></button>
    }
  </div>

  <div class="ugrid">
    <div class="card">
      <table>
        <thead><tr><th>Osoba</th><th>Rola i zakres</th><th>Konto</th><th>Utworzono</th><th></th></tr></thead>
        <tbody>
          @for (u of filtered; track u.id) {
            <tr class="rowlink" (click)="open(u)">
              <td><strong class="link">{{ u.fullName || '—' }}</strong><div class="muted" style="font-size:12px">{{ u.email }}@if (u.isEmailVerified) { <span style="color:#128040"> ✓</span> }</div></td>
              <td>@for (r of roleRows(u); track $index) {
                <div class="rr"><span class="rpill" [attr.data-role]="r.role">{{ roleName(r.role) }}</span>@if (r.where) { <span class="muted" style="font-size:12.5px">{{ r.where }}</span> }</div>
              } @empty { <span class="muted">—</span> }</td>
              <td><span class="pill" [attr.data-status]="u.isActive ? 'Completed' : 'Cancelled'">{{ u.isActive ? 'Aktywne' : 'Nieaktywne' }}</span></td>
              <td class="muted">{{ u.createdAtUtc | date:'dd.MM.yyyy' }}</td>
              <td class="right"><button class="btn ghost sm" (click)="$event.stopPropagation(); open(u)">Szczegóły</button></td>
            </tr>
          }
          @if (filtered.length === 0) { <tr><td colspan="5" class="muted pad">Brak użytkowników.</td></tr> }
        </tbody>
      </table>
    </div>

    <aside>
      <h2 class="ph2">Dostawcy do weryfikacji</h2>
      @for (d of pending; track d.id) {
        <div class="card pcard">
          <div class="pwho"><span class="pav">{{ (d.fullName || d.email).charAt(0).toUpperCase() }}</span>
            <div><b>{{ d.fullName }}</b><div class="muted" style="font-size:12.5px">{{ d.email }} · {{ d.phone || 'bez telefonu' }}</div></div></div>
          <label class="muted" style="font-size:12px;font-weight:600;display:block;margin:12px 0 5px" [attr.for]="'as-' + d.id">Przypisz do</label>
          <select [id]="'as-' + d.id" [(ngModel)]="assign[d.id]" class="psel">
            <option value="">— wybierz —</option>
            <option value="__platform__">Dowózka.pl (kurier platformy)</option>
            @for (s of tree; track s.id) { <option [value]="s.id">{{ s.parentStoreId ? '↳ ' : '' }}{{ s.name }} — własny dostawca</option> }
          </select>
          <button class="btn primary sm" style="margin-top:10px" [disabled]="!assign[d.id] || busyDriver === d.id" (click)="approve(d)">
            {{ busyDriver === d.id ? 'Zatwierdzam…' : 'Zatwierdź' }}</button>
        </div>
      } @empty { <div class="card pad muted" style="font-size:13.5px">Nikt nie czeka na weryfikację.</div> }
    </aside>
  </div>
  @if (error) { <p class="warn">{{ error }}</p> }

  <!-- Szczegóły użytkownika -->
  <app-config-modal [open]="!!selected" [title]="selected?.fullName || selected?.email || 'Użytkownik'"
      [showFooter]="false" (close)="selected = null">
    @if (selected; as u) {
      <div class="kv">
        <div><span>E-mail</span><b>{{ u.email }}</b></div>
        <div><span>Telefon</span><b>{{ u.phone || '—' }}</b></div>
        <div><span>Role</span><b>{{ rolesLabel(u.roles) }}</b></div>
        <div><span>E-mail potwierdzony</span><b [style.color]="u.isEmailVerified ? '#128040' : '#6B7280'">{{ u.isEmailVerified ? 'tak' : 'nie' }}</b></div>
        <div><span>Konto</span><b [style.color]="u.isActive ? '#128040' : '#B4232A'">{{ u.isActive ? 'aktywne' : 'nieaktywne' }}</b></div>
        <div><span>Utworzono</span><b>{{ u.createdAtUtc | date:'yyyy-MM-dd HH:mm' }}</b></div>
      </div>

      <div class="act" style="display:flex;gap:10px;flex-wrap:wrap">
        <button class="btn" [class.primary]="!u.isActive" (click)="toggle(u)" [disabled]="busy">
          {{ u.isActive ? 'Dezaktywuj konto' : 'Aktywuj konto' }}
        </button>
        <button class="btn ghost sm" style="color:#B4232A" (click)="flag(u)">⚑ Zgłoś naruszenie</button>
      </div>

      <div class="rolebox">
        <label class="lbl">Nadaj rolę</label>
        <div style="display:flex;gap:10px;flex-wrap:wrap">
          <select [(ngModel)]="newRole">
            <option value="Admin">Administrator serwisu</option>
            <option value="StoreAdmin">Administrator sklepu</option>
            <option value="StoreEmployee">Pracownik sklepu</option>
            <option value="Driver">Kurier Dowózka.pl (odbiory ze wszystkich sklepów)</option>
            <option value="Customer">Klient</option>
            <option value="Tester">Tester pilotażu (zamówienia testowe bez opłaty)</option>
          </select>
          <button class="btn ghost sm" (click)="assignRole(u)" [disabled]="busy">Nadaj rolę</button>
        </div>
        <p class="note">Nadanie roli nie usuwa istniejących — konto może mieć kilka ról. Zmiana zadziała po ponownym zalogowaniu użytkownika.
          Kurier nadany tutaj nie jest przypisany do sklepu — odbiera zakupy ze wszystkich sklepów (także administrator, który sam jeździ).</p>
      </div>
      @if (modalError) { <p class="warn">{{ modalError }}</p> }
    }
  </app-config-modal>
  `,
  styles: [`
    .tabs { display:flex; gap:8px; flex-wrap:wrap; margin-bottom:14px; }
    .tab { background:#fff; border:1px solid #E5E7EB; border-radius:999px; padding:7px 13px; font-weight:600; font-size:13px; cursor:pointer; }
    .tab b { margin-left:4px; color:#6B7280; } .tab.on { border-color:#14B9BA; color:#0C7D7E; background:rgba(20,185,186,.08); }
    .ugrid { display:grid; grid-template-columns:minmax(0,1fr) 340px; gap:18px; align-items:start; }
    @media (max-width: 1100px) { .ugrid { grid-template-columns:1fr; } }
    .rr { display:flex; align-items:center; gap:8px; flex-wrap:wrap; margin:2px 0; }
    .rpill { font-size:12px; font-weight:700; padding:2px 9px; border-radius:999px; background:#EEF2F8; color:#374151; }
    .rpill[data-role="StoreAdmin"] { background:rgba(20,185,186,.14); color:#0C7D7E; }
    .rpill[data-role="StoreEmployee"] { background:#EAF1FE; color:#2563EB; }
    .rpill[data-role="Driver"] { background:#FFF3EA; color:#C2560A; }
    .rpill[data-role="Admin"] { background:#F3E8FF; color:#7E22CE; }
    .ph2 { font-size:16px; margin:0 0 10px; }
    .pcard { padding:16px 18px; margin-bottom:12px; }
    .pwho { display:flex; align-items:center; gap:12px; }
    .pav { width:40px; height:40px; border-radius:50%; background:#E7F7F7; color:#0C7D7E; display:grid; place-items:center; font-weight:700; flex:none; }
    .psel { width:100%; border:1px solid #E5E7EB; border-radius:8px; padding:8px 10px; font-size:14px; background:#fff; }
    .search-in { border:1px solid #E5E7EB; border-radius:8px; padding:8px 11px; font-size:14px; min-width:230px; }
    .search-in:focus { outline:none; border-color:#14B9BA; }
    .warn { margin-top:12px; background:#FEECEC; color:#B4232A; padding:10px 12px; border-radius:8px; font-size:13px; }
    .rowlink { cursor:pointer; transition:background .12s; }
    .rowlink:hover { background:#f4faf9; }
    .rowlink:hover .link { color:#0C7D7E; }
    .link { color:#0F2A2A; }
    .right { text-align:right; } .chev { color:#9aa8a8; font-size:18px; }
    .kv { display:grid; grid-template-columns:1fr 1fr; gap:12px 20px; }
    @media (max-width:520px){ .kv { grid-template-columns:1fr; } }
    .kv > div { display:flex; flex-direction:column; }
    .kv span { font-size:12px; color:#6B7280; } .kv b { color:#0F2A2A; }
    .act { margin:18px 0 6px; }
    .rolebox { border-top:1px solid #eef0f3; margin-top:16px; padding-top:14px; }
    .lbl { display:block; font-size:13px; font-weight:600; color:#3A3F4B; margin:0 0 8px; }
    select { border:1px solid #E5E7EB; border-radius:8px; padding:9px 11px; font-size:14px; background:#fff; }
    .note { background:#F1F3F5; color:#6B7280; padding:10px 12px; border-radius:8px; font-size:12.5px; margin-top:12px; }
  `],
})
export class UsersComponent implements OnInit {
  private api = inject(Api);
  users: AdminUser[] = [];
  q = '';
  busy = false;
  error = '';
  selected: AdminUser | null = null;
  newRole = 'StoreAdmin';
  modalError = '';

  ngOnInit() { this.load(); }

  // ---------- Widok A07 ----------
  tab = 'all';
  readonly tabs = [
    { key: 'all', label: 'Wszyscy' }, { key: 'stores', label: 'Sklepy' }, { key: 'drivers', label: 'Dostawcy' },
    { key: 'customers', label: 'Klienci' }, { key: 'admins', label: 'Administratorzy' },
  ];
  tree: StoreTreeNode[] = [];
  pending: TeamMemberDto[] = [];
  assign: Record<string, string> = {};
  busyDriver = '';

  private has(u: AdminUser, ...roles: string[]) { return (u.roles || '').split(',').map(r => r.trim()).some(r => roles.includes(r)); }
  private inTab(u: AdminUser, t: string) {
    return t === 'all' || (t === 'stores' && this.has(u, 'StoreAdmin', 'StoreEmployee')) || (t === 'drivers' && this.has(u, 'Driver'))
      || (t === 'customers' && this.has(u, 'Customer', 'Tester')) || (t === 'admins' && this.has(u, 'Admin'));
  }
  countTab(t: string) { return this.users.filter(u => this.inTab(u, t)).length; }

  roleName(r: string) { return this.rolesLabel(r); }
  /** Rola z zakresem: nazwa sklepu (sieć: „Rapacz Market · 4 lok.”) albo „Dowózka.pl” dla kuriera platformy. */
  roleRows(u: AdminUser): { role: string; where: string }[] {
    const scopes = u.scopes?.length ? u.scopes : (u.roles || '').split(',').map(r => ({ role: r.trim(), storeId: null }));
    const byRole = new Map<string, string[]>();
    for (const sc of scopes) {
      if (!sc.role) continue;
      const list = byRole.get(sc.role) ?? [];
      // Driver bez sklepu na nieaktywnym koncie = zgłoszenie z formularza, jeszcze nie kurier platformy.
      const where = sc.storeId ? this.storeLabel(sc.storeId)
        : sc.role === 'Driver' ? (u.isActive ? 'Dowózka.pl' : 'zgłoszenie — czeka na weryfikację') : '';
      if (where && !list.includes(where)) list.push(where);
      byRole.set(sc.role, list);
    }
    return [...byRole.entries()].map(([role, w]) => ({ role, where: w.join(', ') }));
  }
  private storeLabel(id: string) {
    const n = this.tree.find(s => s.id === id);
    if (!n) return 'sklep';
    const kids = this.tree.filter(s => s.parentStoreId === id).length;
    return kids ? `${n.name} · ${kids} lok.` : n.name;
  }

  approve(d: TeamMemberDto) {
    const choice = this.assign[d.id];
    if (!choice) return;
    this.busyDriver = d.id;
    this.api.post(`/admin/drivers/${d.id}/approve`, { storeId: choice === '__platform__' ? null : choice }).subscribe({
      next: () => { this.busyDriver = ''; delete this.assign[d.id]; this.load(); },
      error: e => { this.busyDriver = ''; this.error = 'Nie udało się zatwierdzić: ' + (e?.error?.detail ?? 'błąd'); },
    });
  }

  get filtered(): AdminUser[] {
    const q = this.q.trim().toLowerCase();
    const inTab = this.users.filter(u => this.inTab(u, this.tab));
    if (!q) return inTab;
    return inTab.filter(u =>
      (u.email || '').toLowerCase().includes(q) ||
      (u.fullName || '').toLowerCase().includes(q) ||
      (u.roles || '').toLowerCase().includes(q));
  }

  open(u: AdminUser) { this.selected = u; this.modalError = ''; this.newRole = 'StoreAdmin'; }

  load() {
    this.error = '';
    this.api.get<StoreTreeNode[]>('/catalog/admin/store-tree').subscribe({ next: t => this.tree = t, error: () => this.tree = [] });
    this.api.get<TeamMemberDto[]>('/admin/drivers/pending').subscribe({
      next: d => { this.pending = d; for (const x of d) this.assign[x.id] ??= ''; }, error: () => this.pending = [] });
    this.api.get<AdminUser[]>('/admin/users').subscribe({
      next: u => {
        this.users = u;
        if (this.selected) this.selected = u.find(x => x.id === this.selected!.id) ?? null;
      },
      error: e => this.error = 'Nie udało się pobrać użytkowników: ' + (e?.error?.detail ?? 'błąd'),
    });
  }

  rolesLabel(roles: string): string {
    return (roles || '')
      .split(',').map(r => r.trim())
      .map(r => r === 'Admin' ? 'Administrator serwisu'
        : r === 'StoreAdmin' ? 'Administrator sklepu'
        : r === 'StoreEmployee' ? 'Pracownik sklepu'
        : r === 'Driver' ? 'Dostawca'
        : r === 'Customer' ? 'Klient'
        : r === 'Tester' ? 'Tester pilotażu' : r)
      .filter(Boolean).join(', ');
  }

  toggle(u: AdminUser) {
    this.busy = true; this.modalError = '';
    const value = !u.isActive;
    this.api.post(`/admin/users/${u.id}/active?value=${value}`, {}).subscribe({
      next: () => { u.isActive = value; this.busy = false; },
      error: e => { this.busy = false; this.modalError = 'Nie udało się zmienić statusu: ' + (e?.error?.detail ?? 'błąd'); },
    });
  }

  assignRole(u: AdminUser) {
    this.busy = true; this.modalError = '';
    this.api.post(`/identity/admin/users/${u.id}/role`, { role: this.newRole }).subscribe({
      next: () => { this.busy = false; this.load(); },
      error: e => { this.busy = false; this.modalError = 'Nie udało się nadać roli: ' + (e?.error?.detail ?? 'błąd'); },
    });
  }

  flag(u: AdminUser) {
    const label = u.fullName || u.email;
    const note = prompt(`Zgłoś naruszenie regulaminu — użytkownik „${label}".\nOpisz naruszenie:`, '');
    if (note === null || !note.trim()) return;
    const sev = (prompt('Waga naruszenia: low / medium / high', 'medium') ?? 'medium').trim().toLowerCase();
    const cat = (prompt('Kategoria: regulamin / platnosci / tresci / dostawa / inne', 'regulamin') ?? 'regulamin').trim().toLowerCase();
    this.api.post('/identity/admin/compliance', {
      subjectType: 'user', subjectId: u.id, subjectLabel: label, category: cat, severity: sev, note: note.trim(),
    }).subscribe({
      next: () => alert('Zgłoszono. Zobacz w module „Nadzór".'),
      error: e => { this.modalError = 'Nie udało się zgłosić: ' + (e?.error?.detail ?? 'błąd'); },
    });
  }
}
