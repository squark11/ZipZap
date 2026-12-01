import { Injectable, computed, inject, signal } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable, tap } from 'rxjs';

export interface StoreDto {
  id: string; name: string; city: string; slug: string; commissionRate: number; isActive: boolean;
  status: string; minimumOrderValue: number; isAcceptingOrders: boolean;
  description?: string; address?: string; phone?: string; nip?: string;
  logoUrl?: string; latitude?: number; longitude?: number;
  /** F-5: okładka 16:9 i krótki opis sposobu dostawy na karcie sklepu w aplikacji klienta. */
  coverUrl?: string; deliveryNote?: string;
  /** F-6: kategorie platformy, w których sklep ma dostępny produkt. */
  platformCategories?: string[];
}
export interface CategoryDto { id: string; storeId: string; name: string; sortOrder: number; platformCategoryKey?: string | null; }
/** F-6: wspólna kategoria platformy (klucz = ikona w aplikacji). */
export interface PlatformCategoryDto { key: string; name: string; sortOrder: number; isActive: boolean; }
export interface ProductUnitOption { unit: string; price: number; }
export interface ProductDto { id: string; storeId: string; categoryId?: string; name: string; price: number; currency: string; unit: string; isAvailable: boolean; unitOptions?: ProductUnitOption[]; }
export interface OrderItemDto { productId: string; productName: string; unitPrice: number; quantity: number; lineTotal: number; }
export interface OrderStatusChangeDto { fromStatus?: string; toStatus: string; changedAtUtc: string; }
export interface OrderDto {
  id: string; storeId: string; status: string;
  subtotal: number; commissionAmount: number; deliveryFee: number; total: number;
  contactPhone: string; deliveryAddress: string; placedAtUtc: string;
  items: OrderItemDto[]; history: OrderStatusChangeDto[];
  /** `online` albo `test` (pilotaż W1 — zamówienie testowe bez opłaty, bez płatności). */
  paymentMode?: string;
  /** Sieć sklepów: lokalizacja realizująca (tylko w panelu — klient jej nie dostaje). */
  fulfillmentStoreId?: string; fulfillmentStoreName?: string | null;
}
/** Odpowiedź panelu dla zamówień sklepu: zamówienie + lokalizacja realizująca. */
export interface StoreOrderDto { order: OrderDto; fulfillmentStoreId: string; fulfillmentStoreName?: string | null; }
export function unwrapOrders(list: StoreOrderDto[]): OrderDto[] {
  return list.map(x => ({ ...x.order, fulfillmentStoreId: x.fulfillmentStoreId, fulfillmentStoreName: x.fulfillmentStoreName }));
}
/** Węzeł drzewa sklepów (GET /catalog/admin/store-tree): witryna/sklep pojedynczy albo lokalizacja sieci. */
export interface StoreTreeNode {
  id: string; name: string; slug: string; city: string; address?: string | null; isActive: boolean; status: string;
  parentStoreId?: string | null; fulfillmentPriority: number; latitude?: number | null; longitude?: number | null; canManage: boolean;
}
export interface DeliveryDto {
  id: string; orderId: string; storeId: string; driverId?: string; status: string;
  createdAtUtc: string; pickedUpAtUtc?: string; deliveredAtUtc?: string;
}
export interface PaymentDto {
  orderId: string; storeId: string; amount: number; deliveryFee: number; commissionAmount: number;
  status: string; provider?: string; redirectUrl?: string; providerRef?: string;
}
export interface CommissionDto { storeId: string; totalCommission: number; entries: number; }
export interface PaymentsSummaryDto {
  storeId: string; pending: number; paid: number; settled: number; failed: number;
  grossPaid: number; settledCommission: number;
}
export interface LedgerEntryDto { orderId: string; amount: number; createdAtUtc: string; }
export interface TeamMemberDto {
  id: string; email: string; fullName: string; phone?: string;
  isActive: boolean; isEmailVerified: boolean; role: string; storeId: string;
}

export interface AuthResponse {
  accessToken: string;
  refreshToken?: string;
  user?: { email: string; roles: string[]; storeIds: string[] };
}

