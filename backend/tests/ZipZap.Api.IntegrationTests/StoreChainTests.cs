using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using FluentAssertions;
using Microsoft.Extensions.DependencyInjection;
using Xunit;
using ZipZap.Modules.Catalog.Domain;
using ZipZap.Modules.Catalog.Infrastructure;
using ZipZap.Modules.Ordering.Domain.ReadModel;
using ZipZap.Modules.Ordering.Infrastructure;

namespace ZipZap.Api.IntegrationTests;

/// <summary>
/// Sieć sklepów (plan docs/redesign/plany/siec-sklepow.md): witryna ze wspólną ofertą, lokalizacje jako punkty realizacji,
/// przydział strefa → najbliższa → kolejność, ukrycie lokalizacji przed klientem, zakresy uprawnień, zgodność wstecz.
/// </summary>
[Collection("api")]
public sealed class StoreChainTests
{
    private readonly ApiFactory _f;
    public StoreChainTests(ApiFactory f) => _f = f;

    private sealed record IdDto(Guid id);
    private sealed record CartDto(Guid id, string cartToken);
    private sealed record StoreDto(Guid id, string name);

    /// <summary>Witryna + 2 lokalizacje (A: 34-721, priorytet 1; B: 34-721 i 34-700, priorytet 2) z terminami.</summary>
    private sealed record Chain(string AdminToken, Guid Storefront, Guid LocA, Guid LocB, Guid ZoneA, Guid ZoneB, Guid ZoneB2,
        Guid SlotA, Guid SlotB, Guid SlotB2, Guid ProductId);

    private async Task<Chain> ChainAsync()
    {
        var admin = await _f.LoginAdminAsync();
        var ac = _f.Authed(admin.accessToken);
        var storefront = Guid.Parse(await _f.CreateStoreAsync(admin.accessToken, $"Siec {Guid.NewGuid():N}"[..16]));
        async Task<Guid> Loc(string name, double lat, double lng, int prio)
        {
            var r = await ac.PostAsJsonAsync("/api/catalog/stores", new
            {
                name = $"{name} {Guid.NewGuid():N}"[..20], city = "Raba Wyżna", commissionRate = 0.10m, minimumOrderValue = 0m,
                latitude = lat, longitude = lng, parentStoreId = storefront, fulfillmentPriority = prio,
            });
            r.EnsureSuccessStatusCode();
            return (await r.Content.ReadFromJsonAsync<IdDto>())!.id;
        }
        var locA = await Loc("Lok A", 49.5662, 19.8806, 1);
        var locB = await Loc("Lok B", 49.6076, 19.9521, 2);

        var productId = Guid.NewGuid();
        using (var scope = _f.Services.CreateScope())
        {
            var db = scope.ServiceProvider.GetRequiredService<OrderingDbContext>();
            async Task View(Guid id, Guid? parent, double? lat, double? lng, int prio)
            {
                var v = await db.CatalogStores.FindAsync(id);
                if (v is null) db.CatalogStores.Add(v = new CatalogStoreView { Id = id });
                v.Name = id == storefront ? "Rapacz Market IT" : (id == locA ? "Raba Wyżna IT" : "Rabka IT");
                v.CommissionRate = 0.10m; v.MinimumOrderValue = 0m; v.IsActive = true; v.Status = "Open";
                v.ParentStoreId = parent; v.Latitude = lat; v.Longitude = lng; v.FulfillmentPriority = prio;
            }
            await View(storefront, null, null, null, 0);
            await View(locA, storefront, 49.5662, 19.8806, 1);
            await View(locB, storefront, 49.6076, 19.9521, 2);
            db.CatalogProducts.Add(new CatalogProductView { Id = productId, StoreId = storefront, Name = "Chleb", Price = 6.49m, IsAvailable = true });
            await db.SaveChangesAsync();
        }

        async Task<Guid> Zone(Guid store, string name, string[] codes)
        {
            var r = await ac.PostAsJsonAsync($"/api/ordering/stores/{store}/zones", new { name, deliveryFee = 9.90m, postalCodes = codes });
            r.EnsureSuccessStatusCode();
            return (await r.Content.ReadFromJsonAsync<IdDto>())!.id;
        }
        async Task<Guid> Slot(Guid store, Guid zone)
        {
            var r = await ac.PostAsJsonAsync($"/api/ordering/stores/{store}/slots", new
            {
                deliveryZoneId = zone, date = DateOnly.FromDateTime(DateTime.UtcNow.Date.AddDays(3)).ToString("yyyy-MM-dd"),
                startTime = "18:00:00", endTime = "20:00:00", maxOrders = 20,
            });
            r.EnsureSuccessStatusCode();
            return (await r.Content.ReadFromJsonAsync<IdDto>())!.id;
        }
        var zoneA = await Zone(locA, "Gmina Raba Wyżna", new[] { "34-721" });
        var zoneB = await Zone(locB, "Rabka", new[] { "34-721", "34-700" });
        var zoneB2 = await Zone(locB, "Rabka dalej", new[] { "34-700" });
        return new Chain(admin.accessToken, storefront, locA, locB, zoneA, zoneB, zoneB2,
            await Slot(locA, zoneA), await Slot(locB, zoneB), await Slot(locB, zoneB2), productId);
    }

