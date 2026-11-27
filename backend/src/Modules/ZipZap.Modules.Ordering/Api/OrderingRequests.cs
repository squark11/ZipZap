namespace ZipZap.Modules.Ordering.Api;

public sealed record CreateCartRequest(Guid StoreId);

public sealed record AddCartItemRequest(Guid ProductId, int Quantity, string? Unit = null);

public sealed record SetCartItemQuantityRequest(int Quantity);

public sealed record CreateZoneRequest(string Name, decimal DeliveryFee, string[]? PostalCodes);

public sealed record CreateSlotRequest(
    Guid DeliveryZoneId, DateOnly Date, TimeOnly StartTime, TimeOnly EndTime, int MaxOrders);

public sealed record PlaceOrderRequest(
    string Token, Guid DeliveryZoneId, Guid TimeSlotId, string DeliveryAddress, string ContactPhone,
    bool ConsentAccepted = false,
    // Runda widziana przez klienta w podglądzie; gdy termin graniczny minął w międzyczasie → 409 zamiast cichej zmiany.
    DateTime? ExpectedRoundStartsAtUtc = null,
    // Sieć sklepów: kod pocztowy dostawy (00-000) i opcjonalnie położenie klienta — podstawa przydziału lokalizacji.
    string? PostalCode = null, double? Latitude = null, double? Longitude = null);
