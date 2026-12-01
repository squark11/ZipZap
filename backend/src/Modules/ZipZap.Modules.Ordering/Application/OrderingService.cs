using System.Globalization;
using System.Text;
using Microsoft.EntityFrameworkCore;
using ZipZap.BuildingBlocks.Domain;
using ZipZap.BuildingBlocks.Messaging;
using ZipZap.BuildingBlocks.MultiTenancy;
using ZipZap.BuildingBlocks.Outbox;
using ZipZap.Contracts.Ordering;
using ZipZap.Modules.Ordering.Domain;
using ZipZap.Modules.Ordering.Infrastructure;

namespace ZipZap.Modules.Ordering.Application;

public enum OrderAction { Confirm, StartPicking, Ready, PickUp, Delivered, Complete, Cancel }

/// <summary>
/// Przypadki użycia Ordering. Dane produktu/sklepu bierze z lokalnego read-modelu
/// (budowanego ze zdarzeń Catalog) — bez sięgania do innego modułu.
/// </summary>
public sealed class OrderingService
{
    private readonly OrderingDbContext _db;
    private readonly ICurrentUser _user;
    private readonly IIntegrationEventTypeRegistry _events;
    private readonly IStoreLegalPolicyProvider _legal;
    private readonly PilotOrderingOptions _pilot;
    private readonly PurchasingRoundService _rounds;
    private readonly FulfillmentRouter _router;
    private readonly IStoreHierarchy _hierarchy;

    public OrderingService(OrderingDbContext db, ICurrentUser user, IIntegrationEventTypeRegistry events,
        IStoreLegalPolicyProvider legal, Microsoft.Extensions.Options.IOptions<PilotOrderingOptions> pilot,
        PurchasingRoundService rounds, FulfillmentRouter router, IStoreHierarchy hierarchy)
    {
        _router = router;
        _hierarchy = hierarchy;
        _db = db;
        _user = user;
        _events = events;
        _legal = legal;
        _pilot = pilot.Value;
        _rounds = rounds;
    }

    private static DateTime AsUtc(DateTime d) => d.Kind switch
    {
        DateTimeKind.Utc => d,
        DateTimeKind.Local => d.ToUniversalTime(),
        _ => DateTime.SpecifyKind(d, DateTimeKind.Utc),
    };

    // ---------------- Koszyk ----------------

    public async Task<Result<CartDto>> CreateCartAsync(Guid storeId, CancellationToken ct)
    {
        var store = await _db.CatalogStores.FirstOrDefaultAsync(s => s.Id == storeId, ct);
        if (store is null || !store.IsActive) return Error.NotFound("Sklep niedostępny.");

        var cart = Cart.Create(storeId, _user.UserId);
        _db.Carts.Add(cart);
        await _db.SaveChangesAsync(ct);
        return CartDto.From(cart);
    }

    public async Task<Result<CartDto>> GetCartAsync(Guid cartId, string token, CancellationToken ct)
    {
        var cart = await LoadCartAsync(cartId, ct);
        if (cart is null) return Error.NotFound("Koszyk nie istnieje.");
        if (!OwnsCart(cart, token)) return Error.Forbidden("Brak dostępu do koszyka.");
        return CartDto.From(cart);
    }

    public async Task<Result<CartDto>> AddItemAsync(Guid cartId, string token, Guid productId, string? unit, int quantity, CancellationToken ct)
    {
        var cart = await LoadCartAsync(cartId, ct);
        if (cart is null) return Error.NotFound("Koszyk nie istnieje.");
        if (!OwnsCart(cart, token)) return Error.Forbidden("Brak dostępu do koszyka.");

        var product = await _db.CatalogProducts.FirstOrDefaultAsync(p => p.Id == productId, ct);
        if (product is null) return Error.NotFound("Produkt nie istnieje.");
        if (product.StoreId != cart.StoreId) return Error.Validation("Produkt należy do innego sklepu.");
        if (!product.IsAvailable) return Error.Validation("Produkt jest niedostępny.");

        // Autorytatywne rozwiązanie ceny dla wybranej jednostki (klient nie podaje ceny).
        var (chosenUnit, chosenPrice) = ResolveUnitPrice(product, unit);

        try { cart.AddItem(product.Id, product.Name, chosenPrice, chosenUnit, quantity); }
        catch (OrderingDomainException ex) { return Error.Validation(ex.Message); }

        await _db.SaveChangesAsync(ct);
        return CartDto.From(cart);
    }

    /// <summary>Zwraca (jednostka, cena) dla wybranej jednostki z opcji produktu; domyślną gdy brak/niedopasowana.</summary>
    private static (string unit, decimal price) ResolveUnitPrice(
        ZipZap.Modules.Ordering.Domain.ReadModel.CatalogProductView product, string? requestedUnit)
    {
        if (!string.IsNullOrWhiteSpace(product.UnitOptionsJson) && !string.IsNullOrWhiteSpace(requestedUnit))
        {
            try
            {
                var opts = System.Text.Json.JsonSerializer
                    .Deserialize<List<ZipZap.Contracts.Catalog.ProductUnitOption>>(product.UnitOptionsJson!);
                var match = opts?.FirstOrDefault(o =>
                    string.Equals(o.Unit, requestedUnit, StringComparison.OrdinalIgnoreCase));
                if (match is not null) return (match.Unit, match.Price);
            }
            catch { /* zły JSON → domyślna */ }
        }
        return (product.Unit, product.Price);
    }

    public async Task<Result<CartDto>> SetItemQuantityAsync(Guid cartId, string token, Guid productId, int quantity, CancellationToken ct)
    {
        var cart = await LoadCartAsync(cartId, ct);
        if (cart is null) return Error.NotFound("Koszyk nie istnieje.");
        if (!OwnsCart(cart, token)) return Error.Forbidden("Brak dostępu do koszyka.");

        try { cart.SetItemQuantity(productId, quantity); }
        catch (OrderingDomainException ex) { return Error.Validation(ex.Message); }

        await _db.SaveChangesAsync(ct);
        return CartDto.From(cart);
    }

