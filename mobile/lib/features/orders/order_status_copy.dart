import '../../core/ui/zz_orders.dart';
import '../../models/order.dart';

/// Nagłówek i opis bieżącego statusu dla klienta (E3-5). Bez obietnic spoza reguł pilotażu — tylko to, co wynika
/// ze statusu i danych zamówienia.
({String headline, String detail, OrderTone tone}) orderStatusCopy(Order o) {
  switch (o.status) {
    case 'Placed':
      return (headline: 'Zamówienie przyjęte', detail: 'Sklep wkrótce je potwierdzi.', tone: OrderTone.active);
    case 'Confirmed':
      final round = o.purchasingRound;
      return (
        headline: 'Sklep potwierdził zamówienie',
        detail: round != null ? 'Zakupy w sklepie: ${round.label}.' : 'Wkrótce zaczniemy kompletować zakupy.',
        tone: OrderTone.active,
      );
    case 'Picking':
      return (
        headline: 'Kompletujemy Twoje zakupy',
        detail: 'Sklep zbiera produkty z Twojej listy.',
        tone: OrderTone.active,
      );
    case 'ReadyForPickup':
      return (headline: 'Zakupy spakowane', detail: 'Czekają na kierowcę.', tone: OrderTone.active);
    case 'InDelivery':
      return (headline: 'Kierowca jest w drodze', detail: 'Zakupy jadą pod podany adres.', tone: OrderTone.active);
    case 'Delivered':
    case 'Completed':
      return (headline: 'Zakupy dostarczone', detail: 'Dziękujemy za zamówienie.', tone: OrderTone.done);
    case 'Cancelled':
      return (
        headline: 'Zamówienie anulowane',
        detail: 'To zamówienie nie zostanie zrealizowane.',
        tone: OrderTone.cancelled,
      );
    default:
      return (headline: 'Status: ${o.status}', detail: '', tone: OrderTone.active);
  }
}