/** Odpowiedź logowania, gdy konto ma włączone 2FA — trzeba dokończyć kodem. */
export interface TwoFactorChallenge { twoFactorRequired: true; twoFactorToken: string; }
export type LoginOutcome = AuthResponse | TwoFactorChallenge;
export function isTwoFactorChallenge(o: LoginOutcome): o is TwoFactorChallenge {
  return (o as TwoFactorChallenge).twoFactorRequired === true;
}

@Injectable({ providedIn: 'root' })
export class Api {
  private http = inject(HttpClient);
  // Dev (localhost) → lokalne API; wdrożony panel → API na Render. (Docelowo: konfiguracja env.)
  readonly base = (typeof location !== 'undefined'
      && location.hostname !== 'localhost' && location.hostname !== '127.0.0.1')
    ? 'https://dowozka-api.onrender.com/api'
    : 'http://localhost:5080/api';

  readonly token = signal<string | null>(null);
  private readonly refreshToken = signal<string | null>(null);
  readonly userEmail = signal<string>('');
  readonly roles = signal<string[]>([]);
  readonly storeIds = signal<string[]>([]);
  /** Drzewo sklepów zalogowanego (zakres wg roli); ładowane przez powłokę panelu. */
  readonly storeTree = signal<StoreTreeNode[]>([]);
  node(id: string | null | undefined): StoreTreeNode | undefined { return this.storeTree().find(n => n.id === id); }
  /** Lokalizacja sieci (ma witrynę) — nie ma własnej oferty ani wyglądu. */
  isLocation(id: string | null | undefined): boolean { return !!this.node(id)?.parentStoreId; }
  /** Sklep, którego ofertę pokazujemy: witryna dla lokalizacji, sam sklep w pozostałych przypadkach. */
  offerStoreId(id: string): string { return this.node(id)?.parentStoreId ?? id; }
  /** Ponowne pobranie drzewa sklepów (po zmianie profilu lokalizacji — przełącznik i formularze czytają z drzewa). */
  reloadStoreTree(): Observable<StoreTreeNode[]> {
    return this.get<StoreTreeNode[]>('/catalog/admin/store-tree').pipe(tap(t => this.storeTree.set(t)));
  }
  childrenOf(id: string): StoreTreeNode[] {
    return this.storeTree().filter(n => n.parentStoreId === id).sort((a, b) => a.fulfillmentPriority - b.fulfillmentPriority || a.name.localeCompare(b.name));
  }
  readonly isLoggedIn = computed(() => !!this.token());
  readonly isAdmin = computed(() => this.roles().includes('Admin'));
  /// Administrator sklepu (właściciel): oferta, lokalizacje, strefy, zespół, płatności.
  readonly isStoreAdmin = computed(() => this.roles().includes('StoreAdmin'));
  /// Obsługa sklepu: administrator albo pracownik sklepu (zamówienia, kompletacja, dostawy).
  readonly isStoreStaff = computed(() => this.roles().includes('StoreAdmin') || this.roles().includes('StoreEmployee'));
  readonly isDriver = computed(() => this.roles().includes('Driver'));
  readonly isCustomer = computed(() => this.roles().includes('Customer'));
  /// Etykieta roli do UI (nazwy wg właściciela). Admin serwisu ma pierwszeństwo.
  readonly roleLabel = computed(() => {
    const r = this.roles();
    if (r.includes('Admin')) return 'Administrator serwisu';
    if (r.includes('StoreAdmin')) return 'Administrator sklepu';
    if (r.includes('StoreEmployee')) return 'Pracownik sklepu';
    if (r.includes('Driver')) return 'Dostawca';
    if (r.includes('Customer')) return 'Klient';
    return 'Użytkownik';
  });
  /// Czy zalogowany user ma którąkolwiek z podanych ról (dla rejestru modułów).
  hasAnyRole(roles: readonly string[]): boolean {
    const mine = this.roles();
    return roles.some(r => mine.includes(r));
  }

  private apply(r: AuthResponse, fallbackEmail?: string) {
    this.token.set(r.accessToken);
    if (r.refreshToken) this.refreshToken.set(r.refreshToken);
    this.userEmail.set(r.user?.email ?? fallbackEmail ?? this.userEmail());
    this.roles.set(r.user?.roles ?? []);
    this.storeIds.set(r.user?.storeIds ?? []);
  }