    public async Task<Result<CartDto>> RemoveItemAsync(Guid cartId, string token, Guid productId, CancellationToken ct)
    {
        var cart = await LoadCartAsync(cartId, ct);
        if (cart is null) return Error.NotFound("Koszyk nie istnieje.");
        if (!OwnsCart(cart, token)) return Error.Forbidden("Brak dostępu do koszyka.");

        cart.RemoveItem(productId);
        await _db.SaveChangesAsync(ct);
        return CartDto.From(cart);
    }

    // ---------------- Strefy i sloty ----------------

    public async Task<Result<DeliveryZoneDto>> CreateZoneAsync(Guid storeId, string name, decimal fee, IEnumerable<string>? postalCodes, CancellationToken ct)
    {
        var guard = await EnsureCanAdministerStoreAsync(storeId, ct);
        if (guard.IsFailure) return guard.Error;

        // Sieć sklepów: strefa lokalizacji bez kodów („wszędzie") łapałaby każdy kod przy przydziale.
        if (await _router.IsLocationAsync(storeId, ct) && !(postalCodes ?? Array.Empty<string>()).Any(c => !string.IsNullOrWhiteSpace(c)))
            return Error.Validation("Strefa lokalizacji sieci musi mieć kody pocztowe.");

        DeliveryZone zone;
        try { zone = new DeliveryZone(storeId, name, fee, postalCodes); }
        catch (OrderingDomainException ex) { return Error.Validation(ex.Message); }

        _db.DeliveryZones.Add(zone);
        await _db.SaveChangesAsync(ct);
        return DeliveryZoneDto.From(zone);
    }

    public async Task<IReadOnlyList<DeliveryZoneDto>> ListZonesAsync(Guid storeId, CancellationToken ct)
        => await _db.DeliveryZones.AsNoTracking()
            .Where(z => z.StoreId == storeId && z.IsActive)
            .OrderBy(z => z.Name).Select(z => DeliveryZoneDto.From(z)).ToListAsync(ct);

    public async Task<Result<TimeSlotDto>> CreateSlotAsync(Guid storeId, Guid zoneId, DateOnly date,
        TimeOnly start, TimeOnly end, int maxOrders, CancellationToken ct)
    {
        var guard = await EnsureCanAdministerStoreAsync(storeId, ct);
        if (guard.IsFailure) return guard.Error;
        if (!await _db.DeliveryZones.AnyAsync(z => z.Id == zoneId && z.StoreId == storeId, ct))
            return Error.NotFound("Strefa dostaw nie istnieje w tym sklepie.");

        TimeSlot slot;
        try { slot = new TimeSlot(storeId, zoneId, date, start, end, maxOrders); }
        catch (OrderingDomainException ex) { return Error.Validation(ex.Message); }

        _db.TimeSlots.Add(slot);
        await _db.SaveChangesAsync(ct);
        return TimeSlotDto.From(slot);
    }

    public async Task<IReadOnlyList<TimeSlotDto>> ListAvailableSlotsAsync(Guid storeId, Guid? zoneId, DateOnly? date, CancellationToken ct)
    {
        var today = DateOnly.FromDateTime(DateTime.UtcNow);
        var query = _db.TimeSlots.AsNoTracking()
            .Where(s => s.StoreId == storeId && s.Date >= today && s.ReservedCount < s.MaxOrders);
        if (zoneId.HasValue) query = query.Where(s => s.DeliveryZoneId == zoneId.Value);
        if (date.HasValue) query = query.Where(s => s.Date == date.Value);

        return await query.OrderBy(s => s.Date).ThenBy(s => s.StartTime)
            .Select(s => TimeSlotDto.From(s)).ToListAsync(ct);
    }

    // ---------------- Zamówienie ----------------

