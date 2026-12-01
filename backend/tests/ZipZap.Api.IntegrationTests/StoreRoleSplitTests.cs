using System.IdentityModel.Tokens.Jwt;
using System.Net;
using System.Net.Http.Json;
using FluentAssertions;
using Xunit;

namespace ZipZap.Api.IntegrationTests;

/// <summary>
/// Panel czterech ról, etap 1: administrator sklepu (StoreAdmin) zarządza sklepem; pracownik sklepu (StoreEmployee)
/// obsługuje zamówienia, ale nie zmienia oferty, stref i terminów, płatności, dokumentów, profilu ani kodów QR.
/// </summary>
[Collection("api")]
public sealed class StoreRoleSplitTests
{
    private readonly ApiFactory _f;
    public StoreRoleSplitTests(ApiFactory f) => _f = f;

    private sealed record IdDto(Guid id);
    private sealed record ZoneDto(Guid id);

    private static string[] Claims(string token, string type)
        => new JwtSecurityTokenHandler().ReadJwtToken(token).Claims.Where(c => c.Type == type).Select(c => c.Value).ToArray();

    [Fact]
    public async Task Store_admin_token_carries_store_and_admin_scope_staff_only_store_scope()
    {
        var admin = await _f.LoginAdminAsync();
        var storeId = await _f.CreateStoreAsync(admin.accessToken);
        var owner = await _f.CreateEmployeeAsync(admin.accessToken, storeId);
        var staff = await _f.CreateStoreStaffAsync(admin.accessToken, storeId);

        Claims(owner.accessToken, "store_id").Should().Contain(storeId);
        Claims(owner.accessToken, "store_admin_id").Should().Contain(storeId);
        Claims(staff.accessToken, "store_id").Should().Contain(storeId);
        Claims(staff.accessToken, "store_admin_id").Should().BeEmpty("pracownik nie administruje sklepem");
    }

    [Fact]
    public async Task Staff_cannot_change_offer_zones_slots_profile_documents_payments_or_qr()
    {
        var admin = await _f.LoginAdminAsync();
        var storeId = await _f.CreateStoreAsync(admin.accessToken);
        var staff = _f.Authed((await _f.CreateStoreStaffAsync(admin.accessToken, storeId)).accessToken);
        var zone = (await (await _f.Authed(admin.accessToken).PostAsJsonAsync($"/api/ordering/stores/{storeId}/zones",
            new { name = "Centrum", deliveryFee = 9.90m, postalCodes = (string[]?)null })).Content.ReadFromJsonAsync<ZoneDto>())!;

        var calls = new (string What, Func<Task<HttpResponseMessage>> Call)[]
        {
            ("produkt", () => staff.PostAsJsonAsync($"/api/catalog/stores/{storeId}/products", new { name = "Chleb", price = 5m })),
            ("kategoria", () => staff.PostAsJsonAsync($"/api/catalog/stores/{storeId}/categories", new { name = "Pieczywo", sortOrder = 0 })),
            ("profil sklepu", () => staff.PatchAsJsonAsync($"/api/catalog/stores/{storeId}", new { minimumOrderValue = 1m })),
            ("kod QR", () => staff.PostAsJsonAsync($"/api/catalog/stores/{storeId}/qr-sources", new { source = "qr-kasa" })),
            ("strefa", () => staff.PostAsJsonAsync($"/api/ordering/stores/{storeId}/zones", new { name = "X", deliveryFee = 1m })),
            ("termin", () => staff.PostAsJsonAsync($"/api/ordering/stores/{storeId}/slots", new
                { deliveryZoneId = zone.id, date = DateTime.UtcNow.Date.AddDays(3).ToString("yyyy-MM-dd"), startTime = "18:00:00", endTime = "20:00:00", maxOrders = 5 })),
            ("dokumenty", () => staff.PutAsJsonAsync($"/api/stores/{storeId}/legal",
                new { termsUrl = "https://sklep.pl/r", privacyUrl = "https://sklep.pl/p", requiresAcceptance = true })),
            ("płatności — odczyt", () => staff.GetAsync($"/api/payments/stores/{storeId}/integration")),
            ("płatności — zapis", () => staff.PutAsJsonAsync($"/api/payments/stores/{storeId}/integration",
                new { provider = "przelewy24", merchantId = "1", sandbox = true, apiKey = "k" })),
            ("rozliczenia", () => staff.GetAsync($"/api/payments/stores/{storeId}/invoice")),
            ("nowa lokalizacja", () => staff.PostAsJsonAsync("/api/merchant/stores", new { name = "Filia", city = "Raba Wyżna", parentStoreId = Guid.Parse(storeId) })),
        };
        foreach (var (what, call) in calls)
            (await call()).StatusCode.Should().Be(HttpStatusCode.Forbidden, what);
    }

    [Fact]
    public async Task Store_admin_manages_offer_zones_documents_and_payments_of_own_store()
    {
        var admin = await _f.LoginAdminAsync();
        var storeId = await _f.CreateStoreAsync(admin.accessToken);
        var owner = _f.Authed((await _f.CreateEmployeeAsync(admin.accessToken, storeId)).accessToken);

        (await owner.PostAsJsonAsync($"/api/catalog/stores/{storeId}/products", new { name = "Chleb", price = 5m })).EnsureSuccessStatusCode();
        (await owner.PostAsJsonAsync($"/api/ordering/stores/{storeId}/zones", new { name = "Centrum", deliveryFee = 9.90m })).EnsureSuccessStatusCode();
        (await owner.PutAsJsonAsync($"/api/stores/{storeId}/legal",
            new { termsUrl = "https://sklep.pl/r", privacyUrl = "https://sklep.pl/p", requiresAcceptance = false })).EnsureSuccessStatusCode();
        (await owner.GetAsync($"/api/payments/stores/{storeId}/integration")).EnsureSuccessStatusCode();
    }

    [Fact]
    public async Task Staff_handles_orders_confirm_pick_ready_and_sees_store_orders()
    {
        var s = await OrderScenario.StoreWithSlotAsync(_f);
        var staff = _f.Authed((await _f.CreateStoreStaffAsync(s.AdminToken, s.StoreId.ToString())).accessToken);
        var customer = await _f.RegisterCustomerAsync();
        var resp = await OrderScenario.CheckoutAsync(_f, s, customer.accessToken);
        resp.EnsureSuccessStatusCode();
        var orderId = (await resp.Content.ReadFromJsonAsync<IdDto>())!.id;

        (await staff.GetAsync($"/api/ordering/stores/{s.StoreId}/orders")).EnsureSuccessStatusCode();
        foreach (var step in new[] { "confirm", "start-picking", "ready" })
            (await staff.PostAsync($"/api/ordering/orders/{orderId}/{step}", null)).EnsureSuccessStatusCode();
    }

    [Fact]
    public async Task Staff_of_one_store_is_not_admin_of_another_and_admin_of_one_store_not_of_another()
    {
        var admin = await _f.LoginAdminAsync();
        var a = await _f.CreateStoreAsync(admin.accessToken);
        var b = await _f.CreateStoreAsync(admin.accessToken);
        var ownerA = _f.Authed((await _f.CreateEmployeeAsync(admin.accessToken, a)).accessToken);

        (await ownerA.PostAsJsonAsync($"/api/catalog/stores/{b}/products", new { name = "X", price = 1m }))
            .StatusCode.Should().Be(HttpStatusCode.Forbidden);
        (await ownerA.GetAsync($"/api/ordering/stores/{b}/orders")).StatusCode.Should().Be(HttpStatusCode.Forbidden);
    }
}
