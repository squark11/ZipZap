import { Component, computed, inject, signal } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { NavigationEnd, Router, RouterOutlet, RouterLink, RouterLinkActive } from '@angular/router';
import { Api, StoreDto, isTwoFactorChallenge } from './api';
import type { StoreTreeNode } from './api';
import { PANEL_MODULES } from './modules';
import { PasswordRecoveryComponent } from './password-recovery';
import { EmailVerificationComponent } from './email-verification';
import { VerifyEmailBannerComponent } from './verify-email-banner';

/** Publiczna strona resetu hasła (link z e-maila) — pokazywana także zalogowanym, zamiast powłoki panelu. */
const isResetPath = (url: string) => url.split(/[?#]/)[0] === '/reset-password';
/** Publiczna strona potwierdzenia adresu e-mail (link z e-maila po rejestracji) — jw. */
const isVerifyPath = (url: string) => url.split(/[?#]/)[0] === '/verify-email';

@Component({
  selector: 'app-root',
  imports: [CommonModule, FormsModule, RouterOutlet, RouterLink, RouterLinkActive, PasswordRecoveryComponent, EmailVerificationComponent,
    VerifyEmailBannerComponent],
  template: `
  @if (!api.isLoggedIn() || resetRoute() || verifyRoute()) {
    <div class="auth">
      <div class="auth-brand">
        <div class="logo">
          <svg viewBox="0 0 128 128" width="34" height="34" fill="none" stroke="#fff" stroke-width="9" stroke-linecap="round" stroke-linejoin="round" style="vertical-align:-7px;margin-right:6px">
            <path d="M18 30 H32 L46 86 H98"/><path d="M36 46 H108 L98 86"/>
            <circle cx="56" cy="103" r="7.5"/><circle cx="92" cy="103" r="7.5"/>
            <path d="M50 59 H86 V50 L112 65 L86 80 V71 H50 Z" fill="#fff" stroke="none"/>
          </svg>Dowózka<span class="zap">.pl</span></div>
        <h1>Zakupy z lokalnych sklepów z dostawą</h1>
        <p class="lead">Panel sprzedawcy do zarządzania zamówieniami, ofertą i dostawami — z jednego miejsca.</p>
        <ul class="points">
          <li><span class="dot">✓</span> Zamówienia i statusy w czasie rzeczywistym</li>
          <li><span class="dot">✓</span> Zarządzanie ofertą sklepu</li>
          <li><span class="dot">✓</span> Prowizje i dostawy pod kontrolą</li>
        </ul>
        <div class="mock"></div>
      </div>

      <div class="auth-form">
        <div class="auth-top">
          @if (verifyRoute()) {
            <span>{{ api.isLoggedIn() ? 'Jesteś zalogowany' : 'Masz konto w panelu?' }}</span>
            <button type="button" class="pill-cta" (click)="goLogin()">{{ api.isLoggedIn() ? 'Przejdź do panelu' : 'Zaloguj się' }}</button>
          } @else if (resetRoute() || authMode === 'forgot') {
            <span>Pamiętasz hasło?</span>
            <button type="button" class="pill-cta" (click)="goLogin()">Zaloguj się</button>
          } @else if (authMode === 'login') {
            <span>Nie masz konta?</span>
            <button type="button" class="pill-cta" (click)="setMode('store')">Zarejestruj się</button>
          } @else {
            <span>Masz już konto?</span>
            <button type="button" class="pill-cta" (click)="setMode('login')">Zaloguj się</button>
          }
        </div>
        <div class="auth-body">
          @if (resetRoute()) {
            <app-password-recovery mode="reset" (back)="goLogin()" />
          } @else if (verifyRoute()) {
            <app-email-verification [loggedIn]="api.isLoggedIn()" (back)="goLogin()" />
          } @else {
          @switch (authMode) {
            @case ('forgot') {
              <app-password-recovery mode="forgot" [initialEmail]="email" (back)="setMode('login')" />
            }
            @case ('login') {
              @if (twoFaToken) {
                <form class="auth-card" (ngSubmit)="completeTwoFactor()">
                  <h2>Weryfikacja dwuetapowa</h2>
                  <p class="hint" style="text-align:left;margin:0 0 16px">Wpisz 6-cyfrowy kod z aplikacji authenticator.</p>
                  <div class="field"><label>Kod 2FA</label><input name="twofa" [(ngModel)]="twoFaCode" inputmode="numeric" maxlength="6" autocomplete="one-time-code" required autofocus /></div>
                  <button class="btn-lg" type="submit" [disabled]="loading || twoFaCode.trim().length < 6">Potwierdź</button>
                  <button type="button" class="btn-lg ghost" (click)="cancelTwoFactor()">Wróć</button>
                  @if (error) { <p class="error">{{ error }}</p> }
                </form>
              } @else {
                <form class="auth-card" (ngSubmit)="login()">
                  <h2>Zaloguj się do panelu</h2>
                  <div class="field"><label>Login (e-mail)</label><input name="email" [(ngModel)]="email" type="email" required /></div>
                  <div class="field">
                    <div class="label-row"><label for="login-password">Hasło</label>
                      <button type="button" class="link-btn" (click)="setMode('forgot')">Nie pamiętasz hasła?</button></div>
                    <input id="login-password" name="password" [(ngModel)]="password" type="password" autocomplete="current-password" required /></div>
                  <button class="btn-lg" type="submit" [disabled]="loading">Zaloguj się</button>
                  @if (error) { <p class="error">{{ error }}</p> }
                  @if (isLocalDev) { <p class="hint">Domyślny admin (tylko lokalny dev): admin&#64;zipzap.local / Admin123!</p> }
                </form>
              }
            }
            @case ('store') {
              <form class="auth-card" (ngSubmit)="registerStore()">
                <h2>Załóż konto</h2>
                <div class="seg">
                  <button type="button" [class.active]="true" (click)="switchRegType('store')">
                    <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" style="vertical-align:-3px;margin-right:7px"><path d="M3 9l1.5-5h15L21 9M4 9h16v10a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V9zM4 9a2.5 2.5 0 0 0 5 0 2.5 2.5 0 0 0 5 0 2.5 2.5 0 0 0 5 0"/></svg>Sklep
                  </button>
                  <button type="button" (click)="switchRegType('driver')">
                    <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" style="vertical-align:-3px;margin-right:7px"><rect x="1" y="3" width="15" height="13" rx="1"/><path d="M16 8h4l3 3v5h-7V8z"/><circle cx="5.5" cy="18.5" r="2.5"/><circle cx="18.5" cy="18.5" r="2.5"/></svg>Dostawca
                  </button>
                </div>
                <p class="hint" style="margin:0 0 18px;text-align:left">Konto administratora sklepu — od razu przejdziesz do konfiguracji oferty i dostaw.</p>
                <div class="field"><label>Imię i nazwisko</label><input name="fullName" [(ngModel)]="fullName" required /></div>
                <div class="field"><label>E-mail</label><input name="email" [(ngModel)]="email" type="email" required /></div>
                <div class="field"><label>Telefon (opcjonalnie)</label><input name="phone" [(ngModel)]="phone" /></div>
                <div class="field"><label>Hasło (min. 6 znaków)</label><input name="password" [(ngModel)]="password" type="password" required /></div>
                <div class="field"><label>Powtórz hasło</label><input name="confirmPassword" [(ngModel)]="confirmPassword" type="password" required /></div>
                <div class="field"><label>Nazwa sklepu</label><input name="storeName" [(ngModel)]="storeName" required /></div>
                <div class="field"><label>NIP (10 cyfr)</label><input name="nip" [(ngModel)]="nip" inputmode="numeric" maxlength="13" required /></div>
                <div class="field"><label>Miasto</label><input name="city" [(ngModel)]="city" required /></div>
                <button class="btn-lg" type="submit" [disabled]="loading">Załóż sklep i zacznij</button>
                @if (error) { <p class="error">{{ error }}</p> }
              </form>
            }
            @case ('driver') {
              @if (driverDone) {
                <div class="auth-card">
                  <h2><svg viewBox="0 0 24 24" width="24" height="24" fill="none" stroke="#14b9ba" stroke-width="2.5" style="vertical-align:-4px;margin-right:8px"><circle cx="12" cy="12" r="10"/><path d="M8 12.5l2.5 2.5L16 9"/></svg>Zgłoszenie przyjęte</h2>
                  <p>{{ driverMsg }}</p>
                  <ol class="steps">
                    <li class="on"><b>Zgłoszenie wysłane</b><span>{{ driverSentAt | date:'dd.MM, HH:mm' }}</span></li>
                    <li><b>Weryfikacja przez Dowózka.pl</b><span>administrator sprawdzi dane i aktywuje konto</span></li>
                    <li><b>Przypisanie do kursów</b><span>po aktywacji zalogujesz się i zobaczysz swoją trasę</span></li>
                  </ol>
                  <button class="btn-lg" (click)="setMode('login')">Wróć do logowania</button>
                </div>
              } @else {
                <form class="auth-card" (ngSubmit)="registerDriver()">
                  <h2>Załóż konto</h2>
                  <div class="seg">
                    <button type="button" (click)="switchRegType('store')">
                      <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" style="vertical-align:-3px;margin-right:7px"><path d="M3 9l1.5-5h15L21 9M4 9h16v10a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V9zM4 9a2.5 2.5 0 0 0 5 0 2.5 2.5 0 0 0 5 0 2.5 2.5 0 0 0 5 0"/></svg>Sklep
                    </button>
                    <button type="button" [class.active]="true" (click)="switchRegType('driver')">
                      <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" style="vertical-align:-3px;margin-right:7px"><rect x="1" y="3" width="15" height="13" rx="1"/><path d="M16 8h4l3 3v5h-7V8z"/><circle cx="5.5" cy="18.5" r="2.5"/><circle cx="18.5" cy="18.5" r="2.5"/></svg>Dostawca
                    </button>
                  </div>
                  <p class="hint" style="margin:0 0 18px;text-align:left">Konto zostanie aktywowane po weryfikacji przez administratora serwisu.</p>
                  <div class="field"><label>Imię i nazwisko</label><input name="fullName" [(ngModel)]="fullName" required /></div>
                  <div class="field"><label>E-mail</label><input name="email" [(ngModel)]="email" type="email" required /></div>
                  <div class="field"><label>Telefon (opcjonalnie)</label><input name="phone" [(ngModel)]="phone" /></div>
                  <div class="field"><label>Hasło (min. 6 znaków)</label><input name="password" [(ngModel)]="password" type="password" required /></div>
                  <div class="field"><label>Powtórz hasło</label><input name="confirmPassword" [(ngModel)]="confirmPassword" type="password" required /></div>
                  <button class="btn-lg" type="submit" [disabled]="loading">Wyślij zgłoszenie</button>
                  @if (error) { <p class="error">{{ error }}</p> }
                </form>
              }
            }
          }
          }
        </div>
      </div>
    </div>
  } @else {
    <div class="app-shell">
      <aside class="rail">
        <div class="rail-logo">
          <svg viewBox="0 0 128 128" width="24" height="24" fill="none" stroke="#fff" stroke-width="10" stroke-linecap="round" stroke-linejoin="round">
            <path d="M18 30 H32 L46 86 H98"/><path d="M36 46 H108 L98 86"/>
            <circle cx="56" cy="103" r="7.5"/><circle cx="92" cy="103" r="7.5"/>
            <path d="M50 59 H86 V50 L112 65 L86 80 V71 H50 Z" fill="#fff" stroke="none"/>
          </svg>
        </div>
        @for (m of visibleModules(); track m.id) {
          <a class="rail-btn" [routerLink]="['/' + m.id]" routerLinkActive="active" queryParamsHandling="preserve">
            <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
              @switch (m.icon) {
                @case ('start') { <path d="M9 11l3 3L22 4"/><path d="M21 12v7a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h11"/> }
                @case ('dashboard') { <rect x="3" y="3" width="7" height="7" rx="1.5"/><rect x="14" y="3" width="7" height="7" rx="1.5"/><rect x="3" y="14" width="7" height="7" rx="1.5"/><rect x="14" y="14" width="7" height="7" rx="1.5"/> }
                @case ('orders') { <path d="M6 2h9l5 5v13a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2z"/><path d="M14 2v6h6M8 13h8M8 17h6"/> }
                @case ('rounds') { <path d="M6 7h12l-1 14H7L6 7z"/><path d="M9 7a3 3 0 0 1 6 0"/><path d="M9.5 13.5l2 2 3.5-3.5"/> }
                @case ('deliveries') { <rect x="1" y="3" width="15" height="13" rx="1"/><path d="M16 8h4l3 3v5h-7V8z"/><circle cx="5.5" cy="18.5" r="2.5"/><circle cx="18.5" cy="18.5" r="2.5"/> }
                @case ('qr') { <rect x="3" y="3" width="7" height="7" rx="1"/><rect x="14" y="3" width="7" height="7" rx="1"/><rect x="3" y="14" width="7" height="7" rx="1"/><path d="M14 14h3v3h-3zM20 14v.01M14 20h.01M17 20h4v-3"/> }
                @case ('today') { <path d="M3 11l9-7 9 7"/><path d="M5 10v10h14V10"/><path d="M10 20v-6h4v6"/> }
                @case ('handover') { <path d="M21 8l-9-5-9 5 9 5 9-5z"/><path d="M3 8v8l9 5 9-5V8"/><path d="M12 13v8"/><path d="M7.5 5.5l9 5"/> }
                @case ('catalog') { <path d="M20 7l-8-4-8 4 8 4 8-4z"/><path d="M4 7v10l8 4 8-4V7"/><path d="M12 11v10"/> }
                @case ('integrations') { <path d="M9 7H6a3 3 0 0 0 0 6h3M15 7h3a3 3 0 0 1 0 6h-3M8 10h8"/> }
                @case ('finance') { <rect x="2" y="5" width="20" height="14" rx="2"/><path d="M2 10h20M6 15h4"/> }
                @case ('team') { <path d="M17 21v-2a4 4 0 0 0-4-4H5a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M23 21v-2a4 4 0 0 0-3-3.87M16 3.13a4 4 0 0 1 0 7.75"/> }
                @case ('drivers') { <path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M16 11l2 2 4-4"/> }
                @case ('stores') { <path d="M3 9l1.5-5h15L21 9M4 9h16v10a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V9zM4 9a2.5 2.5 0 0 0 5 0 2.5 2.5 0 0 0 5 0 2.5 2.5 0 0 0 5 0"/> }
                @case ('stats') { <path d="M3 3v18h18"/><rect x="7" y="12" width="3" height="6" rx="1"/><rect x="12" y="8" width="3" height="10" rx="1"/><rect x="17" y="4" width="3" height="14" rx="1"/> }
                @case ('users') { <path d="M17 21v-2a4 4 0 0 0-4-4H5a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M23 21v-2a4 4 0 0 0-3-3.87M16 3.13a4 4 0 0 1 0 7.75"/> }
                @case ('support') { <circle cx="12" cy="12" r="9"/><circle cx="12" cy="12" r="3.5"/><path d="M5.6 5.6l3.1 3.1M15.3 15.3l3.1 3.1M18.4 5.6l-3.1 3.1M8.7 15.3l-3.1 3.1"/> }
                @case ('compliance') { <path d="M12 3l7 3v5c0 4.4-3 8.3-7 9.5-4-1.2-7-5.1-7-9.5V6z"/><path d="M9.2 12l1.9 1.9L15 9.9"/> }
                @case ('feedback') { <path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"/> }
                @case ('events') { <path d="M4 6h11M4 12h8M4 18h6"/><path d="M17 9a4 4 0 1 1-1.2 6.8"/><path d="M15 12.5l1 2.5 2.6-.8"/> }
                @case ('settings') { <circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 0 1-4 0v-.09a1.65 1.65 0 0 0-1-1.51 1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 0 1 0-4h.09a1.65 1.65 0 0 0 1.51-1 1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 0 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9c.2.61.76 1.05 1.42 1.09H21a2 2 0 0 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z"/> }
              }
            </svg>
            <span class="tip">{{ m.label }}</span>
          </a>
        }
        <div class="spacer"></div>
        <button class="rail-btn" (click)="logout()">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4"/><path d="M16 17l5-5-5-5M21 12H9"/></svg>
          <span class="tip">Wyloguj</span>
        </button>
      </aside>

      <div class="main">
        <div class="topbar">
          <div class="search">
            <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><circle cx="11" cy="11" r="7"/><path d="M21 21l-4-4"/></svg>
            <input placeholder="Szukaj zamówień (numer, klient)…" [ngModel]="search" (ngModelChange)="onSearchChange($event)" />
          </div>
          @if (stores.length && (api.isStoreStaff() || adminOnStoreSection() || (!api.isAdmin() && !api.isDriver()))) {
            <div class="store-select">
              <select [ngModel]="selectedStoreId" (ngModelChange)="onStoreChange($event)">
                @for (s of stores; track s.id) { <option [value]="s.id">{{ s.parentStoreId ? '↳ ' : '' }}{{ s.name }} — {{ s.city }}</option> }
              </select>
              @if (api.storeIds().length > 0) {
                <button class="btn ghost sm" style="margin-left:8px" [disabled]="addingLocation" (click)="addLocation()"
                  title="Dodaj lokalizację sieci (klient widzi jeden sklep, zamówienia trafiają do lokalizacji automatycznie)">+ Lokalizacja</button>
              }
            </div>
          }
          <div class="userchip">
            <div class="avatar">{{ initials }}</div>
            <div class="who"><b>{{ api.roleLabel() }}</b><span>{{ api.userEmail() }}</span></div>
          </div>
        </div>

        <div class="content">
          <app-verify-email-banner />
          <router-outlet></router-outlet>
        </div>
      </div>
    </div>
  }
  `,
})
export class App {
  protected api = inject(Api);
  private router = inject(Router);

  // Podpowiedź i wstępne wypełnienie domyślnym kontem TYLKO na lokalnym dev (nigdy na wdrożonym panelu).
  readonly isLocalDev = typeof location !== 'undefined'
    && (location.hostname === 'localhost' || location.hostname === '127.0.0.1');
  email = this.isLocalDev ? 'admin@zipzap.local' : '';
  password = this.isLocalDev ? 'Admin123!' : '';
  error = '';
  loading = false;
  search = '';

  // Rejestracja per-kanał (web): logowanie / „Załóż sklep" / „Zostań dostawcą" / odzyskiwanie hasła.
  authMode: 'login' | 'store' | 'driver' | 'forgot' = 'login';
  /** Strona resetu z linku e-mail (/reset-password) — ustalana od razu przy starcie, zanim router ruszy. */
  readonly resetRoute = signal(typeof location !== 'undefined' && isResetPath(location.pathname));
  /** Strona potwierdzenia adresu z linku e-mail (/verify-email) — jw. */
  readonly verifyRoute = signal(typeof location !== 'undefined' && isVerifyPath(location.pathname));

  constructor() {
    this.router.events.subscribe(e => {
      if (e instanceof NavigationEnd) {
        this.resetRoute.set(isResetPath(e.urlAfterRedirects));
        this.verifyRoute.set(isVerifyPath(e.urlAfterRedirects));
      }
    });
  }

  /** Z odzyskiwania hasła do formularza logowania (także z publicznych stron resetu i potwierdzenia e-mail). */
  goLogin() {
    const wasPublicPage = this.resetRoute() || this.verifyRoute();
    this.resetRoute.set(false);
    this.verifyRoute.set(false);
    this.setMode('login');
    if (wasPublicPage) this.router.navigateByUrl('/');
  }
  fullName = '';
  phone = '';
  storeName = '';
  city = '';
  nip = '';
  confirmPassword = '';
  driverDone = false;
  driverSentAt: Date | null = null;
  driverMsg = '';
  twoFaToken = '';
  twoFaCode = '';

  stores: StoreTreeNode[] = [];
  selectedStoreId = '';
  addingLocation = false;

  /// Moduły widoczne dla ról zalogowanego usera (nawigacja generowana z rejestru).
  readonly visibleModules = computed(() => PANEL_MODULES.filter(m => !m.hidden && this.api.hasAnyRole(m.roles)));

  get initials(): string {
    const e = this.api.userEmail();
    return e ? e.substring(0, 2).toUpperCase() : 'ZZ';
  }

  private defaultRoute(): string { return '/' + (this.visibleModules()[0]?.id ?? 'dashboard'); }

  /// Admin serwisu na sekcji per-sklep (np. rundy zakupowe) — potrzebuje przełącznika sklepu.
  adminOnStoreSection(): boolean {
    const path = this.router.url.split('?')[0].replace(/^\//, '');
    return PANEL_MODULES.some(m => m.id === path && m.storeScoped && m.roles.includes('Admin'));
  }

  login() {
    this.loading = true;
    this.error = '';
    this.api.login(this.email, this.password).subscribe({
      next: async (r) => {
        if (isTwoFactorChallenge(r)) { this.twoFaToken = r.twoFactorToken; this.twoFaCode = ''; this.loading = false; return; }
        this.loading = false; await this.router.navigateByUrl(this.defaultRoute()); this.loadStores();
      },
      error: () => { this.error = 'Nieprawidłowy e-mail lub hasło.'; this.loading = false; },
    });
  }

  completeTwoFactor() {
    this.loading = true; this.error = '';
    this.api.completeTwoFactor(this.twoFaToken, this.twoFaCode.trim(), this.email).subscribe({
      next: async () => { this.loading = false; this.twoFaToken = ''; await this.router.navigateByUrl(this.defaultRoute()); this.loadStores(); },
      error: e => { this.error = e?.error?.detail ?? 'Nieprawidłowy kod — spróbuj ponownie.'; this.loading = false; },
    });
  }

  cancelTwoFactor() { this.twoFaToken = ''; this.twoFaCode = ''; this.error = ''; }

  setMode(m: 'login' | 'store' | 'driver' | 'forgot') {
    const typedEmail = this.email;
    this.authMode = m;
    this.error = '';
    this.driverDone = false;
    this.fullName = ''; this.phone = ''; this.storeName = ''; this.city = ''; this.nip = ''; this.confirmPassword = '';
    this.twoFaToken = ''; this.twoFaCode = '';
    if (m === 'login' && this.isLocalDev) { this.email = 'admin@zipzap.local'; this.password = 'Admin123!'; }
    else { this.email = m === 'forgot' ? typedEmail : ''; this.password = ''; } // e-mail z logowania przechodzi do prośby o link
  }

  // Przełączanie typu rejestracji (Sklep/Dostawca) bez czyszczenia wspólnych pól.
  switchRegType(m: 'store' | 'driver') {
    this.authMode = m;
    this.error = '';
    this.driverDone = false;
    if (m === 'driver') { this.storeName = ''; this.city = ''; this.nip = ''; }
  }

  registerStore() {
    const nipDigits = (this.nip || '').replace(/\D/g, '');
    if (!this.email || !this.password || !this.fullName || !this.storeName || !this.city) {
      this.error = 'Uzupełnij wszystkie wymagane pola.';
      return;
    }
    if (nipDigits.length !== 10) {
      this.error = 'Podaj poprawny NIP (10 cyfr).';
      return;
    }
    if (this.password.length < 6) { this.error = 'Hasło musi mieć co najmniej 6 znaków.'; return; }
    if (this.password !== this.confirmPassword) { this.error = 'Hasła nie są takie same.'; return; }
    this.loading = true; this.error = '';
    this.api.registerStore({
      email: this.email.trim(), password: this.password, fullName: this.fullName.trim(),
      phone: this.phone.trim() || undefined, storeName: this.storeName.trim(), city: this.city.trim(), nip: nipDigits,
    }).subscribe({
      next: async () => { this.loading = false; await this.router.navigateByUrl(this.defaultRoute()); this.loadStores(); },
      error: e => { this.loading = false; this.error = e?.error?.detail ?? 'Nie udało się założyć sklepu.'; },
    });
  }

  registerDriver() {
    if (!this.email || !this.password || !this.fullName) {
      this.error = 'Uzupełnij imię i nazwisko, e-mail i hasło.';
      return;
    }
    if (this.password.length < 6) { this.error = 'Hasło musi mieć co najmniej 6 znaków.'; return; }
    if (this.password !== this.confirmPassword) { this.error = 'Hasła nie są takie same.'; return; }
    this.loading = true; this.error = '';
    this.api.registerDriver({
      email: this.email.trim(), password: this.password, fullName: this.fullName.trim(),
      phone: this.phone.trim() || undefined,
    }).subscribe({
      next: r => { this.loading = false; this.driverDone = true; this.driverMsg = r.message; this.driverSentAt = new Date(); },
      error: e => { this.loading = false; this.error = e?.error?.detail ?? 'Nie udało się wysłać zgłoszenia.'; },
    });
  }

  loadStores() {
    // Dostawca nie zarządza katalogiem sklepów — nie pobiera listy do przełącznika.
    if (this.api.isDriver() && !this.api.isAdmin() && !this.api.isStoreStaff()) return;
    // Drzewo sklepów z zakresem wg roli (admin — wszystko; właściciel sieci — witryna + lokalizacje; pracownik
    // lokalizacji — jego lokalizacja). Witryna widoczna jako kontekst (canManage=false) nie trafia do przełącznika.
    this.api.get<StoreTreeNode[]>('/catalog/admin/store-tree').subscribe(all => {
      this.api.storeTree.set(all);
      const roots = all.filter(n => n.canManage && !n.parentStoreId);
      const s: StoreTreeNode[] = [];
      for (const r of roots) { s.push(r); s.push(...all.filter(n => n.canManage && n.parentStoreId === r.id)); }
      s.push(...all.filter(n => n.canManage && n.parentStoreId && !roots.some(r => r.id === n.parentStoreId)));
      this.stores = s;
      const stillThere = s.some(x => x.id === this.selectedStoreId);
      if (!stillThere && s.length) this.selectedStoreId = s[0].id;
      if (this.selectedStoreId) this.setParams({ storeId: this.selectedStoreId });
    });
  }

  onStoreChange(id: string) { this.selectedStoreId = id; this.setParams({ storeId: id }); }
  onSearchChange(q: string) { this.search = q; this.setParams({ query: q }); }

  // Aktualizuje query-paramy bieżącej trasy (storeId/query wiązane do @Input sekcji).
  private setParams(params: Record<string, string>) {
    const path = this.router.url.split('?')[0] || this.defaultRoute();
    this.router.navigate([path], { queryParams: params, queryParamsHandling: 'merge' });
  }

  // Multi-lokalizacja: właściciel dodaje kolejną lokalizację (nowy sklep przypisany do siebie).
  addLocation() {
    // Sieć sklepów: lokalizacja jest podrzędna wobec witryny (wybranego sklepu albo witryny wybranej lokalizacji).
    const current = this.api.node(this.selectedStoreId);
    const parentId = current?.parentStoreId ?? current?.id;
    // Pierwsza lokalizacja zamienia sklep pojedynczy w sieć: jego własne strefy przestają działać, zamówienia
    // trafiają do lokalizacji wg ich stref — do czasu ustawienia stref i terminów lokalizacji sklep nie przyjmie zamówień.
    if (current && !current.parentStoreId && this.api.childrenOf(current.id).length === 0
      && !confirm(`„${current.name}" stanie się siecią sklepów. Klient nadal zobaczy jeden sklep, ale zamówienia będą trafiać ` +
        'do lokalizacji według ich stref dostawy — strefy i terminy samego sklepu przestaną działać. Do czasu ustawienia ' +
        'stref i terminów nowej lokalizacji sklep nie przyjmie zamówień. Tej zmiany nie można cofnąć. Kontynuować?')) return;
    const name = prompt('Nazwa lokalizacji widoczna tylko dla sklepu (np. „Raba Wyżna")');
    if (name === null || !name.trim()) return;
    const city = prompt('Miejscowość lokalizacji');
    if (city === null || !city.trim()) return;
    this.addingLocation = true;
    this.api.post<StoreDto>('/merchant/stores', {
      name: name.trim(), city: city.trim(), commissionRate: 0.10, minimumOrderValue: 0, parentStoreId: parentId,
    }).subscribe({
      next: created => {
        // Token nie zawiera jeszcze nowego store_id — odśwież, potem pokaż i wybierz lokalizację.
        this.api.refresh().subscribe({
          next: () => { this.addingLocation = false; this.selectedStoreId = created.id; this.loadStores(); },
          error: () => { this.addingLocation = false; this.loadStores(); },
        });
      },
      error: e => { this.addingLocation = false; alert('Nie udało się dodać lokalizacji: ' + (e?.error?.detail ?? 'błąd')); },
    });
  }

  logout() {
    this.api.logout();
    this.stores = [];
    this.selectedStoreId = '';
    this.router.navigateByUrl('/');
  }
}