    public async Task<Result<OrderDto>> PlaceOrderAsync(Guid cartId, string token, Guid deliveryZoneId,
        Guid timeSlotId, string deliveryAddress, string contactPhone, bool consentAccepted,
        string? idempotencyKey, CancellationToken ct, DateTime? expectedRoundStartsAtUtc = null,
        string? postalCode = null, double? latitude = null, double? longitude = null)
    {
        if (_user.UserId is not Guid customerId)
            return Error.Unauthorized("Złożenie zamówienia wymaga zalogowania.");

        // Tryb płatności pilotażu (W1 = zamówienia testowe bez opłaty) — bramka zamkniętej grupy.
        var paymentMode = (_pilot.PaymentMode ?? PaymentModes.Online).Trim().ToLowerInvariant();
        if (!PaymentModes.IsKnown(paymentMode))
            return Error.Validation("Zamawianie jest chwilowo niedostępne (błędna konfiguracja trybu płatności).");
        var isAdmin = _user.Roles.Contains("Admin");
        if (paymentMode == PaymentModes.Test && !isAdmin && !_user.Roles.Contains("Tester"))
            return Error.Forbidden("Zamówienia w pilotażu są dostępne tylko dla zaproszonych testerów.");

        if (string.IsNullOrWhiteSpace(deliveryAddress)) return Error.Validation("Adres dostawy jest wymagany.");
        if (string.IsNullOrWhiteSpace(contactPhone)) return Error.Validation("Telefon kontaktowy jest wymagany.");

        // Cały checkout w jednej transakcji: przejęcie koszyka, rezerwacja slotu i zamówienie zapisują się razem
        // albo wcale (wczesny zwrot = rollback).
        await using var tx = await _db.Database.BeginTransactionAsync(ct);

        // Limit W1 jest ścisły także przy równoległych checkoutach tego samego testera: blokada doradcza Postgresa
        // per tester (zwalniana przy commit/rollback). Liczenie i zapis zamówienia dzieją się pod blokadą, więc
        // drugi checkout widzi zatwierdzone zamówienie pierwszego.
        var enforceCap = paymentMode == PaymentModes.Test && !isAdmin && _pilot.TestOrdersPerTesterPerDay > 0;
        if (enforceCap)
            await _db.Database.ExecuteSqlInterpolatedAsync(
                $"SELECT pg_advisory_xact_lock(hashtextextended({"w1-cap:" + customerId}, 0))", ct);

        // Idempotencja: ten sam klucz od tego samego klienta zwraca istniejące zamówienie (bez duplikatu).
        if (!string.IsNullOrWhiteSpace(idempotencyKey)
            && await ExistingByIdempotencyKeyAsync(customerId, idempotencyKey, ct) is OrderDto existing)
            return existing;

        // Limit kosztu W1: każde zamówienie testowe to towar kupiony przez operatora.
        if (enforceCap)
        {
            var since = DateTime.UtcNow.AddHours(-24);
            var recent = await _db.Orders.CountAsync(o => o.CustomerId == customerId
                && o.PaymentMode == PaymentModes.Test && o.PlacedAtUtc >= since
                && o.Status != OrderStatus.Cancelled, ct);
            if (recent >= _pilot.TestOrdersPerTesterPerDay)
                return Error.Conflict($"Osiągnięto limit {_pilot.TestOrdersPerTesterPerDay} zamówień testowych na dobę.");
        }

        var cart = await LoadCartAsync(cartId, ct);
        if (cart is null) return Error.NotFound("Koszyk nie istnieje.");
        if (!OwnsCart(cart, token)) return Error.Forbidden("Brak dostępu do koszyka.");
        if (cart.Status != CartStatus.Active) return Error.Validation("Koszyk nie jest już aktywny.");
        if (cart.Items.Count == 0) return Error.Validation("Koszyk jest pusty.");

        var store = await _db.CatalogStores.FirstOrDefaultAsync(s => s.Id == cart.StoreId, ct);
        if (store is null) return Error.Validation("Sklep jest niedostępny.");
        if (!store.IsAcceptingOrders) return Error.Validation("Sklep aktualnie nie przyjmuje zamówień (zamknięty lub niedostępny).");
        if (cart.Subtotal < store.MinimumOrderValue)
            return Error.Validation($"Minimalna wartość zamówienia to {store.MinimumOrderValue:0.00}. Wartość koszyka: {cart.Subtotal:0.00}.");

        // Bramka zgód: gdy sklep wymaga akceptacji dokumentów, klient musi ją potwierdzić przed zakupem.
        var legal = await _legal.GetAsync(cart.StoreId, ct);
        if (legal is { RequiresAcceptance: true } && !consentAccepted)
            return Error.Validation("Aby złożyć zamówienie, zaakceptuj regulamin i politykę prywatności sklepu.");

        // Sieć sklepów: lokalizację realizującą wybiera serwer z kodu pocztowego (nie klient).
        var normalizedPostal = FulfillmentRouter.NormalizePostal(postalCode);
        if (postalCode is not null && normalizedPostal is null)
            return Error.Validation("Kod pocztowy ma format 00-000.");
        var fulfillmentStoreId = cart.StoreId;
        if (await _router.IsChainAsync(cart.StoreId, ct))
        {
            if (normalizedPostal is null)
                return new Error("validation.update_required", "Zaktualizuj aplikację, żeby zamówić w tym sklepie.");
            // Przydział idzie po kodzie — kod w adresie (gdy jest) musi być ten sam, inaczej zamówienie trafiłoby do
            // lokalizacji spoza adresu dostawy.
            foreach (System.Text.RegularExpressions.Match m in System.Text.RegularExpressions.Regex.Matches(deliveryAddress ?? "", @"(?<!\d)\d{2}-\d{3}(?!\d)"))
                if (m.Value != normalizedPostal)
                    return Error.Validation("Kod pocztowy nie zgadza się z adresem dostawy — popraw adres albo kod.");
            if (await _router.ResolveAsync(cart.StoreId, normalizedPostal, latitude, longitude, ct) is not Guid location)
                return Error.Validation("Ten sklep nie dowozi jeszcze pod podany kod pocztowy.");
            fulfillmentStoreId = location;
        }

        var zone = await _db.DeliveryZones.FirstOrDefaultAsync(z => z.Id == deliveryZoneId && z.StoreId == fulfillmentStoreId, ct);
        if (zone is null || !zone.IsActive)
            return fulfillmentStoreId == cart.StoreId
                ? Error.NotFound("Strefa dostaw nie istnieje.")
                : Error.Conflict("Zmieniła się lokalizacja realizująca — wybierz termin ponownie.");
        if (fulfillmentStoreId != cart.StoreId && !zone.Covers(normalizedPostal!))
            return Error.Conflict("Zmieniła się lokalizacja realizująca — wybierz termin ponownie.");

        var slot = await _db.TimeSlots.FirstOrDefaultAsync(
            s => s.Id == timeSlotId && s.StoreId == fulfillmentStoreId && s.DeliveryZoneId == deliveryZoneId, ct);
        if (slot is null) return Error.NotFound("Slot dostawy nie istnieje.");

        // Weryfikacja dostępności produktów (ceny bierzemy ze snapshotu koszyka).
        var productIds = cart.Items.Select(i => i.ProductId).ToList();
        var unavailable = await _db.CatalogProducts
            .Where(p => productIds.Contains(p.Id) && !p.IsAvailable)
            .Select(p => p.Name).ToListAsync(ct);
        if (unavailable.Count > 0)
            return Error.Validation($"Produkty niedostępne: {string.Join(", ", unavailable)}.");

        // Runda zakupowa (kiedy operator kupuje) — osobna od terminu dostawy. Najbliższa runda z niewygasłym
        // terminem granicznym; klient mógł zobaczyć inną w podglądzie (termin minął w międzyczasie) → 409.
        var round = await _rounds.ResolveAsync(ct);
        if (round is null)
            return Error.Validation("Brak dostępnej rundy zakupowej w najbliższych dniach — spróbuj później.");
        var occ = round.Occurrence;
        if (expectedRoundStartsAtUtc is DateTime expected
            && Math.Abs((AsUtc(expected) - occ.StartsAtUtc).TotalSeconds) > 1)
            return Error.Conflict($"Minął termin graniczny wybranej rundy. Zamówienie trafiłoby do rundy " +
                $"{occ.LocalDate:dd.MM} o {occ.LocalTime:HH:mm} — sprawdź termin i potwierdź ponownie.");

        // Okno dostawy musi zaczynać się PO zakupach w rundzie (+ czas na kompletację).
        var slotStartUtc = RoundCalculator.ToUtc(slot.Date, slot.StartTime, round.TimeZone);
        if (slotStartUtc is null || slotStartUtc < round.EarliestDeliveryUtc)
        {
            var earliest = TimeZoneInfo.ConvertTimeFromUtc(round.EarliestDeliveryUtc, round.TimeZone);
            return Error.Validation($"Wybrany termin dostawy jest przed zakupami w rundzie {occ.LocalDate:dd.MM} " +
                $"o {occ.LocalTime:HH:mm}. Wybierz termin rozpoczynający się od {earliest:dd.MM HH:mm}.");
        }

        // Utrwalenie rundy PRZED zmianami koszyka/slotu (osobny zapis w tej samej transakcji).
        var roundEntity = await _rounds.EnsureRoundAsync(fulfillmentStoreId, round, ct);

        // Atomowe przejęcie koszyka: równoległy checkout TEGO SAMEGO koszyka czeka na blokadę wiersza, a potem
        // widzi, że koszyk jest już złożony (0 wierszy) — jeden koszyk = jedno zamówienie.
        var claimed = await _db.Carts.Where(c => c.Id == cart.Id && c.Status == CartStatus.Active)
            .ExecuteUpdateAsync(u => u.SetProperty(c => c.Status, CartStatus.CheckedOut), ct);
        if (claimed == 0)
        {
            if (!string.IsNullOrWhiteSpace(idempotencyKey)
                && await ExistingByIdempotencyKeyAsync(customerId, idempotencyKey, ct) is OrderDto sameRequest)
                return sameRequest;
            return Error.Conflict("Ten koszyk został już złożony jako zamówienie.");
        }

        // Rezerwacja slotu (limit). Odczyt mógł być nieaktualny — „pełny" sprawdzamy jeszcze pod blokadą wiersza.
        if (slot.HasCapacity) slot.Reserve();
        else if (await ReserveSlotLockedAsync(slot, ct) is Error full) return full;

        var lines = cart.Items
            .Select(i => new OrderLine(i.ProductId, i.ProductName, i.UnitPrice, i.Unit, i.Quantity))
            .ToList();

        var order = Order.Place(cart.StoreId, customerId, lines, store.CommissionRate, zone.DeliveryFee,
            deliveryZoneId, timeSlotId, deliveryAddress.Trim(), contactPhone.Trim(), paymentMode: paymentMode,
            fulfillmentStoreId: fulfillmentStoreId, deliveryPostalCode: normalizedPostal);
        order.AssignToRound(roundEntity.Id, roundEntity.StartsAtUtc, roundEntity.CutoffAtUtc);
        order.SetIdempotencyKey(string.IsNullOrWhiteSpace(idempotencyKey) ? null : idempotencyKey);

        cart.AssignCustomer(customerId);
        cart.MarkCheckedOut();

        _db.Orders.Add(order);
        _db.AddOutboxMessage(new OrderPlaced(order.Id, order.StoreId, customerId,
            order.Subtotal, order.CommissionAmount, order.DeliveryFee, order.Total, timeSlotId, paymentMode,
            order.FulfillmentStoreId), _events);

        for (var attempt = 1; ; attempt++)
        {
            try
            {
                await _db.SaveChangesAsync(ct);
                await tx.CommitAsync(ct);
                break;
            }
            catch (DbUpdateConcurrencyException ex) when (attempt < 3 && ex.Entries.All(e => e.Entity is TimeSlot))
            {
                // Inny checkout zmienił slot w międzyczasie (token xmin). Blokujemy wiersz slotu, czytamy aktualny
                // licznik i rezerwujemy ponownie, jeśli jest miejsce — 409 tylko przy faktycznie pełnym slocie.
                // (Nieudany zapis w transakcji cofa się do punktu zapisu EF, więc zamówienie zapisze się raz.)
                if (await ReserveSlotLockedAsync(slot, ct) is Error full) return full;
            }
            catch (DbUpdateException ex)
            {
                // Równoległe powtórzenie tego samego żądania (ten sam klucz) — oddajemy zamówienie zwycięzcy.
                if (!string.IsNullOrWhiteSpace(idempotencyKey)
                    && await ExistingByIdempotencyKeyAsync(customerId, idempotencyKey, ct) is OrderDto winner)
                    return winner;
                if (ex is DbUpdateConcurrencyException)
                    return Error.Conflict("Nie udało się zarezerwować terminu przy dużym ruchu — spróbuj ponownie.");
                throw;
            }
        }

        return OrderDto.From(order, slot, PurchasingRoundService.ToInfo(roundEntity));
    }