    private async Task<(Guid cart, string token, HttpClient client)> CartAsync(Chain c)
    {
        var customer = await _f.RegisterCustomerAsync();
        var cc = _f.Authed(customer.accessToken);
        var cart = (await (await cc.PostAsJsonAsync("/api/ordering/carts", new { storeId = c.Storefront })).Content.ReadFromJsonAsync<CartDto>())!;
        (await cc.PostAsJsonAsync($"/api/ordering/carts/{cart.id}/items?token={cart.cartToken}", new { productId = c.ProductId, quantity = 1 }))
            .EnsureSuccessStatusCode();
        return (cart.id, cart.cartToken, cc);
    }

    private static Task<HttpResponseMessage> Checkout(HttpClient cc, Guid cart, string token, Guid zone, Guid slot, string? postal,
        double? lat = null, double? lng = null)
        => cc.PostAsJsonAsync($"/api/ordering/carts/{cart}/checkout", new
        {
            token, deliveryZoneId = zone, timeSlotId = slot, deliveryAddress = $"Raba Wyżna 1, {postal ?? "34-721"} Raba Wyżna",
            contactPhone = "600100200", consentAccepted = true, postalCode = postal, latitude = lat, longitude = lng,
        });

    [Fact]
    public async Task Locations_are_hidden_from_customers_in_catalog()
    {
        var c = await ChainAsync();
        var anon = _f.Anon();
        var list = await anon.GetFromJsonAsync<List<StoreDto>>("/api/catalog/stores");
        list!.Select(s => s.id).Should().Contain(c.Storefront).And.NotContain(new[] { c.LocA, c.LocB });

        var viaLocation = await anon.GetFromJsonAsync<StoreDto>($"/api/catalog/stores/{c.LocA}");
        viaLocation!.id.Should().Be(c.Storefront, "lokalizacja (np. stary QR) otwiera witrynę");

        (await anon.GetAsync($"/api/catalog/stores/{c.LocA}/products")).StatusCode.Should().Be(HttpStatusCode.NotFound);
        (await anon.GetAsync($"/api/catalog/stores/{c.LocA}/categories")).StatusCode.Should().Be(HttpStatusCode.NotFound);

        // Produkt lokalizacji sprzed przepięcia — publicznie nie istnieje.
        Guid legacyId;
        using (var scope = _f.Services.CreateScope())
        {
            var cdb = scope.ServiceProvider.GetRequiredService<CatalogDbContext>();
            var p = Product.Create(c.LocA, null, "Stary produkt", null, 1m, "PLN", "szt", null, null, null);
            cdb.Products.Add(p);
            await cdb.SaveChangesAsync();
            legacyId = p.Id;
        }
        (await anon.GetAsync($"/api/catalog/products/{legacyId}")).StatusCode.Should().Be(HttpStatusCode.NotFound);
    }

