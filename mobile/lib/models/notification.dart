import 'dart:convert';

class AppNotification {
  final String id;
  final String template;
  final String payload;
  final String status;
  final bool isRead;
  final DateTime createdAtUtc;

  AppNotification({
    required this.id,
    required this.template,
    required this.payload,
    required this.status,
    required this.isRead,
    required this.createdAtUtc,
  });

  /// Czytelny tytuł powiadomienia na podstawie szablonu.
  String get title {
    switch (template) {
      case 'customer.welcome':
        return 'Witaj w Dowózka.pl';
      case 'order.placed':
        return 'Zamówienie złożone';
      case 'payment.authorized':
        return 'Płatność potwierdzona';
      case 'order.ready':
        return 'Zamówienie gotowe';
      case 'order.in_delivery':
        return 'Zamówienie w dostawie';
      case 'order.delivered':
        return 'Zamówienie dostarczone';
      default:
        return template;
    }
  }

  /// Krótki opis pod tytułem (E3-7) — bez kwot i obietnic: tylko to, co wynika z rodzaju zdarzenia.
  String? get detail => switch (template) {
    'customer.welcome' => 'Twoje konto jest gotowe.',
    'order.placed' => 'Status i termin dostawy znajdziesz w zamówieniu.',
    'payment.authorized' => 'Sklep przygotuje Twoje zamówienie.',
    'order.ready' => 'Zakupy czekają na kierowcę.',
    'order.in_delivery' => 'Kierowca jest w drodze.',
    'order.delivered' => 'Dziękujemy za zamówienie.',
    _ => null,
  };

  /// Zamówienie, którego dotyczy powiadomienie (z `payload`, np. `{"OrderId":"…"}`); null gdy brak/nieczytelne.
  String? get orderId {
    try {
      final m = jsonDecode(payload);
      if (m is! Map) return null;
      final v = m['OrderId'] ?? m['orderId'];
      final id = v?.toString() ?? '';
      return id.isEmpty ? null : id;
    } catch (_) {
      return null;
    }
  }

  factory AppNotification.fromJson(Map<String, dynamic> j) => AppNotification(
    id: j['id'].toString(),
    template: j['template'] ?? '',
    payload: j['payload']?.toString() ?? '',
    status: j['status'] ?? '',
    isRead: j['isRead'] == true,
    createdAtUtc: DateTime.parse(j['createdAtUtc'].toString()),
  );
}