    /// <summary>
    /// Rezerwacja miejsca pod blokadą wiersza slotu (<c>FOR UPDATE</c>, do końca transakcji): stan i token xmin
    /// z bazy, potem rezerwacja. Pod blokadą nikt inny nie zmieni slotu, więc kolejny zapis nie trafi na konflikt.
    /// </summary>
    private async Task<Error?> ReserveSlotLockedAsync(TimeSlot slot, CancellationToken ct)
    {
        // Tabela zgodnie z mapowaniem w OrderingDbContext (schemat „ordering", tabela „time_slots"); Id jako parametr.
        await _db.Database.ExecuteSqlInterpolatedAsync(
            $"SELECT 1 FROM ordering.time_slots WHERE \"Id\" = {slot.Id} FOR UPDATE", ct);
        var entry = _db.Entry(slot);
        var current = await entry.GetDatabaseValuesAsync(ct);
        if (current is null) return Error.NotFound("Slot dostawy nie istnieje.");
        entry.OriginalValues.SetValues(current);
        entry.CurrentValues.SetValues(current);
        try
        {
            slot.Reserve();
            return null;
        }
        catch (OrderingDomainException ex) { return Error.Conflict(ex.Message); }
    }

    private async Task<OrderDto?> ExistingByIdempotencyKeyAsync(Guid customerId, string idempotencyKey, CancellationToken ct)
    {
        var existing = await _db.Orders.AsNoTracking().Include(o => o.Items).Include(o => o.History)
            .FirstOrDefaultAsync(o => o.CustomerId == customerId && o.IdempotencyKey == idempotencyKey, ct);
        return existing is null ? null
            : OrderDto.From(existing, round: await _rounds.InfoAsync(existing.PurchasingRoundId, ct));
    }