    [Fact]
    public async Task Location_catalog_cannot_be_edited_and_parent_is_immutable()
    {
        var c = await ChainAsync();
        var ac = _f.Authed(c.AdminToken);
        (await ac.PostAsJsonAsync($"/api/catalog/stores/{c.LocA}/products", new { name = "X", price = 1m }))
            .StatusCode.Should().Be(HttpStatusCode.BadRequest);
        (await ac.PostAsJsonAsync($"/api/catalog/stores/{c.LocA}/categories", new { name = "X", sortOrder = 0 }))
            .StatusCode.Should().Be(HttpStatusCode.BadRequest);
        (await ac.PatchAsync($"/api/catalog/stores/{c.LocA}", JsonContent.Create(new { parentStoreId = c.LocB })))
            .StatusCode.Should().Be(HttpStatusCode.BadRequest);
        // Jeden poziom: lokalizacja nie może mieć lokalizacji.
        (await ac.PostAsJsonAsync("/api/catalog/stores", new { name = "Wnuk", city = "X", commissionRate = 0.1m, minimumOrderValue = 0m, parentStoreId = c.LocA }))
            .StatusCode.Should().Be(HttpStatusCode.BadRequest);
        // Strefa lokalizacji bez kodów („wszędzie") — zabroniona.
        (await ac.PostAsJsonAsync($"/api/ordering/stores/{c.LocA}/zones", new { name = "Wszędzie", deliveryFee = 9.90m, postalCodes = (string[]?)null }))
            .StatusCode.Should().Be(HttpStatusCode.BadRequest);
    }

    [Fact]
    public async Task Delivery_options_route_by_zone_then_location_then_priority_without_revealing_location()
    {
        var c = await ChainAsync();
        var anon = _f.Anon();
        // Termin dziś 00:00 jest przed najbliższą rundą — checkout by go odrzucił, więc opcje go nie pokazują.
        var early = await _f.Authed(c.AdminToken).PostAsJsonAsync($"/api/ordering/stores/{c.LocB}/slots", new
        {
            deliveryZoneId = c.ZoneB, date = DateOnly.FromDateTime(DateTime.UtcNow.Date).ToString("yyyy-MM-dd"),
            startTime = "00:00:00", endTime = "01:00:00", maxOrders = 20,
        });
        early.EnsureSuccessStatusCode();
        var earlyId = (await early.Content.ReadFromJsonAsync<IdDto>())!.id;
        // 34-700 obejmuje tylko B.
        var onlyB = await anon.GetStringAsync($"/api/ordering/storefronts/{c.Storefront}/delivery-options?postalCode=34700");
        onlyB.Should().Contain(c.ZoneB.ToString()).And.Contain(c.SlotB.ToString()).And.NotContain(earlyId.ToString());
        onlyB.Should().NotContain(c.LocB.ToString()).And.NotContain("Rabka IT").And.NotContain("Rabka\"");
        // 34-721 obejmują A i B: bez położenia → priorytet (A = 1).
        var tie = await anon.GetStringAsync($"/api/ordering/storefronts/{c.Storefront}/delivery-options?postalCode=34-721");
        tie.Should().Contain(c.ZoneA.ToString()).And.NotContain(c.ZoneB.ToString());
        // Z położeniem przy B → B.
        var near = await anon.GetStringAsync($"/api/ordering/storefronts/{c.Storefront}/delivery-options?postalCode=34-721&lat=49.6070&lng=19.9500");
        near.Should().Contain(c.ZoneB.ToString()).And.NotContain(c.ZoneA.ToString());
        // Nieobsługiwany kod.
        using var doc = JsonDocument.Parse(await anon.GetStringAsync($"/api/ordering/storefronts/{c.Storefront}/delivery-options?postalCode=99-999"));
        doc.RootElement.GetProperty("served").GetBoolean().Should().BeFalse();
        (await anon.GetAsync($"/api/ordering/storefronts/{c.Storefront}/delivery-options?postalCode=34")).StatusCode.Should().Be(HttpStatusCode.BadRequest);
        (await anon.GetAsync($"/api/ordering/storefronts/{c.LocA}/delivery-options?postalCode=34-721")).StatusCode.Should().Be(HttpStatusCode.NotFound);

        // Lista „dowożą pod Twój kod" (klient z zapisanym adresem): witryna wg stref lokalizacji, bez lokalizacji.
        var served = await anon.GetFromJsonAsync<List<StoreDto>>("/api/stores/serving?postalCode=34-700");
        served!.Select(s => s.id).Should().Contain(c.Storefront).And.NotContain(new[] { c.LocA, c.LocB });
        var notServed = await anon.GetFromJsonAsync<List<StoreDto>>("/api/stores/serving?postalCode=99-999");
        notServed!.Select(s => s.id).Should().NotContain(c.Storefront);
    }