  login(email: string, password: string): Observable<LoginOutcome> {
    return this.http.post<LoginOutcome>(`${this.base}/identity/login`, { email, password })
      .pipe(tap(r => { if (!isTwoFactorChallenge(r)) this.apply(r, email); }));
  }

  /// Dokończenie logowania 2FA — kod z aplikacji authenticator.
  completeTwoFactor(twoFactorToken: string, code: string, email?: string): Observable<AuthResponse> {
    return this.http.post<AuthResponse>(`${this.base}/identity/login/2fa`, { twoFactorToken, code })
      .pipe(tap(r => this.apply(r, email)));
  }

  /// Self-service „Załóż sklep" — tworzy sklep + konto administratora sklepu i loguje.
  registerStore(body: {
    email: string; password: string; fullName: string; phone?: string;
    storeName: string; city: string; nip: string;
  }): Observable<AuthResponse> {
    return this.http.post<AuthResponse>(`${this.base}/register/store`, body)
      .pipe(tap(r => this.apply(r, body.email)));
  }

  /// Self-service „Zostań dostawcą" — konto do weryfikacji przez administratora (nie loguje).
  registerDriver(body: { email: string; password: string; fullName: string; phone?: string; }):
    Observable<{ status: string; message: string }> {
    return this.http.post<{ status: string; message: string }>(`${this.base}/register/driver`, body);
  }

  /// Odświeża token (np. po dodaniu lokalizacji, by nowy sklep trafił do claimów).
  refresh(): Observable<AuthResponse> {
    return this.http.post<AuthResponse>(`${this.base}/identity/refresh`, { refreshToken: this.refreshToken() })
      .pipe(tap(r => this.apply(r)));
  }

  /// Odzyskiwanie hasła (publiczne, bez sesji). Odpowiedź jest zawsze taka sama — nie zdradza, czy konto istnieje.
  forgotPassword(email: string) {
    return this.http.post<{ status: string }>(`${this.base}/identity/password/forgot`, { email });
  }

  /// Sprawdza link z e-maila (błąd 400 z kodem validation.reset_token_invalid/expired/used w polu „title").
  checkResetToken(token: string) {
    return this.http.post<{ status: string; email: string }>(`${this.base}/identity/password/reset/check`, { token });
  }

  resetPassword(token: string, newPassword: string) {
    return this.http.post<{ status: string }>(`${this.base}/identity/password/reset`, { token, newPassword });
  }

  /// Potwierdza adres z linku e-mail (błąd 400 z kodem validation.verify_token_invalid/expired/used w polu „title").
  verifyEmail(token: string) {
    return this.http.post<{ status: string; email: string }>(`${this.base}/identity/email/verify`, { token });
  }

  /// Bieżące konto z aktualnym stanem potwierdzenia adresu (z bazy, nie z tokenu).
  me() {
    return this.get<{ email: string; isEmailVerified: boolean | null }>('/identity/me');
  }

  /// Ponowna wysyłka linku potwierdzającego (zalogowany). sent=false → adres jest już potwierdzony.
  /// Limit na konto: błąd 400 z kodem validation.verify_resend_limit w polu „title".
  resendVerification() {
    return this.post<{ status: string; sent: boolean }>('/identity/email/resend-verification', {});
  }

  logout() { this.token.set(null); this.refreshToken.set(null); this.userEmail.set(''); this.roles.set([]); this.storeIds.set([]); }

  private opts() { return { headers: { Authorization: `Bearer ${this.token()}` } }; }

  get<T>(path: string) { return this.http.get<T>(`${this.base}${path}`, this.opts()); }
  getBlob(path: string) { return this.http.get(`${this.base}${path}`, { ...this.opts(), responseType: 'blob' as const }); }
  getPublic<T>(path: string) { return this.http.get<T>(`${this.base}${path}`); }
  post<T>(path: string, body: unknown) { return this.http.post<T>(`${this.base}${path}`, body, this.opts()); }
  put<T>(path: string, body: unknown) { return this.http.put<T>(`${this.base}${path}`, body, this.opts()); }
  patch<T>(path: string, body: unknown) { return this.http.patch<T>(`${this.base}${path}`, body, this.opts()); }
  delete<T>(path: string) { return this.http.delete<T>(`${this.base}${path}`, this.opts()); }
}