    public async Task<Result<OrderDto>> GetOrderAsync(Guid orderId, CancellationToken ct)
    {
        var order = await LoadOrderAsync(orderId, ct);
        if (order is null) return Error.NotFound("Zamówienie nie istnieje.");

        // Izolacja PII (telefon/adres): dostęp ma właściciel zamówienia, admin lub obsługa TEGO sklepu.
        // Kierowca NIE ma dostępu do dowolnych zamówień — dostęp per-przypisanie dojdzie z realnym UI kierowcy.
        var isOwner = _user.UserId == order.CustomerId;
        var isStaff = _user.Roles.Contains("Admin") || await IsOrderStaffAsync(order, ct);
        if (!isOwner && !isStaff) return Error.Forbidden("Brak dostępu do zamówienia.");

        // Dołącz okno dostawy (data + godziny slotu), by klient widział termin na śledzeniu.
        var slot = await _db.TimeSlots.AsNoTracking()
            .FirstOrDefaultAsync(s => s.Id == order.TimeSlotId, ct);
        var names = await StoreNamesAsync(new[] { order.StoreId }, ct);
        return OrderDto.From(order, slot, await _rounds.InfoAsync(order.PurchasingRoundId, ct),
            names.GetValueOrDefault(order.StoreId));
    }

    public async Task<IReadOnlyList<OrderDto>> ListMyOrdersAsync(CancellationToken ct)
    {
        if (_user.UserId is not Guid customerId) return Array.Empty<OrderDto>();
        var orders = await _db.Orders.AsNoTracking()
            .Include(o => o.Items).Include(o => o.History)
            .Where(o => o.CustomerId == customerId)
            .OrderByDescending(o => o.PlacedAtUtc).ToListAsync(ct);
        // Lista pokazuje termin dostawy i sklep (E3-5): sloty i nazwy jednym zapytaniem każde, bez N+1.
        // StoreId to witryna — w sieci klient widzi nazwę sieci, lokalizacja realizująca zostaje ukryta.
        var slotIds = orders.Select(o => o.TimeSlotId).Distinct().ToList();
        var slots = await _db.TimeSlots.AsNoTracking().Where(s => slotIds.Contains(s.Id)).ToDictionaryAsync(s => s.Id, ct);
        var names = await StoreNamesAsync(orders.Select(o => o.StoreId), ct);
        return orders.Select(o => OrderDto.From(o, slots.GetValueOrDefault(o.TimeSlotId), null,
            names.GetValueOrDefault(o.StoreId))).ToList();
    }

    // ---------------- Adresy klienta ----------------

    public async Task<IReadOnlyList<AddressDto>> ListMyAddressesAsync(CancellationToken ct)
    {
        if (_user.UserId is not Guid uid) return Array.Empty<AddressDto>();
        var list = await _db.CustomerAddresses.AsNoTracking().Where(a => a.CustomerId == uid)
            .OrderByDescending(a => a.IsDefault).ThenByDescending(a => a.CreatedAtUtc).ToListAsync(ct);
        return list.Select(AddressDto.From).ToList();
    }

    public async Task<Result<AddressDto>> AddAddressAsync(AddressInput input, CancellationToken ct)
    {
        if (_user.UserId is not Guid uid) return Error.Unauthorized("Wymagane logowanie.");
        CustomerAddress addr;
        try
        {
            var makeDefault = input.IsDefault || !await _db.CustomerAddresses.AnyAsync(a => a.CustomerId == uid, ct);
            addr = new CustomerAddress(uid, input.Label, input.Street, input.BuildingNo, input.ApartmentNo,
                input.PostalCode, input.City, input.Notes, input.Latitude, input.Longitude, makeDefault);
            if (makeDefault) await ClearOtherDefaultsAsync(uid, addr.Id, ct);
        }
        catch (OrderingDomainException ex) { return Error.Validation(ex.Message); }
        _db.CustomerAddresses.Add(addr);
        await _db.SaveChangesAsync(ct);
        return AddressDto.From(addr);
    }

    public async Task<Result<AddressDto>> UpdateAddressAsync(Guid id, AddressInput input, CancellationToken ct)
    {
        if (_user.UserId is not Guid uid) return Error.Unauthorized("Wymagane logowanie.");
        var addr = await _db.CustomerAddresses.FirstOrDefaultAsync(a => a.Id == id && a.CustomerId == uid, ct);
        if (addr is null) return Error.NotFound("Adres nie istnieje.");
        try { addr.Update(input.Label, input.Street, input.BuildingNo, input.ApartmentNo, input.PostalCode, input.City, input.Notes, input.Latitude, input.Longitude); }
        catch (OrderingDomainException ex) { return Error.Validation(ex.Message); }
        if (input.IsDefault && !addr.IsDefault) { addr.MakeDefault(); await ClearOtherDefaultsAsync(uid, addr.Id, ct); }
        await _db.SaveChangesAsync(ct);
        return AddressDto.From(addr);
    }

    public async Task<Result> DeleteAddressAsync(Guid id, CancellationToken ct)
    {
        if (_user.UserId is not Guid uid) return Result.Failure(Error.Unauthorized("Wymagane logowanie."));
        var addr = await _db.CustomerAddresses.FirstOrDefaultAsync(a => a.Id == id && a.CustomerId == uid, ct);
        if (addr is null) return Result.Failure(Error.NotFound("Adres nie istnieje."));
        _db.CustomerAddresses.Remove(addr);
        await _db.SaveChangesAsync(ct);
        return Result.Success();
    }

    public async Task<Result> SetDefaultAddressAsync(Guid id, CancellationToken ct)
    {
        if (_user.UserId is not Guid uid) return Result.Failure(Error.Unauthorized("Wymagane logowanie."));
        var addr = await _db.CustomerAddresses.FirstOrDefaultAsync(a => a.Id == id && a.CustomerId == uid, ct);
        if (addr is null) return Result.Failure(Error.NotFound("Adres nie istnieje."));
        addr.MakeDefault();
        await ClearOtherDefaultsAsync(uid, addr.Id, ct);
        await _db.SaveChangesAsync(ct);
        return Result.Success();
    }