    [Fact]
    public async Task Location_delivery_data_is_404_for_anonymous_and_strangers_but_visible_to_scoped_staff()
    {
        var c = await ChainAsync();
        var empA = _f.Authed((await _f.CreateEmployeeAsync(c.AdminToken, c.LocA.ToString())).accessToken);
        var owner = _f.Authed((await _f.CreateEmployeeAsync(c.AdminToken, c.Storefront.ToString())).accessToken);
        foreach (var path in new[] { $"/api/ordering/stores/{c.LocB}/zones", $"/api/ordering/stores/{c.LocB}/slots", $"/api/ordering/stores/{c.LocB}/purchasing-round" })
        {
            (await _f.Anon().GetAsync(path)).StatusCode.Should().Be(HttpStatusCode.NotFound, path);
            (await empA.GetAsync(path)).StatusCode.Should().Be(HttpStatusCode.NotFound, $"obcy pracownik: {path}");
            (await owner.GetAsync(path)).StatusCode.Should().Be(HttpStatusCode.OK, $"właściciel sieci: {path}");
        }
        (await empA.GetAsync($"/api/ordering/stores/{c.LocA}/zones")).StatusCode.Should().Be(HttpStatusCode.OK);
    }

    [Fact]
    public async Task Checkout_assigns_location_hides_it_from_customer_and_shows_it_to_stores()
    {
        var c = await ChainAsync();
        var (cart, token, cc) = await CartAsync(c);
        var resp = await Checkout(cc, cart, token, c.ZoneB, c.SlotB, "34-700");
        resp.StatusCode.Should().Be(HttpStatusCode.OK, await resp.Content.ReadAsStringAsync());
        var body = await resp.Content.ReadAsStringAsync();
        body.Should().NotContainEquivalentOf("fulfillment").And.NotContain(c.LocB.ToString());
        var orderId = JsonDocument.Parse(body).RootElement.GetProperty("id").GetGuid();
        (await cc.GetStringAsync($"/api/ordering/orders/{orderId}")).Should().NotContainEquivalentOf("fulfillment");
        var mineJson = await cc.GetStringAsync("/api/ordering/orders/mine");
        mineJson.Should().NotContainEquivalentOf("fulfillment").And.NotContain("Lok B").And.NotContain("Rabka IT", "lista klienta nie zdradza lokalizacji");
        // E3-5: lista pokazuje nazwę witryny (sieci) i termin dostawy — bez osobnego odczytu każdego zamówienia.
        var listed = JsonDocument.Parse(mineJson).RootElement.EnumerateArray().Single(o => o.GetProperty("id").GetGuid() == orderId);
        // Nazwa witryny w modelu odczytu: z projekcji („Siec …") albo z zasiewu testu — obie to witryna, nie lokalizacja.
        listed.GetProperty("storeName").GetString().Should().Match(n => n == "Rapacz Market IT" || n.StartsWith("Siec "));
        listed.GetProperty("deliveryDate").ValueKind.Should().Be(JsonValueKind.String);
        listed.GetProperty("deliveryStartTime").ValueKind.Should().Be(JsonValueKind.String);
        var single = JsonDocument.Parse(await cc.GetStringAsync($"/api/ordering/orders/{orderId}")).RootElement;
        single.GetProperty("storeName").GetString().Should().Be(listed.GetProperty("storeName").GetString());

        var empA = _f.Authed((await _f.CreateEmployeeAsync(c.AdminToken, c.LocA.ToString())).accessToken);
        var empB = _f.Authed((await _f.CreateEmployeeAsync(c.AdminToken, c.LocB.ToString())).accessToken);
        var owner = _f.Authed((await _f.CreateEmployeeAsync(c.AdminToken, c.Storefront.ToString())).accessToken);
        var bOrders = JsonDocument.Parse(await empB.GetStringAsync($"/api/ordering/stores/{c.LocB}/orders")).RootElement.EnumerateArray().ToList();
        var mine = bOrders.Single(o => o.GetProperty("order").GetProperty("id").GetGuid() == orderId);
        mine.GetProperty("fulfillmentStoreId").GetGuid().Should().Be(c.LocB);
        mine.GetProperty("fulfillmentStoreName").GetString().Should().StartWith("Lok B", "panel pokazuje „Realizuje: …\"");
        (await empA.GetAsync($"/api/ordering/stores/{c.LocB}/orders")).StatusCode.Should().Be(HttpStatusCode.Forbidden);
        (await empA.GetStringAsync($"/api/ordering/stores/{c.LocA}/orders")).Should().NotContain(orderId.ToString());
        (await owner.GetStringAsync($"/api/ordering/stores/{c.Storefront}/orders")).Should().Contain(orderId.ToString());
        (await owner.GetStringAsync($"/api/ordering/stores/{c.LocB}/orders")).Should().Contain(orderId.ToString(), "właściciel sieci widzi lokalizacje");
    }

