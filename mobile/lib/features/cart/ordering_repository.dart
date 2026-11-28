import '../../core/api/api_client.dart';
import '../../models/address.dart';
import '../../models/cart.dart';
import '../../models/delivery.dart';
import '../../models/order.dart';
import '../../models/purchasing_round.dart';
import '../../models/store_legal.dart';

class OrderingRepository {
  final ApiClient _api;
  OrderingRepository(this._api);

  Future<Cart> createCart(String storeId) async {
    final data = await _api.post('/ordering/carts', body: {'storeId': storeId});
    return Cart.fromJson(data as Map<String, dynamic>);
  }

  Future<Cart> getCart(String cartId, String token) async {
    final data = await _api.get('/ordering/carts/$cartId', query: {'token': token});
    return Cart.fromJson(data as Map<String, dynamic>);
  }

  Future<Cart> addItem(String cartId, String token, String productId, int quantity, {String? unit}) async {
    final body = <String, dynamic>{'productId': productId, 'quantity': quantity};
    if (unit != null) body['unit'] = unit;
    final data = await _api.post('/ordering/carts/$cartId/items', query: {'token': token}, body: body);
    return Cart.fromJson(data as Map<String, dynamic>);
  }

  Future<Cart> setQuantity(String cartId, String token, String productId, int quantity) async {
    final data = await _api.put(
      '/ordering/carts/$cartId/items/$productId',
      query: {'token': token},
      body: {'quantity': quantity},
    );
    return Cart.fromJson(data as Map<String, dynamic>);
  }

  Future<Cart> removeItem(String cartId, String token, String productId) async {
    final data = await _api.delete('/ordering/carts/$cartId/items/$productId', query: {'token': token});
    return Cart.fromJson(data as Map<String, dynamic>);
  }

  Future<StoreLegal> getStoreLegal(String storeId) async {
    final data = await _api.get('/stores/$storeId/legal');
    return StoreLegal.fromJson(data as Map<String, dynamic>);
  }

  /// Najbliższa runda zakupowa sklepu, jej termin graniczny i najwcześniejsza dostawa.
  Future<RoundPreview> getRoundPreview(String storeId) async {
    final data = await _api.get('/ordering/stores/$storeId/purchasing-round');
    return RoundPreview.fromJson(data as Map<String, dynamic>);
  }

  /// Opcje dostawy pod kod pocztowy: strefy, terminy i runda w jednym odczycie. Dla sieci sklepów serwer sam wybiera
  /// lokalizację realizującą (bez jej danych w odpowiedzi); dla sklepu pojedynczego — sam sklep.
  Future<DeliveryOptions> getDeliveryOptions(String storeId, String postalCode, {double? lat, double? lng}) async {
    final q = <String, dynamic>{'postalCode': postalCode};
    if (lat != null && lng != null) {
      q['lat'] = lat;
      q['lng'] = lng;
    }
    final data = await _api.get('/ordering/storefronts/$storeId/delivery-options', query: q);
    return DeliveryOptions.fromJson(data as Map<String, dynamic>);
  }

  Future<List<DeliveryZone>> listZones(String storeId) async {
    final data = await _api.get('/ordering/stores/$storeId/zones');
    return (data as List).map((e) => DeliveryZone.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<TimeSlot>> listSlots(String storeId, {String? zoneId, String? date}) async {
    final q = <String, dynamic>{};
    if (zoneId != null) q['zoneId'] = zoneId;
    if (date != null) q['date'] = date;
    final data = await _api.get('/ordering/stores/$storeId/slots', query: q.isEmpty ? null : q);
    return (data as List).map((e) => TimeSlot.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<Order> checkout({
    required String cartId,
    required String cartToken,
    required String deliveryZoneId,
    required String timeSlotId,
    required String deliveryAddress,
    required String contactPhone,
    required String idempotencyKey,
    bool consentAccepted = false,
    DateTime? expectedRoundStartsAtUtc,
    String? postalCode,
    double? latitude,
    double? longitude,
  }) async {
    final data = await _api.post(
      '/ordering/carts/$cartId/checkout',
      headers: {'Idempotency-Key': idempotencyKey},
      body: {
        'token': cartToken,
        'deliveryZoneId': deliveryZoneId,
        'timeSlotId': timeSlotId,
        'deliveryAddress': deliveryAddress,
        'contactPhone': contactPhone,
        'consentAccepted': consentAccepted,
        // Runda pokazana klientowi — gdy termin graniczny minie, serwer odrzuca (409) zamiast przesuwać po cichu.
        'expectedRoundStartsAtUtc': ?expectedRoundStartsAtUtc?.toUtc().toIso8601String(),
        // Sieć sklepów: kod pocztowy dostawy (ten sam co w adresie) i — gdy klient sam udostępnił — położenie.
        'postalCode': ?postalCode,
        'latitude': ?latitude,
        'longitude': ?longitude,
      },
    );
    return Order.fromJson(data as Map<String, dynamic>);
  }

  Future<Order> getOrder(String orderId) async {
    final data = await _api.get('/ordering/orders/$orderId');
    return Order.fromJson(data as Map<String, dynamic>);
  }

  Future<List<Order>> listMyOrders() async {
    final data = await _api.get('/ordering/orders/mine');
    return (data as List).map((e) => Order.fromJson(e as Map<String, dynamic>)).toList();
  }

  // ---- Adresy dostaw klienta ----

  Future<List<Address>> listAddresses() async {
    final data = await _api.get('/ordering/addresses');
    return (data as List).map((e) => Address.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<Address> saveAddress(Map<String, dynamic> body, {String? id}) async {
    final data = id == null
        ? await _api.post('/ordering/addresses', body: body)
        : await _api.put('/ordering/addresses/$id', body: body);
    return Address.fromJson(data as Map<String, dynamic>);
  }

  Future<void> deleteAddress(String id) => _api.delete('/ordering/addresses/$id');

  Future<void> setDefaultAddress(String id) => _api.post('/ordering/addresses/$id/default', body: const {});
}