    private async Task ClearOtherDefaultsAsync(Guid uid, Guid keepId, CancellationToken ct)
    {
        var others = await _db.CustomerAddresses.Where(a => a.CustomerId == uid && a.Id != keepId && a.IsDefault).ToListAsync(ct);
        foreach (var o in others) o.ClearDefault();
    }

    /// <summary>Statystyki platformy: liczba zamówień i GMV (suma wartości, bez anulowanych).</summary>
    public async Task<(int count, decimal gmv)> PlatformOrderStatsAsync(CancellationToken ct)
    {
        var count = await _db.Orders.CountAsync(ct);
        var gmv = await _db.Orders.Where(o => o.Status != OrderStatus.Cancelled)
            .SumAsync(o => (decimal?)o.Total, ct) ?? 0m;
        return (count, gmv);
    }

    /// <summary>Zbiór StoreId, które dowożą pod dany kod pocztowy (aktywna strefa: pusta lista kodów = wszędzie).</summary>
    public async Task<HashSet<Guid>> StoresServingPostalCodeAsync(string postalCode, CancellationToken ct)
    {
        var zones = await _db.DeliveryZones.AsNoTracking().Where(z => z.IsActive).ToListAsync(ct);
        var covered = zones.Where(z => z.Covers(postalCode)).Select(z => z.StoreId).ToHashSet();

        // Sieć sklepów — te same zasady co FulfillmentRouter: witryna z lokalizacjami obsługuje kod, gdy pokrywa go
        // strefa lokalizacji przyjmującej zamówienia (własne strefy witryny się nie liczą); lokalizacji nie zwracamy.
        var chain = await _db.CatalogStores.AsNoTracking().Where(s => s.ParentStoreId != null)
            .Select(s => new { s.Id, Parent = s.ParentStoreId!.Value, s.IsAcceptingOrders }).ToListAsync(ct);
        var storefronts = chain.Select(c => c.Parent).ToHashSet();
        var result = covered.Where(id => !storefronts.Contains(id)).ToHashSet();
        foreach (var loc in chain)
        {
            result.Remove(loc.Id);
            if (loc.IsAcceptingOrders && covered.Contains(loc.Id)) result.Add(loc.Parent);
        }
        return result;
    }

    public async Task<Result<IReadOnlyList<StoreOrderDto>>> ListStoreOrdersAsync(Guid storeId, string? status, CancellationToken ct)
    {
        // Izolacja najemcy: tylko admin lub pracownik TEGO sklepu.
        var guard = await EnsureCanManageStoreAsync(storeId, ct);
        if (guard.IsFailure) return guard.Error;

        // Witryna sieci: zamówienia wszystkich lokalizacji; lokalizacja: tylko realizowane przez nią.
        var query = _db.Orders.AsNoTracking().Include(o => o.Items).Include(o => o.History)
            .Where(o => o.StoreId == storeId || o.FulfillmentStoreId == storeId);
        if (Enum.TryParse<OrderStatus>(status, ignoreCase: true, out var parsed))
            query = query.Where(o => o.Status == parsed);

        var orders = await query.OrderByDescending(o => o.PlacedAtUtc).ToListAsync(ct);
        var names = await StoreNamesAsync(orders.Select(o => o.FulfillmentStoreId), ct);
        // Termin dostawy i runda zakupowa w liście (panel: „Dziś”, „Zamówienia” administratora) — po jednym zapytaniu.
        var slotIds = orders.Select(o => o.TimeSlotId).Distinct().ToList();
        var slots = await _db.TimeSlots.AsNoTracking().Where(s => slotIds.Contains(s.Id)).ToDictionaryAsync(s => s.Id, ct);
        var roundIds = orders.Where(o => o.PurchasingRoundId != null).Select(o => o.PurchasingRoundId!.Value).Distinct().ToList();
        var rounds = await _db.PurchasingRounds.AsNoTracking().Where(r => roundIds.Contains(r.Id)).ToDictionaryAsync(r => r.Id, ct);
        return Result.Success<IReadOnlyList<StoreOrderDto>>(orders
            .Select(o => new StoreOrderDto(
                OrderDto.From(o, slots.GetValueOrDefault(o.TimeSlotId),
                    o.PurchasingRoundId is Guid rid && rounds.TryGetValue(rid, out var r) ? PurchasingRoundService.ToInfo(r) : null),
                o.FulfillmentStoreId, names.GetValueOrDefault(o.FulfillmentStoreId)))
            .ToList());
    }

