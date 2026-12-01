using ZipZap.Modules.Ordering.Domain;

namespace ZipZap.Modules.Ordering.Application;

public sealed record CartItemDto(Guid ProductId, string ProductName, decimal UnitPrice, string Unit, int Quantity, decimal LineTotal)
{
    public static CartItemDto From(CartItem i) => new(i.ProductId, i.ProductName, i.UnitPrice, i.Unit, i.Quantity, i.LineTotal);
}

public sealed record CartDto(Guid Id, Guid StoreId, string CartToken, string Status, decimal Subtotal, IReadOnlyList<CartItemDto> Items)
{
    public static CartDto From(Cart c) =>
        new(c.Id, c.StoreId, c.CartToken, c.Status.ToString(), c.Subtotal,
            c.Items.Select(CartItemDto.From).ToList());
}

public sealed record OrderItemDto(Guid ProductId, string ProductName, decimal UnitPrice, string Unit, int Quantity, decimal LineTotal)
{
    public static OrderItemDto From(OrderItem i) => new(i.ProductId, i.ProductName, i.UnitPrice, i.Unit, i.Quantity, i.LineTotal);
}

public sealed record OrderStatusChangeDto(string? FromStatus, string ToStatus, DateTime ChangedAtUtc)
{
    public static OrderStatusChangeDto From(OrderStatusChange h) =>
        new(h.FromStatus?.ToString(), h.ToStatus.ToString(), h.ChangedAtUtc);
}

/// <summary>
/// Zamówienie dla panelu sklepu: jak <see cref="OrderDto"/> + lokalizacja realizująca („Realizuje: …"). Klient dostaje
/// wyłącznie <see cref="OrderDto"/> — bez lokalizacji (sieć sklepów: informacja dla sklepów).
/// </summary>
public sealed record StoreOrderDto(OrderDto Order, Guid FulfillmentStoreId, string? FulfillmentStoreName);

/// <summary>Opcje dostawy witryny dla kodu pocztowego — bez nazwy, adresu i id lokalizacji.</summary>
public sealed record DeliveryOptionsDto(bool Served, string? Reason, IReadOnlyList<DeliveryOptionZoneDto> Zones,
    IReadOnlyList<DeliveryOptionSlotDto> Slots, RoundPreviewDto? Round);

/// <summary>Termin w opcjach dostawy — bez StoreId (nie ujawnia lokalizacji).</summary>
public sealed record DeliveryOptionSlotDto(Guid Id, Guid DeliveryZoneId, DateOnly Date, TimeOnly StartTime, TimeOnly EndTime,
    int MaxOrders, int ReservedCount, int RemainingCapacity);

public sealed record DeliveryOptionZoneDto(Guid Id, string Name, decimal DeliveryFee);

public sealed record OrderDto(
    Guid Id, Guid StoreId, Guid CustomerId, string Status,
    decimal Subtotal, decimal CommissionAmount, decimal DeliveryFee, decimal Total, string Currency,
    Guid DeliveryZoneId, Guid TimeSlotId, string DeliveryAddress, string ContactPhone, DateTime PlacedAtUtc,
    IReadOnlyList<OrderItemDto> Items, IReadOnlyList<OrderStatusChangeDto> History,
    DateOnly? DeliveryDate = null, TimeOnly? DeliveryStartTime = null, TimeOnly? DeliveryEndTime = null,
    string PaymentMode = "online", PurchasingRoundInfo? PurchasingRound = null, string? StoreName = null,
    int? BagCount = null)
{
    /// <summary>
    /// Mapuje zamówienie; gdy podano slot — dołącza okno dostawy, gdy rundę — rundę zakupową, gdy nazwę — nazwę
    /// sklepu (witryny: w sieci klient widzi sieć, nigdy lokalizacji realizującej).
    /// </summary>
    public static OrderDto From(Order o, TimeSlot? slot = null, PurchasingRoundInfo? round = null, string? storeName = null) =>
        new(o.Id, o.StoreId, o.CustomerId, o.Status.ToString(),
            o.Subtotal, o.CommissionAmount, o.DeliveryFee, o.Total, o.Currency,
            o.DeliveryZoneId, o.TimeSlotId, o.DeliveryAddress, o.ContactPhone, o.PlacedAtUtc,
            o.Items.Select(OrderItemDto.From).ToList(),
            o.History.OrderBy(h => h.ChangedAtUtc).Select(OrderStatusChangeDto.From).ToList(),
            slot?.Date, slot?.StartTime, slot?.EndTime,
            o.PaymentMode, round, storeName, o.BagCount);
}

/// <summary>Strefa dostawy; kody pocztowe (pusta lista = cała okolica) — widok sieci w panelu (nie dane osobowe).</summary>
public sealed record DeliveryZoneDto(Guid Id, Guid StoreId, string Name, decimal DeliveryFee, bool IsActive,
    IReadOnlyList<string>? PostalCodes = null)
{
    public static DeliveryZoneDto From(DeliveryZone z) => new(z.Id, z.StoreId, z.Name, z.DeliveryFee, z.IsActive,
        z.PostalCodes.Select(Display).ToList());

    /// <summary>Kody są zapisane bez myślnika („34721”) — do wyświetlenia w polskim formacie „34-721”.</summary>
    private static string Display(string code) => code.Length == 5 && code.All(char.IsDigit) ? $"{code[..2]}-{code[2..]}" : code;
}

public sealed record TimeSlotDto(
    Guid Id, Guid StoreId, Guid DeliveryZoneId, DateOnly Date,
    TimeOnly StartTime, TimeOnly EndTime, int MaxOrders, int ReservedCount, int RemainingCapacity)
{
    public static TimeSlotDto From(TimeSlot s) =>
        new(s.Id, s.StoreId, s.DeliveryZoneId, s.Date, s.StartTime, s.EndTime,
            s.MaxOrders, s.ReservedCount, s.RemainingCapacity);
}
