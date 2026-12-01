import { Component } from '@angular/core';
import { Routes } from '@angular/router';
import { PANEL_MODULES } from './modules';
import { roleGuard } from './role.guard';

/** Pusta trasa publicznych stron z linków e-mail (reset hasła, potwierdzenie adresu) — treść rysuje App (poza powłoką panelu, bez logowania). */
@Component({ template: '' })
class PublicPageRoute {}

// Leniwe ładowanie komponentów sekcji (mniejszy bundle startowy).
const loaders: Record<string, () => Promise<any>> = {
  'admin-day':  () => import('./admin-day').then(m => m.AdminDayComponent),
  'admin-orders': () => import('./admin-orders').then(m => m.AdminOrdersComponent),
  chain:        () => import('./chain').then(m => m.ChainComponent),
  locations:    () => import('./locations').then(m => m.LocationsComponent),
  qr:           () => import('./qr-codes').then(m => m.QrCodesComponent),
  'admin-home': () => import('./admin-home').then(m => m.AdminHomeComponent),
  users:        () => import('./users').then(m => m.UsersComponent),
  invoices:     () => import('./invoices').then(m => m.InvoicesComponent),
  support:      () => import('./support').then(m => m.SupportComponent),
  compliance:   () => import('./compliance').then(m => m.ComplianceComponent),
  onboarding:   () => import('./onboarding').then(m => m.OnboardingComponent),
  'driver-home': () => import('./driver-home').then(m => m.DriverHomeComponent),
  dashboard:    () => import('./dashboard').then(m => m.DashboardComponent),
  orders:       () => import('./orders').then(m => m.OrdersComponent),
  rounds:       () => import('./rounds').then(m => m.RoundsComponent),
  deliveries:   () => import('./deliveries').then(m => m.DeliveriesComponent),
  catalog:      () => import('./catalog').then(m => m.CatalogComponent),
  integrations: () => import('./integrations').then(m => m.IntegrationsComponent),
  finance:      () => import('./finance').then(m => m.FinanceComponent),
  team:         () => import('./team').then(m => m.TeamComponent),
  drivers:      () => import('./drivers').then(m => m.DriversComponent),
  pickups:      () => import('./pickups').then(m => m.PickupsComponent),
  today:        () => import('./today').then(m => m.TodayComponent),
  handover:     () => import('./handover').then(m => m.HandoverComponent),
  stores:       () => import('./stores').then(m => m.StoresComponent),
  feedback:     () => import('./feedback').then(m => m.FeedbackComponent),
  outbox:       () => import('./outbox').then(m => m.OutboxComponent),
  'platform-categories': () => import('./platform-categories').then(m => m.PlatformCategoriesComponent),
  settings:     () => import('./settings').then(m => m.SettingsComponent),
};

// Trasy generowane z rejestru modułów — dodanie formularza = wpis w PANEL_MODULES + loader.
// „dashboard" jest bezpiecznym domyślnym celem (widoczny dla wszystkich ról panelu).
export const routes: Routes = [
  { path: '', pathMatch: 'full', redirectTo: 'dashboard' },
  // Link z e-maila: {Identity:PublicUrl}/reset-password#token=… — bez przekierowania, żeby nie zgubić tokenu.
  { path: 'reset-password', component: PublicPageRoute },
  // Link z e-maila po rejestracji: {Identity:PublicUrl}/verify-email#token=… — jw.
  { path: 'verify-email', component: PublicPageRoute },
  ...PANEL_MODULES.map(m => ({
    path: m.id,
    canActivate: [roleGuard(m.roles)],
    loadComponent: loaders[m.id],
  })),
  { path: '**', redirectTo: 'dashboard' },
];