    /// <summary>
    /// Eksport zamówień sklepu do CSV dla księgowości — jeden wiersz na zamówienie
    /// (numer, data, status, liczba pozycji, wartości finansowe). Zakres dat po dacie złożenia
    /// (włącznie z dniem `to`); opcjonalny filtr statusu. Izolacja najemcy jak w podglądzie.
    /// </summary>
    public async Task<Result<string>> ExportStoreOrdersAsync(
        Guid storeId, string? status, DateOnly? from, DateOnly? to, CancellationToken ct)
    {
        var guard = await EnsureCanManageStoreAsync(storeId, ct);
        if (guard.IsFailure) return guard.Error;

        var query = _db.Orders.AsNoTracking().Where(o => o.StoreId == storeId || o.FulfillmentStoreId == storeId);
        if (Enum.TryParse<OrderStatus>(status, ignoreCase: true, out var parsed))
            query = query.Where(o => o.Status == parsed);
        if (from is { } fd)
        {
            var f = DateTime.SpecifyKind(fd.ToDateTime(TimeOnly.MinValue), DateTimeKind.Utc);
            query = query.Where(o => o.PlacedAtUtc >= f);
        }
        if (to is { } td)
        {
            var t = DateTime.SpecifyKind(td.AddDays(1).ToDateTime(TimeOnly.MinValue), DateTimeKind.Utc);
            query = query.Where(o => o.PlacedAtUtc < t);
        }

        var rows = await query.OrderBy(o => o.PlacedAtUtc)
            .Select(o => new
            {
                o.Id, o.PlacedAtUtc, o.Status, ItemCount = o.Items.Count,
                o.Subtotal, o.CommissionAmount, o.DeliveryFee, o.Total, o.Currency,
            }).ToListAsync(ct);

        var sb = new StringBuilder();
        sb.Append("numer;data;status;pozycje;produkty;prowizja;dostawa;suma;waluta\r\n");
        foreach (var r in rows)
        {
            sb.Append(r.Id).Append(';')
              .Append(r.PlacedAtUtc.ToString("yyyy-MM-dd HH:mm", CultureInfo.InvariantCulture)).Append(';')
              .Append(StatusLabel(r.Status)).Append(';')
              .Append(r.ItemCount.ToString(CultureInfo.InvariantCulture)).Append(';')
              .Append(Money(r.Subtotal)).Append(';')
              .Append(Money(r.CommissionAmount)).Append(';')
              .Append(Money(r.DeliveryFee)).Append(';')
              .Append(Money(r.Total)).Append(';')
              .Append(r.Currency).Append("\r\n");
        }
        return sb.ToString();

        static string Money(decimal v) => v.ToString("0.00", CultureInfo.InvariantCulture).Replace('.', ',');
        static string StatusLabel(OrderStatus s) => s switch
        {
            OrderStatus.Placed => "Złożone",
            OrderStatus.Confirmed => "Potwierdzone",
            OrderStatus.Picking => "Kompletowane",
            OrderStatus.ReadyForPickup => "Gotowe do odbioru",
            OrderStatus.InDelivery => "W dostawie",
            OrderStatus.Delivered => "Dostarczone",
            OrderStatus.Completed => "Zrealizowane",
            OrderStatus.Cancelled => "Anulowane",
            _ => s.ToString(),
        };
    }

    public async Task<Result<StoreOrderDto>> ChangeStatusAsync(Guid orderId, OrderAction action, CancellationToken ct,
        int? bagCount = null)
    {
        var order = await LoadOrderAsync(orderId, ct);
        if (order is null) return Error.NotFound("Zamówienie nie istnieje.");

        var authorize = await AuthorizeAsync(action, order, ct);
        if (authorize.IsFailure) return authorize.Error;
        if (bagCount is < 1 or > Order.MaxBags)
            return Error.Validation($"Liczba toreb musi mieścić się w przedziale 1–{Order.MaxBags}.");

        var by = _user.UserId;
        try
        {
            switch (action)
            {
                case OrderAction.Confirm: order.Confirm(by); break;
                case OrderAction.StartPicking: order.StartPicking(by); break;
                case OrderAction.Ready: order.MarkReadyForPickup(by, bagCount); break;
                case OrderAction.PickUp: order.PickUp(by); break;
                case OrderAction.Delivered: order.MarkDelivered(by); break;
                case OrderAction.Complete: order.Complete(by); break;
                case OrderAction.Cancel: order.Cancel(by); break;
            }
        }
        catch (OrderingDomainException ex)
        {
            return Error.Conflict(ex.Message);
        }

        // Gotowe do wydania: okno dostawy wybrane przez klienta idzie do modułu dostaw (bez danych osobowych).
        TimeSlot? slot = action == OrderAction.Ready
            ? await _db.TimeSlots.AsNoTracking().FirstOrDefaultAsync(s => s.Id == order.TimeSlotId, ct)
            : null;
        PublishStatusEvent(order, action, slot);
        await _db.SaveChangesAsync(ct);
        var names = await StoreNamesAsync(new[] { order.FulfillmentStoreId }, ct);
        return new StoreOrderDto(OrderDto.From(order), order.FulfillmentStoreId, names.GetValueOrDefault(order.FulfillmentStoreId));
    }

    private async Task<Dictionary<Guid, string>> StoreNamesAsync(IEnumerable<Guid> ids, CancellationToken ct)
    {
        var list = ids.Distinct().ToList();
        return await _db.CatalogStores.AsNoTracking().Where(s => list.Contains(s.Id)).ToDictionaryAsync(s => s.Id, s => s.Name, ct);
    }

    /// <summary>
    /// Publiczne odczyty stref/slotów/rundy sklepu: lokalizacja sieci jest niewidoczna dla klienta — anonim i obcy
    /// dostają 404; pracownik lokalizacji i właściciel sieci — dane (panel).
    /// </summary>
    public async Task<bool> CanReadStoreDeliveryDataAsync(Guid storeId, CancellationToken ct)
        => !await _router.IsLocationAsync(storeId, ct) || await _user.ManagesStoreOrChainAsync(_hierarchy, storeId, ct);

    /// <summary>Opcje dostawy witryny dla kodu: strefy, terminy i runda lokalizacji wybranej przez router — bez jej danych.</summary>
    public async Task<Result<DeliveryOptionsDto>> GetDeliveryOptionsAsync(Guid storefrontId, string? postalCode, double? lat, double? lng,
        CancellationToken ct)
    {
        if (!await _db.CatalogStores.AsNoTracking().AnyAsync(s => s.Id == storefrontId && s.ParentStoreId == null, ct))
            return Error.NotFound("Sklep nie istnieje."); // nieznany sklep albo lokalizacja sieci
        var postal = FulfillmentRouter.NormalizePostal(postalCode);
        if (postal is null) return Error.Validation("Kod pocztowy ma format 00-000.");
        if (await _router.ResolveAsync(storefrontId, postal, lat, lng, ct) is not Guid location)
            return new DeliveryOptionsDto(false, "not_served", Array.Empty<DeliveryOptionZoneDto>(), Array.Empty<DeliveryOptionSlotDto>(), null);
        var covering = await _db.DeliveryZones.AsNoTracking().Where(z => z.StoreId == location && z.IsActive).ToListAsync(ct);
        var serving = covering.Where(z => z.Covers(postal)).OrderBy(z => z.Name).ToList();
        var zoneIds = serving.Select(z => z.Id).ToHashSet();
        var optionZones = serving.Select(z => new DeliveryOptionZoneDto(z.Id, "Dostawa", z.DeliveryFee)).ToList();
        var round = await _rounds.PreviewAsync(location, ct);
        var preview = round.IsSuccess ? round.Value : null;
        // Tylko terminy, które checkout przyjmie: start okna od najwcześniejszej dostawy po rundzie (czas lokalny sieci);
        // bez dostępnej rundy — żadnych (zamówienie i tak zostałoby odrzucone).
        var earliest = preview is { Available: true } ? preview.EarliestDelivery : null;
        var slots = earliest is null
            ? new List<DeliveryOptionSlotDto>()
            : (await ListAvailableSlotsAsync(location, null, null, ct))
                .Where(t => zoneIds.Contains(t.DeliveryZoneId)
                    && (t.Date > earliest.LocalDate || (t.Date == earliest.LocalDate && t.StartTime >= earliest.LocalTime)))
                .Select(t => new DeliveryOptionSlotDto(t.Id, t.DeliveryZoneId, t.Date, t.StartTime, t.EndTime, t.MaxOrders, t.ReservedCount, t.RemainingCapacity))
                .ToList();
        return new DeliveryOptionsDto(true, null, optionZones, slots, preview);
    }