    [Fact]
    public async Task Checkout_rejects_old_clients_mismatched_location_and_foreign_zone_slot()
    {
        var c = await ChainAsync();
        var (cart, token, cc) = await CartAsync(c);
        var old = await Checkout(cc, cart, token, c.ZoneB, c.SlotB, postal: null);
        old.StatusCode.Should().Be(HttpStatusCode.BadRequest);
        (await old.Content.ReadAsStringAsync()).Should().Contain("validation.update_required");

        // Router dla 34-700 wybiera B — strefa A → 409 (zmiana lokalizacji realizującej).
        (await Checkout(cc, cart, token, c.ZoneA, c.SlotA, "34-700")).StatusCode.Should().Be(HttpStatusCode.Conflict);
        // Termin innej strefy tej samej lokalizacji → 404.
        (await Checkout(cc, cart, token, c.ZoneB, c.SlotB2, "34-700")).StatusCode.Should().Be(HttpStatusCode.NotFound);
        // Kod spoza wszystkich stref → 400.
        (await Checkout(cc, cart, token, c.ZoneB, c.SlotB, "99-999")).StatusCode.Should().Be(HttpStatusCode.BadRequest);
        // Nieprawidłowy format kodu → 400.
        (await Checkout(cc, cart, token, c.ZoneB, c.SlotB, "3470")).StatusCode.Should().Be(HttpStatusCode.BadRequest);
        // Kod w adresie inny niż kod przydziału → 400 (zamówienie nie trafi do lokalizacji spoza adresu).
        var mismatch = await cc.PostAsJsonAsync($"/api/ordering/carts/{cart}/checkout", new
        {
            token, deliveryZoneId = c.ZoneB, timeSlotId = c.SlotB, deliveryAddress = "Klikuszowa 10, 34-404 Klikuszowa",
            contactPhone = "600100200", consentAccepted = true, postalCode = "34-700",
        });
        mismatch.StatusCode.Should().Be(HttpStatusCode.BadRequest);
        (await mismatch.Content.ReadAsStringAsync()).Should().Contain("nie zgadza się z adresem");
        // Nieznana witryna → 404, nie „nie dowozimy".
        (await _f.Anon().GetAsync($"/api/ordering/storefronts/{Guid.NewGuid()}/delivery-options?postalCode=34-700"))
            .StatusCode.Should().Be(HttpStatusCode.NotFound);
    }

    [Fact]
    public async Task Location_legal_documents_are_the_storefronts()
    {
        var c = await ChainAsync();
        (await _f.Authed(c.AdminToken).PutAsJsonAsync($"/api/stores/{c.Storefront}/legal", new
        {
            termsUrl = "https://rapacz.example.test/regulamin", privacyUrl = "https://rapacz.example.test/prywatnosc", requiresAcceptance = false,
        })).EnsureSuccessStatusCode();
        (await _f.Anon().GetStringAsync($"/api/stores/{c.LocA}/legal")).Should().Contain("rapacz.example.test/regulamin");
        // Zapis dokumentów lokalizacji byłby martwy (odczyt i zgoda biorą witrynę) — odrzucony.
        (await _f.Authed(c.AdminToken).PutAsJsonAsync($"/api/stores/{c.LocA}/legal", new
        {
            termsUrl = "https://lok.example.test/r", privacyUrl = "https://lok.example.test/p", requiresAcceptance = false,
        })).StatusCode.Should().Be(HttpStatusCode.BadRequest);
    }

