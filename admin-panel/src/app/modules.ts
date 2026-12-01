// Rejestr modułów panelu (web). Modularny dashboard: DODANIE FORMULARZA = jeden wpis
// tutaj (+ ikona w app.ts `@switch (m.icon)` + komponent w `@switch (tab)`). Nawigacja
// jest generowana z tej listy i filtrowana po rolach zalogowanego użytkownika.
//
// Role (nazwa właściciela → enum Identity):
//   Admin         = administrator serwisu (platforma)
//   StoreAdmin    = administrator sklepu / właściciel (scope: StoreId[]) — zarządza sklepem
//   StoreEmployee = pracownik sklepu (scope: StoreId[]) — zamówienia, kompletacja, dostawy
//   Driver        = dostawca / kierowca (scope: StoreId[]; bez sklepu = kurier Dowózka.pl, wszystkie sklepy)
//   Customer      = klient (kanał: aplikacja mobilna/PWA — nie panel web)

export type PanelRole = 'Admin' | 'StoreAdmin' | 'StoreEmployee' | 'Driver' | 'Customer';

export type PanelTab =
  | 'onboarding' | 'dashboard' | 'orders' | 'rounds' | 'deliveries' | 'catalog'
  | 'integrations' | 'team' | 'drivers' | 'driver-home' | 'finance' | 'stores' | 'feedback' | 'settings'
  | 'admin-home' | 'users' | 'invoices' | 'support' | 'compliance' | 'outbox' | 'platform-categories' | 'pickups' | 'today' | 'handover' | 'admin-day' | 'admin-orders' | 'chain' | 'locations' | 'qr';

export interface PanelModule {
  id: PanelTab;
  label: string;
  icon: string;         // klucz ikony (SVG w app.ts)
  roles: PanelRole[];   // role, które widzą moduł
  storeScoped: boolean; // wymaga wybranego sklepu (pusty stan „brak sklepów")
  hidden?: boolean;     // trasa bez pozycji w nawigacji (otwierana z innego ekranu)
}

export const PANEL_MODULES: readonly PanelModule[] = [
  // Dostawca (kierowca)
  { id: 'driver-home',  label: 'Moje dostawy', icon: 'deliveries',   roles: ['Driver'],           storeScoped: false },

  // Administrator serwisu (platforma) — nadzór, nie prowadzenie sklepu
  // Administrator: pulpit dnia (wszystkie sklepy, „Wymaga uwagi”) — domyślny ekran po zalogowaniu.
  { id: 'admin-day',    label: 'Pulpit dnia',  icon: 'today',        roles: ['Admin'],            storeScoped: false },
  { id: 'admin-orders', label: 'Zamówienia',   icon: 'orders',       roles: ['Admin'],            storeScoped: false },
  { id: 'admin-home',   label: 'Statystyki',   icon: 'stats',        roles: ['Admin'],            storeScoped: false },
  { id: 'stores',       label: 'Sklepy i sieci',     icon: 'stores',       roles: ['Admin'],            storeScoped: false },
  { id: 'users',        label: 'Użytkownicy i role', icon: 'users',        roles: ['Admin'],            storeScoped: false },
  { id: 'invoices',     label: 'Rozliczenia',      icon: 'finance',      roles: ['Admin'],            storeScoped: false },
  // Odbiory zakupów ze wszystkich sklepów przez kurierów Dowózka.pl (Driver bez sklepu).
  { id: 'pickups',      label: 'Odbiory i trasy', icon: 'deliveries', roles: ['Admin'],         storeScoped: false },
  // Widok sieci sklepów (otwierany z „Sklepy”, ?chain=<id witryny>).
  { id: 'chain',        label: 'Sieć sklepów', icon: 'stores',       roles: ['Admin'],            storeScoped: false, hidden: true },
  { id: 'drivers',      label: 'Dostawcy',     icon: 'drivers',      roles: ['Admin'],            storeScoped: false },
  { id: 'support',      label: 'Wsparcie',     icon: 'support',      roles: ['Admin'],            storeScoped: false },
  { id: 'compliance',   label: 'Nadzór',       icon: 'compliance',   roles: ['Admin'],            storeScoped: false },
  // Wspólne kategorie platformy (chipy na Starcie aplikacji klienta): nazwa, kolejność, widoczność.
  { id: 'platform-categories', label: 'Kategorie', icon: 'catalog', roles: ['Admin'],            storeScoped: false },
  { id: 'feedback',     label: 'Uwagi',        icon: 'feedback',     roles: ['Admin'],            storeScoped: false },
  // Kolejka zdarzeń: odłożone i długo ponawiane zdarzenia + ręczne ponowienie (tylko metadane, bez danych klientów).
  { id: 'outbox',       label: 'Zdarzenia',    icon: 'events',       roles: ['Admin'],            storeScoped: false },
  { id: 'settings',     label: 'Konfiguracja', icon: 'settings',     roles: ['Admin'],            storeScoped: false },

  // Administrator sklepu (właściciel) — narzędzia do prowadzenia sklepu
  { id: 'onboarding',   label: 'Start',        icon: 'start',        roles: ['StoreAdmin'],       storeScoped: true },
  // Pracownik sklepu na telefonie: Dziś (runda, potwierdzanie, pakowanie) i Wydania (wydanie kurierowi).
  { id: 'today',        label: 'Dziś',         icon: 'today',        roles: ['StoreAdmin', 'StoreEmployee'], storeScoped: true },
  { id: 'dashboard',    label: 'Pulpit',       icon: 'dashboard',    roles: ['StoreAdmin', 'StoreEmployee'], storeScoped: true },
  { id: 'orders',       label: 'Zamówienia',   icon: 'orders',       roles: ['StoreAdmin', 'StoreEmployee'], storeScoped: true },
  // Rundy zakupowe: lista zakupów + kompletacja. Admin serwisu też (z przełącznikiem sklepu); kierowca — nie.
  { id: 'rounds',       label: 'Zakupy (rundy)', icon: 'rounds',     roles: ['StoreAdmin', 'StoreEmployee', 'Admin'], storeScoped: true },
  // Dostawy: przydział kierowców i kolejność tras (operator sklepu; admin — z przełącznikiem sklepu).
  { id: 'handover',     label: 'Wydania',      icon: 'handover',     roles: ['StoreAdmin', 'StoreEmployee'], storeScoped: true },
  { id: 'deliveries',   label: 'Dostawy',      icon: 'deliveries',   roles: ['StoreAdmin', 'StoreEmployee', 'Admin'], storeScoped: true },
  // Zarządzanie sklepem — tylko administrator sklepu (pracownik obsługuje zamówienia, nie zmienia sklepu).
  // Właściciel: wszystkie lokalizacje sieci (kody, opłata, priorytet, pracownicy, terminy) w jednym miejscu.
  { id: 'locations',    label: 'Lokalizacje i dostawa', icon: 'stores', roles: ['StoreAdmin'],     storeScoped: true },
  { id: 'catalog',      label: 'Oferta',       icon: 'catalog',      roles: ['StoreAdmin'],       storeScoped: true },
  { id: 'integrations', label: 'Płatności i dokumenty', icon: 'integrations', roles: ['StoreAdmin'],       storeScoped: true },
  { id: 'qr',           label: 'Kody QR',      icon: 'qr',           roles: ['StoreAdmin'],       storeScoped: true },
  { id: 'finance',      label: 'Rozliczenia',  icon: 'finance',      roles: ['StoreAdmin'],       storeScoped: true },
  { id: 'team',         label: 'Zespół',       icon: 'team',         roles: ['StoreAdmin'],       storeScoped: true },
];