    // ---------------- Pomocnicze ----------------

    private Task<Cart?> LoadCartAsync(Guid cartId, CancellationToken ct)
        => _db.Carts.Include(c => c.Items).FirstOrDefaultAsync(c => c.Id == cartId, ct);

    /// <summary>
    /// Awaryjna zmiana statusu zamówienia przez administratora Dowózka.pl (za sklep). Osobna akcja od zwykłych
    /// przejść: wymaga powodu (10–300 znaków, bez danych klienta), który trafia do dziennika zdarzeń. Odbiór
    /// i dostarczenie zostają w module dostaw (tam jest osobna akcja awaryjna kierowcy).
    /// </summary>
    public async Task<Result<StoreOrderDto>> AdminOverrideAsync(Guid orderId, string action, string? reason, CancellationToken ct)
    {
        if (!_user.Roles.Contains("Admin")) return Error.Forbidden("Zmiana awaryjna jest dostępna tylko dla administratora.");
        var r = (reason ?? "").Trim();
        if (r.Length is < 10 or > 300) return Error.Validation("Podaj powód zmiany awaryjnej (10–300 znaków, bez danych klienta).");
        OrderAction? parsed = action switch
        {
            "confirm" => OrderAction.Confirm,
            "start-picking" => OrderAction.StartPicking,
            "ready" => OrderAction.Ready,
            "cancel" => OrderAction.Cancel,
            _ => null,
        };
        if (parsed is null) return Error.Validation("Dozwolone: confirm, start-picking, ready, cancel.");
        return await ChangeStatusAsync(orderId, parsed.Value, ct);
    }

    private Task<Order?> LoadOrderAsync(Guid orderId, CancellationToken ct)
        => _db.Orders.Include(o => o.Items).Include(o => o.History).FirstOrDefaultAsync(o => o.Id == orderId, ct);

    private bool OwnsCart(Cart cart, string token)
        => cart.CartToken == token || (_user.UserId is Guid uid && cart.CustomerId == uid);

    private async Task<Result> EnsureCanManageStoreAsync(Guid storeId, CancellationToken ct)
        => await _user.ManagesStoreOrChainAsync(_hierarchy, storeId, ct)
            ? Result.Success()
            : Result.Failure(Error.Forbidden("Brak uprawnień do zarządzania tym sklepem."));

    /// <summary>Strefy i terminy dostaw ustawia administrator sklepu (albo właściciel sieci / Admin), nie pracownik.</summary>
    private async Task<Result> EnsureCanAdministerStoreAsync(Guid storeId, CancellationToken ct)
        => await _user.AdministersStoreOrChainAsync(_hierarchy, storeId, ct)
            ? Result.Success()
            : Result.Failure(Error.Forbidden("Strefy i terminy dostaw zmienia administrator sklepu."));

    /// <summary>Obsługa sklepu: witryna zamówienia (właściciel sieci) albo lokalizacja realizująca (i jej sieć).</summary>
    private async Task<bool> IsOrderStaffAsync(Order order, CancellationToken ct)
        => (_user.Roles.Contains("StoreEmployee") || _user.Roles.Contains("StoreAdmin"))
           && (_user.ManagesStore(order.StoreId) || await _user.ManagesStoreOrChainAsync(_hierarchy, order.FulfillmentStoreId, ct));

    private async Task<Result> AuthorizeAsync(OrderAction action, Order order, CancellationToken ct)
    {
        var isAdmin = _user.Roles.Contains("Admin");
        var isStoreStaff = await IsOrderStaffAsync(order, ct);

        // Odbiór i dostarczenie prowadzi WYŁĄCZNIE moduł dostaw (przypisany kierowca → OrderPickedUp/OrderDelivered);
        // bezpośrednia zmiana tych statusów tutaj ominęłaby sprawdzenie przypisania dostawy.
        if (action is OrderAction.PickUp or OrderAction.Delivered)
            return Result.Failure(Error.Forbidden("Odbiór i dostarczenie potwierdza przypisany kierowca w module dostaw."));

        var allowed = isAdmin || isStoreStaff; // Confirm, StartPicking, Ready, Complete, Cancel
        return allowed ? Result.Success() : Result.Failure(Error.Forbidden("Brak uprawnień do tej operacji."));
    }

    private void PublishStatusEvent(Order order, OrderAction action, TimeSlot? slot)
    {
        switch (action)
        {
            case OrderAction.Ready:
                _db.AddOutboxMessage(new OrderReadyForPickup(order.Id, order.StoreId,
                    slot?.Date, slot?.StartTime, slot?.EndTime, order.FulfillmentStoreId, order.BagCount), _events);
                break;
            case OrderAction.PickUp:
                _db.AddOutboxMessage(new OrderPickedUp(order.Id, order.StoreId), _events);
                break;
            case OrderAction.Delivered:
                _db.AddOutboxMessage(new OrderDelivered(order.Id, order.StoreId), _events);
                break;
            case OrderAction.Cancel:
                _db.AddOutboxMessage(new OrderCancelled(order.Id, order.StoreId), _events);
                break;
        }
    }
}