    [Fact]
    public async Task Chain_owner_manages_location_profile_readiness_and_support_code()
    {
        var c = await ChainAsync();
        var owner = _f.Authed((await _f.CreateEmployeeAsync(c.AdminToken, c.Storefront.ToString())).accessToken);
        var empA = _f.Authed((await _f.CreateEmployeeAsync(c.AdminToken, c.LocA.ToString())).accessToken);
        (await owner.PatchAsync($"/api/catalog/stores/{c.LocB}", JsonContent.Create(new { fulfillmentPriority = 7 })))
            .StatusCode.Should().Be(HttpStatusCode.OK);
        (await owner.GetAsync($"/api/stores/{c.LocB}/readiness")).StatusCode.Should().Be(HttpStatusCode.OK);
        (await owner.GetAsync($"/api/stores/{c.LocB}/support-code")).StatusCode.Should().Be(HttpStatusCode.OK);
        // Pracownik lokalizacji nie zarządza sąsiednią lokalizacją ani witryną.
        (await empA.PatchAsync($"/api/catalog/stores/{c.LocB}", JsonContent.Create(new { fulfillmentPriority = 1 })))
            .StatusCode.Should().Be(HttpStatusCode.Forbidden);
        (await empA.PatchAsync($"/api/catalog/stores/{c.Storefront}", JsonContent.Create(new { status = "Open" })))
            .StatusCode.Should().Be(HttpStatusCode.Forbidden);
        (await empA.GetAsync($"/api/stores/{c.LocB}/readiness")).StatusCode.Should().Be(HttpStatusCode.Forbidden);
        var tree = JsonDocument.Parse(await owner.GetStringAsync("/api/catalog/admin/store-tree")).RootElement.EnumerateArray();
        tree.Single(n => n.GetProperty("id").GetGuid() == c.LocB).GetProperty("fulfillmentPriority").GetInt32().Should().Be(7);
    }

    [Fact]
    public async Task Store_tree_scopes_by_role()
    {
        var c = await ChainAsync();
        var empA = _f.Authed((await _f.CreateEmployeeAsync(c.AdminToken, c.LocA.ToString())).accessToken);
        var owner = _f.Authed((await _f.CreateEmployeeAsync(c.AdminToken, c.Storefront.ToString())).accessToken);
        var ownerTree = await owner.GetStringAsync("/api/catalog/admin/store-tree");
        ownerTree.Should().Contain(c.LocA.ToString()).And.Contain(c.LocB.ToString());
        var aTree = JsonDocument.Parse(await empA.GetStringAsync("/api/catalog/admin/store-tree")).RootElement.EnumerateArray().ToList();
        aTree.Select(n => n.GetProperty("id").GetGuid()).Should().Contain(c.LocA).And.NotContain(c.LocB);
        aTree.Single(n => n.GetProperty("id").GetGuid() == c.Storefront).GetProperty("canManage").GetBoolean().Should().BeFalse();
        (await _f.Anon().GetAsync("/api/catalog/admin/store-tree")).StatusCode.Should().Be(HttpStatusCode.Unauthorized);
    }

    [Fact]
    public async Task Location_staff_fulfil_and_delivery_belongs_to_the_location()
    {
        var c = await ChainAsync();
        var (cart, token, cc) = await CartAsync(c);
        var placed = await Checkout(cc, cart, token, c.ZoneB, c.SlotB, "34-700");
        placed.EnsureSuccessStatusCode();
        var orderId = JsonDocument.Parse(await placed.Content.ReadAsStringAsync()).RootElement.GetProperty("id").GetGuid();

        var empA = _f.Authed((await _f.CreateEmployeeAsync(c.AdminToken, c.LocA.ToString())).accessToken);
        var empB = _f.Authed((await _f.CreateEmployeeAsync(c.AdminToken, c.LocB.ToString())).accessToken);
        var owner = _f.Authed((await _f.CreateEmployeeAsync(c.AdminToken, c.Storefront.ToString())).accessToken);
        (await empA.PostAsync($"/api/ordering/orders/{orderId}/confirm", null)).StatusCode.Should().Be(HttpStatusCode.Forbidden,
            "pracownik innej lokalizacji nie obsługuje zamówienia");
        foreach (var step in new[] { "confirm", "start-picking", "ready" })
            (await empB.PostAsync($"/api/ordering/orders/{orderId}/{step}", null)).EnsureSuccessStatusCode();

        await DeliveryScenario.WaitForDeliveryAsync(_f, orderId);
        using (var scope = _f.Services.CreateScope())
        {
            var ddb = scope.ServiceProvider.GetRequiredService<ZipZap.Modules.Delivery.Infrastructure.DeliveryDbContext>();
            var d = ddb.Deliveries.Single(x => x.OrderId == orderId);
            d.StoreId.Should().Be(c.LocB, "dostawa należy do lokalizacji realizującej");
        }
        (await owner.GetAsync($"/api/delivery/orders/{orderId}")).StatusCode.Should().Be(HttpStatusCode.OK, "właściciel sieci");
        (await empA.GetAsync($"/api/delivery/orders/{orderId}")).StatusCode.Should().Be(HttpStatusCode.Forbidden);
    }
}
